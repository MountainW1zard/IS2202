/* Linker script for riscv-tests on the IS2202 core. 0 and 8192
   are filled in by the Makefile. 'tohost' is the last word of the SRAM. */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
  ram (rwx) : ORIGIN = 0, LENGTH = 8192 - 16
}

SECTIONS
{
  .text : { *(.text.init) *(.text) *(.text.*) } > ram
  .data : ALIGN(16) { *(.data) *(.data.*) *(.sdata*) *(.rodata*) *(.bss*) *(.sbss*) } > ram
  tohost = ORIGIN(ram) + LENGTH(ram);
}
