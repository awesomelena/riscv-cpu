#!/usr/bin/env bash

div_test() (
  set -u
  N=${1:-100000}
  SEED=${2:-1}
  ROOT=$(cd "$(dirname "$0")/../.." && pwd)
  W=${WORK:-/tmp/fpu_div}
  mkdir -p $W
  SF=$HOME/riscv-tools
  gcc -O2 -Wall -o $W/fp_vecgen $ROOT/tb/fpu/fp_vecgen.c -I$SF/include/softfloat \
      -L$SF/lib -lsoftfloat -Wl,-rpath,$SF/lib || { echo "DIV_TEST: FAIL (generator build)"; exit 1; }
  for fl in 64 32; do
    verilator --binary --timing -j 4 -Wno-fatal -Wno-lint -Wno-style -GFLEN=$fl \
        --top-module tb_fp_divsqrt --Mdir $W/v$fl -o vsim \
        $ROOT/rtl/fpu/fpu_pkg.sv $ROOT/rtl/fpu/fp_lzc.sv $ROOT/rtl/fpu/fp_round.sv $ROOT/rtl/fpu/fp_divsqrt.sv \
        $ROOT/tb/fpu/tb_fp_divsqrt.sv > $W/v$fl.build.log 2>&1 \
        || { echo "DIV_TEST: FAIL (verilator FLEN=$fl)"; exit 1; }
  done
  rm -f $W/res_*.txt
  run() {   # flen op fmt
    local v=$W/div_$1_$2_$3.vec
    $W/fp_vecgen div $2 $3 $1 $N $((SEED * 1000 + $2 * 10 + $3 + 500)) > $v
    local r; r=$($W/v$1/vsim +vec=$v | grep -E 'RESULT|MISMATCH|checked')
    { echo "DIV_TEST flen $1 $( [ $2 = 1 ] && echo sqrt || echo div ) fmt $3: $(echo "$r" | grep RESULT) | $(echo "$r" | grep checked)"
      echo "$r" | grep MISMATCH | head -5; } > $W/res_$1_$2_$3.txt
  }
  run 64 0 1 & run 64 0 0 & run 64 1 1 & run 64 1 0 & run 32 0 0 & run 32 1 0 &
  wait
  cat $W/res_*.txt
  fails=$(( 6 - $(cat $W/res_*.txt | grep -c '^DIV_TEST.*RESULT: PASS') ))
  head -500 $W/div_64_0_1.vec | awk 'NR==77 { $7 = sprintf("%016x", xor(strtonum("0x" $7), 2)) } { print }' > $W/neg.vec
  if $W/v64/vsim +vec=$W/neg.vec | grep -q 'RESULT: FAIL'; then
    echo "DIV_TEST negative control: FAIL detected (good)"
  else
    echo "DIV_TEST negative control: NOT detected"; fails=$((fails+1))
  fi
  [ $fails = 0 ] && echo "DIV_TEST: ALL PASS ($N per operation and format)" || echo "DIV_TEST: $fails FAILED"
)

fma_test() (
  set -u
  N=${1:-200000}
  SEED=${2:-1}
  ROOT=$(cd "$(dirname "$0")/../.." && pwd)
  W=${WORK:-/tmp/fpu_fma}
  mkdir -p $W
  SF=$HOME/riscv-tools
  gcc -O2 -Wall -o $W/fp_vecgen $ROOT/tb/fpu/fp_vecgen.c -I$SF/include/softfloat \
      -L$SF/lib -lsoftfloat -Wl,-rpath,$SF/lib || { echo "FMA_TEST: FAIL (generator build)"; exit 1; }
  for fl in 64 32; do
    verilator --binary --timing -j 4 -Wno-fatal -Wno-lint -Wno-style -GFLEN=$fl \
        --top-module tb_fp_fma --Mdir $W/v$fl -o vsim \
        $ROOT/rtl/fpu/fpu_pkg.sv $ROOT/rtl/fpu/fp_lzc.sv $ROOT/rtl/fpu/fp_round.sv $ROOT/rtl/fpu/fp_fma.sv $ROOT/tb/fpu/tb_fp_fma.sv \
        > $W/v$fl.build.log 2>&1 || { echo "FMA_TEST: FAIL (verilator FLEN=$fl)"; exit 1; }
  done
  rm -f $W/res_*.txt
  run() {   # flen op fmt
    local v=$W/fma_$1_$2_$3.vec
    $W/fp_vecgen fma $2 $3 $1 $N $((SEED * 1000 + $2 * 10 + $3)) > $v
    local r; r=$($W/v$1/vsim +vec=$v | grep -E 'RESULT|MISMATCH|checked')
    { echo "FMA_TEST flen $1 op $2 fmt $3: $(echo "$r" | grep RESULT) | $(echo "$r" | grep checked)"
      echo "$r" | grep MISMATCH | head -5; } > $W/res_$1_$2_$3.txt
  }
  for op in 0 1 2 3 4 5 6; do
    run 64 $op 1 &
    run 64 $op 0 &
    run 32 $op 0 &
    wait
  done
  cat $W/res_*.txt
  # a run that crashed or printed nothing counts as a failure too
  fails=$(( 21 - $(cat $W/res_*.txt | grep -c '^FMA_TEST.*RESULT: PASS') ))
  # negative control: the 101st vector's expected result, one bit flipped
  head -1000 $W/fma_64_3_1.vec | awk 'NR==101 { $7 = sprintf("%016x", xor(strtonum("0x" $7), 1)) } { print }' > $W/neg.vec
  if $W/v64/vsim +vec=$W/neg.vec | grep -q 'RESULT: FAIL'; then
    echo "FMA_TEST negative control: FAIL detected (good)"
  else
    echo "FMA_TEST negative control: NOT detected"; fails=$((fails+1))
  fi
  [ $fails = 0 ] && echo "FMA_TEST: ALL PASS ($N per operation and format)" || echo "FMA_TEST: $fails FAILED"
)

misc_test() (
  set -u
  N=${1:-100000}
  SEED=${2:-1}
  ROOT=$(cd "$(dirname "$0")/../.." && pwd)
  W=${WORK:-/tmp/fpu_misc}
  mkdir -p $W
  SF=$HOME/riscv-tools
  gcc -O2 -Wall -o $W/fp_vecgen $ROOT/tb/fpu/fp_vecgen.c -I$SF/include/softfloat \
      -L$SF/lib -lsoftfloat -Wl,-rpath,$SF/lib || { echo "MISC_TEST: FAIL (generator build)"; exit 1; }
  for fl in 64 32; do
    verilator --binary --timing -j 4 -Wno-fatal -Wno-lint -Wno-style -GFLEN=$fl \
        --top-module tb_fp_misc --Mdir $W/v$fl -o vsim \
        $ROOT/rtl/fpu/fpu_pkg.sv $ROOT/rtl/fpu/fp_lzc.sv $ROOT/rtl/fpu/fp_round.sv \
        $ROOT/rtl/fpu/fp_misc.sv $ROOT/tb/fpu/tb_fp_misc.sv > $W/v$fl.build.log 2>&1 \
        || { echo "MISC_TEST: FAIL (verilator FLEN=$fl)"; exit 1; }
  done
  rm -f $W/res_*.txt
  run() {   # flen op fmt
    local v=$W/misc_$1_$2_$3.vec
    $W/fp_vecgen misc $2 $3 $1 $N $((SEED * 1000 + $2 * 10 + $3 + 700)) > $v
    local r; r=$($W/v$1/vsim +vec=$v | grep -E 'RESULT|MISMATCH|checked')
    { echo "MISC_TEST flen $1 op $2 fmt $3: $(echo "$r" | grep RESULT) | $(echo "$r" | grep checked)"
      echo "$r" | grep MISMATCH | head -5; } > $W/res_$1_$2_$3.txt
  }
  total=0
  for op in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    run 64 $op 0 & total=$((total+1))
    [ $op != 10 ] && { run 64 $op 1 & total=$((total+1)); }
    [ $op != 15 ] && { run 32 $op 0 & total=$((total+1)); }
    wait
  done
  cat $W/res_*.txt
  fails=$(( total - $(cat $W/res_*.txt | grep -c '^MISC_TEST.*RESULT: PASS') ))
  head -500 $W/misc_64_11_1.vec | awk 'NR==55 { $7 = sprintf("%016x", xor(strtonum("0x" $7), 1)) } { print }' > $W/neg.vec
  if $W/v64/vsim +vec=$W/neg.vec | grep -q 'RESULT: FAIL'; then
    echo "MISC_TEST negative control: FAIL detected (good)"
  else
    echo "MISC_TEST negative control: NOT detected"; fails=$((fails+1))
  fi
  [ $fails = 0 ] && echo "MISC_TEST: ALL PASS ($total runs x $N)" || echo "MISC_TEST: $fails FAILED (of $total runs)"
)

case "${1:-all}" in
  div)  shift; div_test "$@" ;;
  fma)  shift; fma_test "$@" ;;
  misc) shift; misc_test "$@" ;;
  all)  shift; div_test "$@"; fma_test "$@"; misc_test "$@" ;;
  *)    echo "usage: $0 <div|fma|misc|all> [N] [SEED]"; exit 1 ;;
esac
