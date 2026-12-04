OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text) *(.text.*) }
  . = ALIGN(4);
  _etext = .;

  . = 0x80008000;
  .tohost    : { *(.tohost) }

  . = 0x80008100;
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) }

  . = ALIGN(4);
  .data : AT(_etext) {
    _sdata = .;
    *(.data .data.* .sdata .sdata.*)
    . = ALIGN(4);
    _edata = .;
  }
  _sidata = LOADADDR(.data);
  ASSERT(_sidata + (_edata - _sdata) <= 0x80008000,
         "code + .data load copy overflow the 32 KB code region")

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
