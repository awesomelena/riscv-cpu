# Makefile - build C benchmarks (crt0.S + <prog>.c) into $readmemh hex.
# Parallels ../Makefile but for C: links the crt0 boot stub, targets
# rv32im (benchmarks use mul/div), and uses bench/link.ld (which defines
# the _sbss/_ebss bounds crt0.S needs).
#
# Build:  make PROG=matmul              (-> matmul.hex, matmul.dis)
#         make PROG=sort
#         make all PROGS="matmul sort"  (batch)
# Cosim:  spike --isa=rv32im matmul.elf
#         ../../scripts/cosim.sh matmul.elf
# Clean:  make clean

PREFIX  ?= riscv64-unknown-elf-
CC       = $(PREFIX)gcc
OBJCOPY  = $(PREFIX)objcopy
OBJDUMP  = $(PREFIX)objdump

MARCH    ?= rv32im
ABI      ?= ilp32
ARCHFLAGS = -march=$(MARCH) -mabi=$(ABI)


CFLAGS  = $(ARCHFLAGS) -O2 -g -ffreestanding -nostdlib -nostartfiles \
          -fno-builtin-memcpy -fno-builtin-memset -mstrict-align \
          -Wall -T link.ld

CRT = crt0.S
PROG ?= matmul

.PHONY: all clean
all: $(PROG).hex $(PROG).dis

# crt0.S must link first so .text.init (=_start) lands at 0x80000000.
$(PROG).elf: $(CRT) $(PROG).c link.ld
	$(CC) $(CFLAGS) -o $@ $(CRT) $(PROG).c

$(PROG).bin: $(PROG).elf
	$(OBJCOPY) -O binary $< $@

$(PROG).hex: $(PROG).bin
	python3 ../bin2hex.py $< $@

$(PROG).dis: $(PROG).elf
	$(OBJDUMP) -d -M no-aliases $< > $@

clean:
	rm -f *.elf *.bin *.hex *.dis
