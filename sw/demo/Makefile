PREFIX  ?= riscv64-unknown-elf-
CC       = $(PREFIX)gcc
OBJCOPY  = $(PREFIX)objcopy
OBJDUMP  = $(PREFIX)objdump

MARCH    ?= rv32im_zicsr
ARCHFLAGS = -march=$(MARCH) -mabi=ilp32
CFLAGS    = $(ARCHFLAGS) -O2 -nostdlib -nostartfiles -ffreestanding \
            -T link.ld

PROG ?= hello

all: $(PROG).hex $(PROG)_sim.hex $(PROG).dis

ifneq ($(PROG),launcher)
$(PROG).elf: $(PROG).c demo.h crt0.S link.ld
	$(CC) $(CFLAGS) -o $@ crt0.S $(PROG).c

$(PROG)_sim.elf: $(PROG).c demo.h crt0.S link.ld
	$(CC) $(CFLAGS) -DSIM -o $@ crt0.S $(PROG).c
else
DEMOS   = paint demo_irq hello charset
OBJFLAGS = $(ARCHFLAGS) -O2 -ffreestanding -c
%.lo: %.c demo.h
	$(CC) $(OBJFLAGS) -Dmain=$*_main -o $@ $<
%.slo: %.c demo.h
	$(CC) $(OBJFLAGS) -DSIM -Dmain=$*_main -o $@ $<

launcher.elf: launcher.c demo.h $(DEMOS:=.lo) crt0.S link.ld
	$(CC) $(CFLAGS) -o $@ crt0.S launcher.c $(DEMOS:=.lo)

launcher_sim.elf: launcher.c demo.h $(DEMOS:=.slo) crt0.S link.ld
	$(CC) $(CFLAGS) -DSIM -o $@ crt0.S launcher.c $(DEMOS:=.slo)
endif

%.bin: %.elf
	$(OBJCOPY) -O binary $< $@

%.hex: %.bin
	python3 ../bin2hex.py $< $@

$(PROG).dis: $(PROG).elf
	$(OBJDUMP) -d $< > $@

clean:
	rm -f *.elf *.bin *.hex *.dis *.lo *.slo
