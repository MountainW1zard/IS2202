/* Linker script for the benchmarks. 0 and 8192 are filled in by
   the runner. 'tohost' is the last 16 bytes of the SRAM; the stack grows
   down from there. */
OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
  ram (rwx) : ORIGIN = 0, LENGTH = 8192 - 16
}

SECTIONS
{
  .text : { *(.text.init) *(.text) *(.text.*) } > ram
  .data : ALIGN(16) { *(.data) *(.data.*) *(.sdata*) *(.rodata*) } > ram
  .bss  : ALIGN(16) { *(.bss*) *(.sbss*) *(COMMON) } > ram
  __global_pointer$ = ADDR(.data) + 0x800;
  tohost = ORIGIN(ram) + LENGTH(ram);
}
