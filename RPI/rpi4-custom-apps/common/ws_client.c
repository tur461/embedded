#include "ws_client.h"

#include <errno.h>
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>

static const char B64_TABLE[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

/* Minimal base64 encoder, just enough for the Sec-WebSocket-Key header
 * (16 raw bytes -> 24 b64 chars). Not used for anything security-sensitive:
 * the key only needs to look like base64 to satisfy the handshake, it does
 * not need to be cryptographically random. */
static void base64_encode(const unsigned char *in, int in_len, char *out) {
    int i, j;
    for (i = 0, j = 0; i + 3 <= in_len; i += 3) {
        out[j++] = B64_TABLE[(in[i] >> 2) & 0x3F];
        out[j++] = B64_TABLE[((in[i] & 0x3) << 4) | ((in[i + 1] & 0xF0) >> 4)];
        out[j++] = B64_TABLE[((in[i + 1] & 0xF) << 2) | ((in[i + 2] & 0xC0) >> 6)];
        out[j++] = B64_TABLE[in[i + 2] & 0x3F];
    }
    int rem = in_len - i;
    if (rem == 1) {
        out[j++] = B64_TABLE[(in[i] >> 2) & 0x3F];
        out[j++] = B64_TABLE[(in[i] & 0x3) << 4];
        out[j++] = '=';
        out[j++] = '=';
    } else if (rem == 2) {
        out[j++] = B64_TABLE[(in[i] >> 2) & 0x3F];
        out[j++] = B64_TABLE[((in[i] & 0x3) << 4) | ((in[i + 1] & 0xF0) >> 4)];
        out[j++] = B64_TABLE[(in[i + 1] & 0xF) << 2];
        out[j++] = '=';
    }
    out[j] = '\0';
}

static int write_all(int fd, const void *buf, int len) {
    const char *p = (const char *)buf;
    int left = len;
    while (left > 0) {
        int n = (int)write(fd, p, (size_t)left);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        p += n;
        left -= n;
    }
    return 0;
}

/* Reads bytes one at a time until "\r\n\r\n" is seen (end of HTTP response
 * headers). Simple and slow, but the handshake response is tiny (one-time
 * cost per connect, not per log line). */
static int read_http_response(int fd, char *buf, int buf_sz) {
    int pos = 0;
    int seen_crlf2 = 0;
    while (pos < buf_sz - 1) {
        char c;
        int n = (int)read(fd, &c, 1);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        buf[pos++] = c;
        buf[pos] = '\0';
        if (pos >= 4 && memcmp(buf + pos - 4, "\r\n\r\n", 4) == 0) {
            seen_crlf2 = 1;
            break;
        }
    }
    return seen_crlf2 ? pos : -1;
}

int ws_client_connect(const char *host, int port, const char *path) {
    char port_str[16];
    snprintf(port_str, sizeof(port_str), "%d", port);

    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    struct addrinfo *res = NULL;
    if (getaddrinfo(host, port_str, &hints, &res) != 0 || res == NULL) {
        return -1;
    }

    int fd = -1;
    for (struct addrinfo *rp = res; rp != NULL; rp = rp->ai_next) {
        fd = socket(rp->ai_family, rp->ai_socktype, rp->ai_protocol);
        if (fd < 0) continue;
        if (connect(fd, rp->ai_addr, rp->ai_addrlen) == 0) break;
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    if (fd < 0) return -1;

    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));

    /* Build a (not cryptographically random, handshake-only) 16-byte key. */
    unsigned char raw_key[16];
    unsigned int seed = (unsigned int)time(NULL) ^ (unsigned int)getpid();
    srand(seed);
    for (int i = 0; i < 16; i++) raw_key[i] = (unsigned char)(rand() & 0xFF);
    char b64_key[32];
    base64_encode(raw_key, 16, b64_key);

    char req[512];
    int req_len = snprintf(
        req, sizeof(req),
        "GET %s HTTP/1.1\r\n"
        "Host: %s:%d\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        "Sec-WebSocket-Key: %s\r\n"
        "Sec-WebSocket-Version: 13\r\n"
        "\r\n",
        path, host, port, b64_key);

    if (write_all(fd, req, req_len) != 0) {
        close(fd);
        return -1;
    }

    char resp[1024];
    int resp_len = read_http_response(fd, resp, sizeof(resp));
    if (resp_len < 0 || strstr(resp, " 101 ") == NULL) {
        close(fd);
        return -1;
    }

    return fd;
}

static int send_frame(int fd, const char *payload, int len) {
    unsigned char header[14];
    int hlen = 0;

    header[hlen++] = 0x81; /* FIN=1, opcode=0x1 (text) */

    unsigned char mask_key[4];
    for (int i = 0; i < 4; i++) mask_key[i] = (unsigned char)(rand() & 0xFF);

    if (len <= 125) {
        header[hlen++] = (unsigned char)(0x80 | len); /* MASK=1 */
    } else if (len <= 65535) {
        header[hlen++] = (unsigned char)(0x80 | 126);
        header[hlen++] = (unsigned char)((len >> 8) & 0xFF);
        header[hlen++] = (unsigned char)(len & 0xFF);
    } else {
        header[hlen++] = (unsigned char)(0x80 | 127);
        for (int i = 7; i >= 0; i--) {
            header[hlen++] = (unsigned char)(((unsigned long long)len >> (i * 8)) & 0xFF);
        }
    }
    memcpy(header + hlen, mask_key, 4);
    hlen += 4;

    if (write_all(fd, header, hlen) != 0) return -1;

    /* Mask the payload into a scratch buffer and send it. */
    char stackbuf[2048];
    char *masked = (len <= (int)sizeof(stackbuf)) ? stackbuf : (char *)malloc((size_t)len);
    if (masked == NULL) return -1;
    for (int i = 0; i < len; i++) {
        masked[i] = payload[i] ^ mask_key[i % 4];
    }
    int rc = write_all(fd, masked, len);
    if (masked != stackbuf) free(masked);
    return rc;
}

int ws_client_send_hello(int fd, const char *source) {
    char buf[256];
    int n = snprintf(buf, sizeof(buf), "{\"source\":\"%s\"}", source);
    return send_frame(fd, buf, n);
}

int ws_client_send_text(int fd, const char *msg, int msg_len) {
    return send_frame(fd, msg, msg_len);
}

void ws_client_close(int fd) {
    if (fd >= 0) close(fd);
}
