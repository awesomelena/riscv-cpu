OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text) *(.text.*) }

  . = ALIGN(64);
  .tohost    : { *(.tohost) }

  . = ALIGN(256);
  .data : {
    *(.data .data.*)
    *(.rodata .rodata.*)
    *(.sdata .sdata.* .srodata .srodata.*)
  }

  . = ALIGN(4);
  _sbss = .;
  .bss : {
    *(.sbss .sbss.* .scommon)
    *(.bss .bss.*)
    *(COMMON)
  }
  . = ALIGN(4);
  _ebss = .;

  _end = .;
  ASSERT(_end <= 0x8000F000, "board image + bss leave < 4 KB of stack")
}
