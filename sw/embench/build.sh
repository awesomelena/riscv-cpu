#!/bin/bash
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
E=$ROOT/third_party/embench-iot
OUT=${OUT:-/tmp/embench}
PICO=${PICO:-/usr/lib/picolibc/riscv64-unknown-elf}
PLIB=${PLIB:-$PICO/lib/release/rv32im/ilp32}
export PATH=~/riscv-tools/bin:$PATH
CC=riscv64-unknown-elf-gcc
[ -d $E/src ] || { echo "no $E (clone embench-iot, tag embench-1.0)"; exit 1; }
[ -f $PLIB/libc.a ] || { echo "no picolibc libc.a in $PLIB"; exit 1; }
mkdir -p $OUT
FLAGS="-O2 -ffunction-sections -march=rv32im_zicsr -mabi=ilp32 -mstrict-align"
fail=0
for d in $E/src/*/; do
  b=$(basename $d)
  if $CC $FLAGS -nostdlib -nostartfiles -isystem $PICO/include \
       -I$E/support -I$ROOT/sw/embench -DHAVE_BOARDSUPPORT_H -DWARMUP_HEAT=1 \
       -T $ROOT/sw/embench/link_embench.ld -Wl,--gc-sections -o $OUT/$b.elf \
       $ROOT/sw/embench/crt0.S $d*.c $E/support/main.c $E/support/beebsc.c \
       $ROOT/sw/embench/boardsupport.c \
       -L$PLIB -Wl,--start-group -lc -lm -lgcc -Wl,--end-group > $OUT/$b.build.log 2>&1; then
    riscv64-unknown-elf-objcopy -O binary $OUT/$b.elf $OUT/$b.bin
    python3 $ROOT/sw/bin2hex.py $OUT/$b.bin $OUT/$b.hex > /dev/null
    riscv64-unknown-elf-size $OUT/$b.elf | tail -1 | awk -v b=$b '{print b, $1, $2, $3}' > $OUT/$b.size
    echo "built $b: $(cat $OUT/$b.size)"
  else
    echo "BUILD_FAIL $b (see $OUT/$b.build.log)"; fail=1
  fi
done
exit $fail
