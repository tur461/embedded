//! Minimal, dependency-free WebSocket (RFC 6455) client, write-only - the
//! Rust-native counterpart of ../../common/ws_client.c, used here because
//! aarch64-unknown-linux-gnu has solid, well-tested std::net support (unlike
//! the QNX target, where the C implementation is reused via FFI instead -
//! see sysinfo_poller_qnx's build.rs for why).
use std::io::{Read, Write};
use std::net::TcpStream;
use std::time::{SystemTime, UNIX_EPOCH};

pub struct WsClient {
    stream: TcpStream,
    rng_state: u32,
}

const B64_TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn base64_encode(input: &[u8]) -> String {
    let mut out = String::with_capacity((input.len() + 2) / 3 * 4);
    for chunk in input.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = *chunk.get(1).unwrap_or(&0) as u32;
        let b2 = *chunk.get(2).unwrap_or(&0) as u32;
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(B64_TABLE[((n >> 18) & 0x3F) as usize] as char);
        out.push(B64_TABLE[((n >> 12) & 0x3F) as usize] as char);
        out.push(if chunk.len() > 1 { B64_TABLE[((n >> 6) & 0x3F) as usize] as char } else { '=' });
        out.push(if chunk.len() > 2 { B64_TABLE[(n & 0x3F) as usize] as char } else { '=' });
    }
    out
}

/// Tiny xorshift32 PRNG - handshake-key/frame-mask randomness only, not
/// security-sensitive (see ws_client.c's identical rationale).
fn next_rand(state: &mut u32) -> u32 {
    *state ^= *state << 13;
    *state ^= *state >> 17;
    *state ^= *state << 5;
    *state
}

impl WsClient {
    pub fn connect(host: &str, port: u16, path: &str) -> std::io::Result<Self> {
        let mut stream = TcpStream::connect((host, port))?;
        stream.set_nodelay(true).ok();

        let seed = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.subsec_nanos())
            .unwrap_or(1)
            .max(1);
        let mut rng_state = seed;

        let mut raw_key = [0u8; 16];
        for b in raw_key.iter_mut() {
            *b = (next_rand(&mut rng_state) & 0xFF) as u8;
        }
        let b64_key = base64_encode(&raw_key);

        let req = format!(
            "GET {path} HTTP/1.1\r\n\
             Host: {host}:{port}\r\n\
             Upgrade: websocket\r\n\
             Connection: Upgrade\r\n\
             Sec-WebSocket-Key: {b64_key}\r\n\
             Sec-WebSocket-Version: 13\r\n\
             \r\n"
        );
        stream.write_all(req.as_bytes())?;

        // Read until "\r\n\r\n", byte at a time (handshake is tiny, one-time
        // cost per connect).
        let mut resp = Vec::with_capacity(512);
        let mut byte = [0u8; 1];
        loop {
            stream.read_exact(&mut byte)?;
            resp.push(byte[0]);
            if resp.len() >= 4 && &resp[resp.len() - 4..] == b"\r\n\r\n" {
                break;
            }
            if resp.len() > 8192 {
                return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "handshake response too large"));
            }
        }
        let resp_str = String::from_utf8_lossy(&resp);
        if !resp_str.contains(" 101 ") {
            return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "WS handshake rejected"));
        }

        Ok(WsClient { stream, rng_state })
    }

    pub fn send_hello(&mut self, source: &str) -> std::io::Result<()> {
        self.send_text(&format!("{{\"source\":\"{source}\"}}"))
    }

    pub fn send_text(&mut self, msg: &str) -> std::io::Result<()> {
        let payload = msg.as_bytes();
        let len = payload.len();

        let mut header = Vec::with_capacity(14);
        header.push(0x81u8); // FIN=1, opcode=0x1 (text)

        if len <= 125 {
            header.push(0x80 | (len as u8));
        } else if len <= 65535 {
            header.push(0x80 | 126);
            header.push(((len >> 8) & 0xFF) as u8);
            header.push((len & 0xFF) as u8);
        } else {
            header.push(0x80 | 127);
            for i in (0..8).rev() {
                header.push(((len as u64 >> (i * 8)) & 0xFF) as u8);
            }
        }

        let mut mask_key = [0u8; 4];
        for b in mask_key.iter_mut() {
            *b = (next_rand(&mut self.rng_state) & 0xFF) as u8;
        }
        header.extend_from_slice(&mask_key);

        let masked: Vec<u8> = payload.iter().enumerate().map(|(i, b)| b ^ mask_key[i % 4]).collect();

        self.stream.write_all(&header)?;
        self.stream.write_all(&masked)?;
        Ok(())
    }
}
