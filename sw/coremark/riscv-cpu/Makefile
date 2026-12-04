PREFIX  ?= riscv64-unknown-elf-
CC       = $(PREFIX)gcc
OBJCOPY  = $(PREFIX)objcopy
OBJDUMP  = $(PREFIX)objdump

ITERATIONS ?= 10
BENCH   = ../../bench
CORE    = ..
OPT     ?= -O3
ARCH    = -march=rv32im_zicsr -mabi=ilp32
FLAGS   = $(OPT) $(ARCH) -ffreestanding -nostdlib -nostartfiles -mstrict-align
CFLAGS  = $(FLAGS) -g -I. -I$(CORE) -DITERATIONS=$(ITERATIONS) \
          -DPERFORMANCE_RUN=1 -DFLAGS_STR='"$(FLAGS)"' -T $(BENCH)/link.ld
SRCS    = $(CORE)/core_list_join.c $(CORE)/core_main.c $(CORE)/core_matrix.c \
          $(CORE)/core_state.c $(CORE)/core_util.c core_portme.c ee_printf.c

BOARD_ITERATIONS ?= 4000
BCFLAGS = $(FLAGS) -g -I. -I$(CORE) -DITERATIONS=$(BOARD_ITERATIONS) \
          -DPERFORMANCE_RUN=1 -DFLAGS_STR='"$(FLAGS)"' -DBOARD -DHAS_FLOAT=1 \
          -T link_board.ld

.PHONY: all board clean
all: coremark.hex coremark.dis
board: coremark_board.hex coremark_board.dis

coremark.elf: $(SRCS) core_portme.h $(CORE)/coremark.h $(BENCH)/crt0.S $(BENCH)/link.ld
	$(CC) $(CFLAGS) -o $@ $(BENCH)/crt0.S $(SRCS) -lgcc

coremark_board.elf: $(SRCS) core_portme.h $(CORE)/coremark.h $(BENCH)/crt0.S link_board.ld
	$(CC) $(BCFLAGS) -o $@ $(BENCH)/crt0.S $(SRCS) -lgcc

coremark_board.bin: coremark_board.elf
	$(OBJCOPY) -O binary $< $@

coremark_board.hex: coremark_board.bin
	python3 ../../bin2hex.py $< $@

coremark_board.dis: coremark_board.elf
	$(OBJDUMP) -d -M no-aliases $< > $@

coremark.bin: coremark.elf
	$(OBJCOPY) -O binary $< $@

coremark.hex: coremark.bin
	python3 ../../bin2hex.py $< $@

coremark.dis: coremark.elf
	$(OBJDUMP) -d -M no-aliases $< > $@

clean:
	rm -f coremark.elf coremark.bin coremark.hex coremark.dis
	rm -f coremark_board.elf coremark_board.bin coremark_board.hex coremark_board.dis
