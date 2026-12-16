/* Loaded at 0x80000 (where the firmware/U-Boot put a 64-bit kernel). */
ENTRY(_start)
SECTIONS
{
    . = 0x80000;
    .text   : { KEEP(*(.text.boot)) *(.text*) }
    .rodata : { *(.rodata*) }
    .data   : { *(.data*) }
    .bss    : { __bss_start = .; *(.bss*) *(COMMON) __bss_end = .; }
    . = ALIGN(16);
    . += 0x10000;
    _stack_top = .;
    _image_size = SIZEOF(.text) + SIZEOF(.rodata) + SIZEOF(.data);
}
