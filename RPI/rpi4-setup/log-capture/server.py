#!/usr/bin/env python3
"""
WebSocket log capture server for the custom QNX/Xen sysinfo-poller apps.

Each client identifies itself with a first line (after connecting) of the form:
    {"source": "qnx-native"}         (JSON, exactly one "source" key)
All subsequent messages from that connection are expected to be single-line
JSON log records, e.g.:
    {"ts": "...", "cpu_pct": 12.3, "mem_used_kb": 123456, "uptime_s": 4567}

Records are appended, one per line, to LOG_DIR/<source>.log, with rotation
(size-based) so the files don't grow unbounded. Unknown/unlabeled sources are
rejected to avoid accidental log mixing or spam.

Usage:
    ./venv/bin/python server.py [--host 0.0.0.0] [--port 8765] [--log-dir DIR]
"""
import argparse
import asyncio
import json
import logging
import logging.handlers
import os
import sys

try:
    import websockets
except ImportError:
    sys.exit("websockets not installed; run: ./venv/bin/pip install websockets")

# Only these sources are accepted; add new ones here as new profiles come online.
ALLOWED_SOURCES = {
    "qnx-native-cpp", "qnx-native-rust",
    "qnx-hypervisor-cpp", "qnx-hypervisor-rust",
    "xen-dom0-cpp", "xen-dom0-rust",
    "xen-domu-guest1-cpp", "xen-domu-guest1-rust",
}

LOGGER = logging.getLogger("log-capture")
_file_loggers: dict[str, logging.Logger] = {}


def get_file_logger(source: str, log_dir: str) -> logging.Logger:
    """One rotating file logger per source, created lazily and cached."""
    if source in _file_loggers:
        return _file_loggers[source]
    fl = logging.getLogger(f"source.{source}")
    fl.setLevel(logging.INFO)
    fl.propagate = False
    handler = logging.handlers.RotatingFileHandler(
        os.path.join(log_dir, f"{source}.log"),
        maxBytes=10 * 1024 * 1024,
        backupCount=5,
    )
    handler.setFormatter(logging.Formatter("%(message)s"))
    fl.addHandler(handler)
    _file_loggers[source] = fl
    return fl


async def handle_client(ws, log_dir: str):
    peer = ws.remote_address
    source = None
    try:
        # First message must identify the source.
        first = await asyncio.wait_for(ws.recv(), timeout=10)
        try:
            hello = json.loads(first)
            source = hello.get("source")
        except (json.JSONDecodeError, AttributeError):
            source = None

        if source not in ALLOWED_SOURCES:
            LOGGER.warning("rejecting %s: invalid/missing source %r", peer, source)
            await ws.close(code=4000, reason="unknown or missing source")
            return

        LOGGER.info("client %s identified as %s", peer, source)
        flog = get_file_logger(source, log_dir)

        async for message in ws:
            # Store raw line as sent (already JSON, one record per line).
            flog.info(message)

    except asyncio.TimeoutError:
        LOGGER.warning("client %s never identified itself; closing", peer)
    except websockets.exceptions.ConnectionClosed:
        pass
    finally:
        LOGGER.info("client %s (%s) disconnected", peer, source)


async def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument(
        "--log-dir",
        default=os.environ.get("LOG_CAPTURE_DIR", "/var/log/rpi-apps"),
    )
    args = ap.parse_args()

    os.makedirs(args.log_dir, exist_ok=True)
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        stream=sys.stdout,
    )

    LOGGER.info("listening on %s:%d, logs -> %s", args.host, args.port, args.log_dir)
    async with websockets.serve(
        lambda ws: handle_client(ws, args.log_dir), args.host, args.port
    ):
        await asyncio.Future()  # run forever


if __name__ == "__main__":
    asyncio.run(main())
