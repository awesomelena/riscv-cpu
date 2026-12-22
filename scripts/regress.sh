#!/usr/bin/env bash

set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
LOG="$ROOT/work_regress"
mkdir -p "$LOG"
export PATH="$HOME/.local/bin:$HOME/riscv-tools/bin:$PATH"
PREFIX="${PREFIX:-riscv64-unknown-elf-}"
QUICK="${QUICK:-0}"
ONLY="${ONLY:-}"

RTL="$ROOT/rtl/riscv_pkg.sv $(ls "$ROOT"/rtl/*.sv | grep -v riscv_pkg)"
VIDEO="$(ls "$ROOT"/rtl/video/*.sv)"
VRTL="$ROOT/rtl/fpu/fpu_pkg.sv $RTL $(ls "$ROOT"/rtl/fpu/*.sv | grep -v fpu_pkg)"

N_PASS=0; N_FAIL=0; FAILED=""
T0=$(date +%s)

record() {   
  if [ "$2" = PASS ]; then N_PASS=$((N_PASS+1)); else N_FAIL=$((N_FAIL+1)); FAILED="$FAILED $1"; fi
  printf "  %-30s %-4s %s\n" "$1" "$2" "$3"
}
want() { [ -z "$ONLY" ] || [[ "$1" == *"$ONLY"* ]]; }

build_software() {
  echo "== building software =="
  ( cd "$ROOT/sw/bench" && for c in *.c; do make -s PROG="${c%.c}" >/dev/null 2>&1 || echo "  !! bench ${c%.c} failed to build"; done )
  ( cd "$ROOT/sw" && ${PREFIX}gcc -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -T link.ld \
        -o irq_test.elf irq_test.S && ${PREFIX}objcopy -O binary irq_test.elf irq_test.bin \
        && python3 bin2hex.py irq_test.bin irq_test.hex >/dev/null ) || echo "  !! irq_test failed to build"
  ( cd "$ROOT/sw/demo" && for p in hello demo_irq paint charset launcher; do make -s PROG=$p >/dev/null 2>&1 || echo "  !! demo $p failed to build"; done )
}


tb() {   # name top pass_regex file...
  local name=$1 top=$2 regex=$3; shift 3
  want "$name" || return 0
  local bin="$LOG/sim_$name"
  if ! (cd "$ROOT/tb" && iverilog -g2012 -o "$bin" -s "$top" "$@") > "$LOG/$name.build.log" 2>&1; then
    record "$name" FAIL "does not compile (see $name.build.log)"; return
  fi
  (cd "$ROOT/tb" && timeout 3600 vvp -n "$bin") > "$LOG/$name.log" 2>&1
  if grep -qE "$regex" "$LOG/$name.log" && \
     ! grep -qE "FATAL|RESULT: FAIL|TIMEOUT|SHADOW" "$LOG/$name.log"; then
    record "$name" PASS "$(grep -E "$regex" "$LOG/$name.log" | head -1 | sed 's/^ *//' | cut -c1-58)"
  else
    record "$name" FAIL "$(grep -E "FATAL|FAIL|TIMEOUT|SHADOW" "$LOG/$name.log" | head -1 | cut -c1-58)"
  fi
}

vtb() {   # name top pass_regex verilator-flags... -- tb-file
  local name=$1 top=$2 regex=$3; shift 3
  want "$name" || return 0
  local flags=(); while [ "$1" != "--" ]; do flags+=("$1"); shift; done; shift
  local d="$LOG/vsim_$name"; rm -rf "$d"
  if ! (cd "$ROOT/tb" && verilator --binary --timing -j 4 --unroll-count 4096 -Wno-fatal -Wno-lint \
          -Wno-style --top-module "$top" "${flags[@]}" --Mdir "$d" -o vsim $VRTL "$ROOT/tb/$1") \
          > "$LOG/$name.build.log" 2>&1; then
    record "$name" FAIL "does not build (see $name.build.log)"; return
  fi
  (cd "$ROOT/tb" && timeout 3600 "$d/vsim") > "$LOG/$name.log" 2>&1
  if grep -qE "$regex" "$LOG/$name.log" && \
     ! grep -qE "FATAL|RESULT: FAIL|TIMEOUT|SHADOW" "$LOG/$name.log"; then
    record "$name" PASS "$(grep -E "$regex" "$LOG/$name.log" | head -1 | sed 's/^ *|*//' | cut -c1-58)"
  else
    record "$name" FAIL "$(grep -E "FATAL|FAIL|TIMEOUT|SHADOW" "$LOG/$name.log" | head -1 | cut -c1-58)"
  fi
}

isa() {   # name VAR=val...
  local name=$1; shift
  want "$name" || return 0
  env "$@" bash "$ROOT/scripts/run_riscv_tests.sh" > "$LOG/$name.log" 2>&1
  local line; line=$(grep "passed:" "$LOG/$name.log" | tail -1 | sed 's/  */ /g')
  if echo "$line" | grep -q "failed: 0"; then record "$name" PASS "$line"
  else record "$name" FAIL "$line $(grep 'failed tests' "$LOG/$name.log")"; fi
}

cosim() {   # name elf VAR=val...
  local name=$1 elf=$2; shift 2
  want "$name" || return 0
  env "$@" bash "$ROOT/scripts/cosim.sh" "$elf" > "$LOG/$name.log" 2>&1
  if grep -q "traces MATCH" "$LOG/$name.log"; then
    record "$name" PASS "$(grep -o 'MATCH for [0-9]* retired instructions' "$LOG/$name.log")"
  else record "$name" FAIL "$(grep -iE 'diverge|mismatch|error' "$LOG/$name.log" | head -1 | cut -c1-58)"; fi
}

cocotb() {   # name makefile make-args...
  local name=$1 mk=$2; shift 2
  want "$name" || return 0
  (cd "$ROOT/tb/cocotb" && make -f "$mk" "$@") > "$LOG/$name.log" 2>&1
  local line; line=$(grep -oE "TESTS=[0-9]+ PASS=[0-9]+ FAIL=[0-9]+" "$LOG/$name.log" | tail -1)
  if [ -n "$line" ] && echo "$line" | grep -q "FAIL=0"; then record "$name" PASS "$line"
  else record "$name" FAIL "${line:-no cocotb summary (see log)}"; fi
}

# every self-checking benchmark through the flagship configuration
benches() {   # name WB PRED
  local name=$1 wb=$2 pred=$3
  want "$name" || return 0
  local bin="$LOG/sim_bench_wb${wb}_p${pred}"
  [ "${POL:-0}" != "0" ] && bin="${bin}_pol${POL}"
  # POL (env, default 0 = LRU): the D$ policy - also read by
  # run_riscv_tests.sh and cosim.sh, so POL=4 runs the groups with NRU
  iverilog -g2012 -o "$bin" $RTL "$ROOT/tb/tb_isa.sv" -P tb_isa.WB=$wb -P tb_isa.PRED=$pred \
      -P tb_isa.POL=${POL:-0} \
      > "$LOG/$name.build.log" 2>&1 || { record "$name" FAIL "does not compile"; return; }
  local ok=0 bad=""
  for hex in "$ROOT"/sw/bench/*.hex; do
    local b; b=$(basename "$hex" .hex)
    if timeout 1800 vvp -n "$bin" "+hex=$hex" 2>&1 | grep -q "RESULT: PASS"; then ok=$((ok+1)); else bad="$bad $b"; fi
  done
  if [ -z "$bad" ]; then record "$name" PASS "$ok benchmarks self-check PASS"
  else record "$name" FAIL "failing:$bad"; fi
}

build_software
echo "== regression (QUICK=$QUICK) =="

echo "-- unit benches"
tb unit_muldiv      tb_muldiv     "ALL [0-9]+ OPERATIONS PASSED"   tb_muldiv.sv ../rtl/muldiv.sv
tb unit_mul_pipe    tb_mul_pipe   "ALL [0-9]+ MULTIPLIES PASSED"   ../rtl/riscv_pkg.sv ../rtl/mul_pipe.sv tb_mul_pipe.sv
tb unit_mem         tb_mem        "errors = 0"                     tb_mem.sv ../rtl/backing_mem.sv ../rtl/mem_arbiter.sv
tb unit_equiv       tb_equiv      "zero divergences"               tb_equiv.sv
tb unit_tage        tb_tage       "RESULT: PASS"                   tb_tage.sv ../rtl/tage_predictor.sv
tb unit_uart_tx     tb_uart_tx    "errors=0"                       tb_uart_tx.sv ../rtl/uart_tx.sv
tb unit_irq_ctrl    tb_irq_ctrl   "RESULT: PASS"                   tb_irq_ctrl.sv ../rtl/irq_ctrl.sv
tb unit_vtiming     tb_video_timing "errors = 0"                   tb_video_timing.sv ../rtl/video/video_timing.sv
tb unit_tmds        tb_tmds       "errors = 0"                     tb_tmds.sv ../rtl/video/tmds_encoder.sv
tb unit_hdmi_frame  tb_hdmi_text  "RESULT: PASS"                   tb_hdmi_text.sv $VIDEO

POLICIES="../rtl/policy_lru.sv ../rtl/policy_1b.sv ../rtl/policy_fifo.sv ../rtl/policy_nru.sv ../rtl/policy_plru.sv ../rtl/policy_slru.sv"
tb unit_pol_lecture tb_lecture    "RESULT: PASS"                   tb_lecture.sv $POLICIES
tb unit_pol_gille   tb_gille      "RESULT: PASS"                   tb_gille.sv $POLICIES

echo "-- cocotb (cache + policies)"
cocotb cc_pass      Makefile                            
cocotb cc_real_dm   Makefile        CACHE=real
cocotb cc_real_4wb  Makefile        CACHE=real WAYS=4 SETS=32 WB=1
for pol in policy 1b fifo nru plru random slru; do cocotb "pol_$pol" "Makefile.$pol"; done
if [ "$QUICK" = 1 ]; then GOLD="0 5 6"; else GOLD="0 1 2 3 4 5 6"; fi
for p in $GOLD; do cocotb "golden_p$p" Makefile.golden POL=$p WAYS=4 SETS=32 WB=1; done

echo "-- ISA compliance"
isa isa_wt_p0   WB=0 PRED=0
isa isa_wb_p4   WB=1 PRED=4
[ "$QUICK" = 1 ] || isa isa_wb_p5 WB=1 PRED=5
[ "$QUICK" = 1 ] || isa isa_wt_p2 WB=0 PRED=2
[ "$QUICK" = 1 ] || isa isa_wb_p6 WB=1 PRED=6  

isa isa_wb_p5_fpu1 WB=1 PRED=5 FPU=1 SUITES="rv32ui rv32um rv32mi rv32uzba rv32uzbb custom custom_fp rv32uf"
isa isa_wb_p5_fpu2 WB=1 PRED=5 FPU=2 SUITES="rv32ui rv32um rv32mi rv32uzba rv32uzbb custom custom_fp rv32uf rv32ud"

echo "-- Spike co-simulation (instruction-by-instruction)"
cosim cosim_mix_p4      "$ROOT/sw/bench/mix_kernel.elf"     WB=1 PRED=4
[ "$QUICK" = 1 ] || cosim cosim_matmulb_p5 "$ROOT/sw/bench/matmul_blocked.elf" WB=1 PRED=5
[ "$QUICK" = 1 ] || cosim cosim_sort_p0    "$ROOT/sw/bench/sort.elf"           WB=0 PRED=0
[ "$QUICK" = 1 ] || cosim cosim_sort_p6    "$ROOT/sw/bench/sort.elf"           WB=1 PRED=6

cosim cosim_fpcsr_fpu2 "$ROOT/work_isa/fp_csr.elf"     WB=1 PRED=5 FPU=2
cosim cosim_fphaz_fpu2 "$ROOT/work_isa/fp_hazards.elf" WB=1 PRED=5 FPU=2
cosim cosim_fmadd_fpu2 "$ROOT/work_isa/fmadd.elf"      WB=1 PRED=5 FPU=2
cosim cosim_fdiv_fpu2  "$ROOT/work_isa/fdiv.elf"       WB=1 PRED=5 FPU=2
cosim cosim_fpdmem_fpu2 "$ROOT/work_isa/fp_dmem.elf"   WB=1 PRED=5 FPU=2   # FLD / FSD retire once


fpu_units() {   # name unit N
  local name=$1 unit=$2 n=${3:-}
  want "$name" || return 0
  WORK="$LOG/$name" bash "$ROOT/tb/fpu/run_units.sh" $unit $n > "$LOG/$name.log" 2>&1
  local line; line=$(grep -E '_TEST: (ALL PASS|[0-9]+ FAILED)' "$LOG/$name.log" | tail -1)
  if echo "$line" | grep -q 'ALL PASS' && grep -q 'negative control: FAIL detected' "$LOG/$name.log"; then
    record "$name" PASS "$line"
  else record "$name" FAIL "${line:-no result (see $name.log)}"; fi
}
echo "-- FPU units (SoftFloat reference)"
if [ "$QUICK" = 1 ]; then FN=20000; else FN=""; fi
for u in div fma misc; do fpu_units "fpu_$u" $u $FN; done

echo "-- benchmarks (pinned-constant self-checks)"
benches bench_wb_p4 1 4
[ "$QUICK" = 1 ] || benches bench_wt_p0 0 0

echo "-- system benches (soc + MMIO + interrupts + demos)"
tb sys_smoke     tb_core      "ALL CHECKS PASSED" tb_core.sv $RTL
tb sys_irq       tb_irq       "RESULT: PASS"      tb_irq.sv $RTL
tb sys_demo      tb_demo      "RESULT: PASS"      tb_demo.sv $RTL
tb sys_demo_irq  tb_demo_irq  "RESULT: PASS"      tb_demo_irq.sv $RTL
tb sys_paint     tb_paint     "RESULT: PASS"      tb_paint.sv $RTL
tb sys_launcher  tb_launcher  "RESULT: PASS"      tb_launcher.sv $RTL

tb sys_board     tb_board_hello "RESULT: PASS"    tb_board_hello.sv $RTL

vtb sys_board_fpu2 tb_board_hello "silicon == RTL" -GFPU=2 -- tb_board_hello.sv


T1=$(date +%s)
echo "=================================================================="
printf "  %d passed, %d failed   (%d min %d s)\n" $N_PASS $N_FAIL $(( (T1-T0)/60 )) $(( (T1-T0)%60 ))
[ $N_FAIL -eq 0 ] && echo "  ALL GREEN" || echo "  FAILED:$FAILED"
echo "  logs: $LOG/"
[ $N_FAIL -eq 0 ]
