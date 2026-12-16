/*
 * Minimal, dependency-free WebSocket (RFC 6455) client, write-only (no need
 * to parse server->client frames for this use case: we only ship one-way
 * JSON log lines). Portable POSIX sockets only - builds unchanged under
 * QNX Neutrino (qcc/q++) and Linux (gcc/g++), and is linked into the Rust
 * apps too via a build.rs + cc shim (see each Rust crate's build.rs).
 *
 * Usage:
 *   int fd = ws_client_connect("192.168.0.5", 8765, "/");
 *   if (fd >= 0) {
 *       ws_client_send_hello(fd, "qnx-native");
 *       ws_client_send_text(fd, "{\"ts\":...}");
 *       ws_client_close(fd);
 *   }
 */
#ifndef WS_CLIENT_H
#define WS_CLIENT_H

#ifdef __cplusplus
extern "C" {
#endif

/* Connects + performs the WS opening handshake. Returns a socket fd ready
 * for ws_client_send_text(), or -1 on any failure (errno is left set from
 * the failing syscall where applicable). */
int ws_client_connect(const char *host, int port, const char *path);

/* Sends a single masked text frame containing an identification JSON object
 * {"source": "<source>"}. Returns 0 on success, -1 on failure. Must be the
 * first message sent after connect, to match log-capture/server.py's
 * protocol. */
int ws_client_send_hello(int fd, const char *source);

/* Sends a single masked text frame containing an arbitrary JSON payload.
 * Returns 0 on success, -1 on failure (e.g. peer closed). */
int ws_client_send_text(int fd, const char *msg, int msg_len);

/* Closes the underlying socket (best-effort; does not send a WS close
 * frame, since the server tolerates abrupt TCP close as "disconnected"). */
void ws_client_close(int fd);

#ifdef __cplusplus
}
#endif

#endif /* WS_CLIENT_H */
