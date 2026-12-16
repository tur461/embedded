// Starts with a 64-byte Linux arm64 "Image" header so that both the firmware (kernel=...) and
// U-Boot's `booti` accept and boot it (booti also cleans the caches, unlike `go`).
// Runs on core 0 only, sets a stack and calls main(); cores 1-3 are parked.
.section .text.boot
.global _start
_start:
    b       reset                   // code0: branch over the header
    .long   0                       // code1
    .quad   0x80000                 // text_offset: RAM start + 0x80000 = the address we link at (no move)
    .quad   _image_size             // image_size, must be non-zero
    .quad   0                       // flags: little endian
    .quad   0, 0, 0                 // reserved
    .long   0x644d5241              // magic "ARM\x64"
    .long   0                       // reserved (PE header offset)
reset:
    mrs     x0, mpidr_el1
    and     x0, x0, #3
    cbnz    x0, park
    ldr     x0, =_stack_top
    mov     sp, x0
    bl      main
park:
    wfe
    b       park
