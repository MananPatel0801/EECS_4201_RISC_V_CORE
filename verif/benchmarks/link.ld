/* Code and data at the core's reset address (BASE_ADDR in main_memory.sv). */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
    . = 0x01000000;
    .text   : { *(.text._start) *(.text .text.*) }
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) }
    .data   : { *(.data .data.* .sdata .sdata.*) }
    .bss    : { *(.sbss .sbss.* .bss .bss.* COMMON) }
    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame) *(.note.*) }
}
