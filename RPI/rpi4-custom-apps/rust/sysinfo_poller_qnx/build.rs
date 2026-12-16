// Compiles the shared C modules (../../common/ws_client.c,
// ../../common/sysinfo_qnx.c) and links them into this Rust binary via FFI
// (see src/ffi.rs). Reusing the already-validated C implementation here -
// rather than a pure-Rust reimplementation like sysinfo_poller_linux's - is
// a deliberate choice: aarch64-unknown-qnx is a tier-3 Rust target built
// from source via `-Z build-std` (QNX 8.0 has no prebuilt rust-std for it
// yet), so std::net's QNX backend is comparatively untested territory,
// while this exact C code has already been built and link-verified against
// the real QNX SDP 8.0 headers/libs.
//
// cc's default compiler choice (`cc`/`gcc`) does not exist on this system;
// QNX_CC / QNX_TARGET_FLAGS let the caller point at qcc explicitly, matching
// cpp/qnx/Makefile. Defaults assume qnxsdp-env.sh has been sourced and qcc
// is on PATH, targeting aarch64le.
use std::env;
use std::path::PathBuf;

fn main() {
    let common_dir = PathBuf::from("../../common");

    let compiler = env::var("QNX_CC").unwrap_or_else(|_| "qcc".to_string());
    let target_flag = env::var("QNX_TARGET_FLAGS").unwrap_or_else(|_| "-Vgcc_ntoaarch64le".to_string());

    cc::Build::new()
        .compiler(&compiler)
        .flag(&target_flag)
        .file(common_dir.join("ws_client.c"))
        .file(common_dir.join("sysinfo_qnx.c"))
        .include(&common_dir)
        .warnings(true)
        .compile("qnx_shared");

    // QNX splits the socket API into a separate library from libc.
    println!("cargo:rustc-link-lib=socket");
    println!("cargo:rerun-if-changed={}", common_dir.join("ws_client.c").display());
    println!("cargo:rerun-if-changed={}", common_dir.join("ws_client.h").display());
    println!("cargo:rerun-if-changed={}", common_dir.join("sysinfo_qnx.c").display());
    println!("cargo:rerun-if-changed={}", common_dir.join("sysinfo_qnx.h").display());
}
