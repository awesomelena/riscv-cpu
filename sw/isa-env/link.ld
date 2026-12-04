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
