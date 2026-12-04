# Makefile - build RISC-V test programs into $readmemh hex files.
# Requires riscv32-unknown-elf-gcc on PATH (or riscv64-unknown-elf-gcc,
# which can also target rv32 - adjust PREFIX below).

PREFIX  ?= riscv64-unknown-elf-
CC       = $(PREFIX)gcc
OBJCOPY  = $(PREFIX)objcopy
OBJDUMP  = $(PREFIX)objdump

MARCH    ?= rv32i
ARCHFLAGS = -march=$(MARCH) -mabi=ilp32
CFLAGS    = $(ARCHFLAGS) -nostdlib -nostartfiles -T link.ld

PROG ?= test

all: $(PROG).hex $(PROG).dis

$(PROG).elf: $(PROG).S link.ld
	$(CC) $(CFLAGS) -o $@ $<

$(PROG).bin: $(PROG).elf
	$(OBJCOPY) -O binary $< $@

$(PROG).hex: $(PROG).bin
	python3 bin2hex.py $< $@

$(PROG).dis: $(PROG).elf
	$(OBJDUMP) -d $< > $@

clean:
	rm -f *.elf *.bin *.hex *.dis

.PHONY: all clean
