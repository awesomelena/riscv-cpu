/* link.ld - unified layout for ALL programs (own programs + ISA tests):
     0x80000000  code        (core RESET_PC points here)
     0x80008000  tohost      (fixed: testbench + Spike both watch it)
     0x80008100  data, bss
   Base 0x80000000 matches Spike's default RAM and the official RISC-V
   convention. The hardware memories index addr[15:2] and IGNORE upper
   address bits, so 0x8000_xxxx lands on the same BRAM words - only the
   reset PC had to change on the hardware side. */
OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text) *(.text.*) }

  . = 0x80008000;
  .tohost    : { *(.tohost) }

  . = 0x80008100;
  .data      : { *(.data*) *(.rodata*) *(.sdata*) *(.srodata*) }
  .bss       : { *(.bss*) *(.sbss*) }
  _end = .;
}
