OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  .text      : { *(EXCLUDE_FILE(*libc.a:* *libm.a:* *libgcc.a:*) .text .text.*) }
  ASSERT(. <= 0x80008000, "benchmark code overlaps tohost (0x80008000)")

  . = 0x80008000;
  .tohost    : { *(.tohost) }

  . = 0x80008100;
  .data : {
    *(.data .data.*)
    *(.rodata .rodata.*)
    *(.sdata .sdata.* .srodata .srodata.*)
  }

  . = ALIGN(16);
  __tls_base = .;
  .tdata : { *(.tdata .tdata.* .gnu.linkonce.td.*) }
  .tbss : { *(.tbss .tbss.* .gnu.linkonce.tb.*) }
  _sbss = .;
  .tbss_space (NOLOAD) : { . = . + SIZEOF(.tbss); }
  .bss : {
    *(.sbss .sbss.* .scommon)
    *(.bss .bss.*)
    *(COMMON)
  }
  . = ALIGN(4);
  _ebss = .;

  .text_lib  : { *libc.a:*(.text .text.*) *libm.a:*(.text .text.*) *libgcc.a:*(.text .text.*) }

  _end = .;
  ASSERT(_end <= 0x8001F000, "image + bss leave < 4 KB of stack (128 KB)")
}
