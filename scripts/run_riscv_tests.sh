#!/usr/bin/env bash


set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"

SUITES="${SUITES:-rv32ui rv32um rv32mi rv32uzba rv32uzbb custom}"
ENV="$ROOT/sw/isa-env"
WORK="$ROOT/work_isa"
PREFIX="${PREFIX:-riscv64-unknown-elf-}"

EXCLUDE="ma_data"

EXCLUDE="$EXCLUDE sbreak breakpoint ma_fetch ma_addr lh-misaligned lw-misaligned sh-misaligned sw-misaligned pmpaddr zicntr"

WB="${WB:-0}"
[ "$WB" = "1" ] && EXCLUDE="$EXCLUDE fence_i"
PRED="${PRED:-0}"
PREDFLAG="-P tb_isa.PRED=$PRED"
# PF: the D$ stream buffer (soc_top PREFETCH), 0 = none
PF="${PF:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.PF=$PF"
# POL: the D$ replacement policy (tb_isa POL: 0 LRU, 1 1b, 2 Random, 3 FIFO,
# 4 NRU, 5 PLRU, 6 SLRU); 0 = LRU, the default every recorded run used
POL="${POL:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.POL=$POL"

FPU="${FPU:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.FPU=$FPU"
WBFLAG=""
[ "$WB" = "1" ] && WBFLAG="-P tb_isa.WB=1"

mkdir -p "$WORK"

RTL="$ROOT/rtl/riscv_pkg.sv $(ls "$ROOT"/rtl/*.sv | grep -v riscv_pkg)"

[ "$FPU" -gt 0 ] && RTL="$ROOT/rtl/fpu/fpu_pkg.sv $RTL $(ls "$ROOT"/rtl/fpu/*.sv | grep -v fpu_pkg)"

SIM="${SIM:-iverilog}"
[ "$FPU" -gt 0 ] && SIM="${SIM_FP:-verilator}"
echo "== compiling simulation ($SIM) =="
if [ "$SIM" = "verilator" ]; then
  VFLAGS=$(echo "$WBFLAG $PREDFLAG ${EXTRA_P:-}" | sed 's/-P tb_isa\./-G/g')
  verilator --binary --timing -j 4 --unroll-count 4096 -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_isa $VFLAGS --Mdir "$WORK/vl" -o vsim $RTL "$ROOT"/tb/tb_isa.sv \
    > "$WORK/vl_build.log" 2>&1 || { tail -20 "$WORK/vl_build.log"; exit 1; }
  RUNSIM="vl/vsim"
else
  iverilog -g2012 -o "$WORK/sim_isa" $RTL "$ROOT"/tb/tb_isa.sv $WBFLAG $PREDFLAG ${EXTRA_P:-} || exit 1
  RUNSIM="vvp sim_isa"
fi

pass=0; fail=0; failed_tests=""

for suite in $SUITES; do
TESTS="$ROOT/third_party/riscv-tests/isa/$suite"
[ "$suite" = "custom" ] && TESTS="$ROOT/sw/tests"
MARCH=rv32i; [ "$suite" = "rv32um" ] && MARCH=rv32im

[ "$suite" = "rv32mi" ] && MARCH=rv32im
[ "$suite" = "custom" ] && MARCH=rv32im_zba_zbb  
case "$suite" in rv32uzba|rv32uzbb) MARCH=rv32im_zba_zbb;; esac

[ "$suite" = "rv32mi" ] && [ "$FPU" -gt 0 ] && MARCH=rv32imf
[ "$suite" = "rv32mi" ] && [ "$FPU" -gt 1 ] && MARCH=rv32imfd
[ "$suite" = "rv32uf" ] && MARCH=rv32imf
[ "$suite" = "rv32ud" ] && MARCH=rv32imfd
if [ "$suite" = "custom_fp" ]; then
  TESTS="$ROOT/sw/tests_fp"
  MARCH=rv32imf_zba_zbb; [ "$FPU" -gt 1 ] && MARCH=rv32imfd_zba_zbb
fi
echo "---- suite: $suite (march=$MARCH) ----"
for src in "$TESTS"/*.S; do
  name=$(basename "$src" .S)
  case " $EXCLUDE " in *" $name "*) echo "SKIP $name"; continue;; esac
  
  if [ "$suite" = "rv32ud" ] && [ "$name" = "move" ]; then echo "SKIP $name (rv32ud: RV64-only)"; continue; fi

  ${PREFIX}gcc -march=${MARCH}_zifencei_zicsr -mabi=ilp32 -mcmodel=medany \
    -nostdlib -nostartfiles -static \
    -I"$ENV" -I"$ROOT/third_party/riscv-tests/isa/macros/scalar" \
    -T"$ENV/link.ld" "$src" -o "$WORK/$name.elf" || { echo "BUILD FAIL $name"; fail=$((fail+1)); failed_tests="$failed_tests $name"; continue; }

  ${PREFIX}objcopy -O binary "$WORK/$name.elf" "$WORK/$name.bin"
  python3 "$ROOT/sw/bin2hex.py" "$WORK/$name.bin" "$WORK/$name.hex" > /dev/null

  result=$(cd "$WORK" && $RUNSIM "+hex=$name.hex" 2>&1 | grep -a "RESULT:")
  if [[ "$result" == *PASS* ]]; then
    echo "PASS $name"
    pass=$((pass+1))
  else
    echo "FAIL $name   ($result)"
    fail=$((fail+1)); failed_tests="$failed_tests $name"
  fi
done
done

echo "=============================="
echo "passed: $pass   failed: $fail"
[ -n "$failed_tests" ] && echo "failed tests:$failed_tests"
[ "$fail" -eq 0 ]
