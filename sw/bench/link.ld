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
}
