#!/usr/bin/env bash

set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
PREFIX="${PREFIX:-riscv64-unknown-elf-}"
WORK="${MATRIX_WORK:-$ROOT/work_bench}" 
OUT="${OUT:-$ROOT/results.csv}"   
mkdir -p "$WORK"

DEFAULT_BENCHES="$(ls "$ROOT"/sw/bench/*.c 2>/dev/null | xargs -n1 basename | sed 's/\.c$//' | tr '\n' ' ') test_wb"
BENCHES="${BENCHES:-$DEFAULT_BENCHES}"

declare -A PREDNAME=( [0]="none" [1]="BTFNT" [2]="bimodal2b" [3]="bimodal1b" [4]="gshare" [5]="TAGE" [6]="TAGE-ovr" [7]="Bi-Mode")
declare -A POLNAME=( [0]="LRU" [1]="1b" [2]="Random" [3]="FIFO" [4]="NRU" [5]="PLRU" [6]="SLRU")

RTL="$ROOT/rtl/riscv_pkg.sv $(ls "$ROOT"/rtl/*.sv | grep -v riscv_pkg)"

HEADER="study,benchmark,policy,predictor,ways,sets,write_policy,status,cycles,instret,stall_cache,stall_hazard,stall_muldiv,flushes,icache_hits,icache_misses,dcache_hits,dcache_misses,mem_rd_words,mem_wr_words,writebacks,br_lookups,br_predict_taken,br_mispredicts,btb_target_misses,overlap_miss_cycles,cpi,prefetch,sb_hits,sb_hit_wait_cycles,sb_pf_issued,sb_pf_unused"

build_benches() {
  echo "== building benchmarks: $BENCHES =="
  for b in $BENCHES; do
    if [ -f "$ROOT/sw/bench/$b.c" ]; then
      ( cd "$ROOT/sw/bench" && make PROG="$b" >/dev/null 2>&1 ) \
        && echo "   built $b.hex" \
        || { echo "   !! FAILED to build $b"; }
    elif [ -f "$ROOT/sw/$b.hex" ]; then
      cp "$ROOT/sw/$b.hex" "$ROOT/sw/bench/$b.hex"   # e.g. test_wb
      echo "   using existing $b.hex"
    else
      echo "   !! no source for $b"
    fi
  done
}

build_sim() {
  local wb=$1 pol=$2 ways=$3 sets=$4 pred=${5:-0} pf=${6:-0}
  local bin="$WORK/sim_wb${wb}_pol${pol}_${ways}w_${sets}s_p${pred}"
  [ "$pf" != "0" ] && bin="${bin}_f${pf}"    # pf=0 keeps the old names
  if [ "${SIM:-iverilog}" = "verilator" ]; then
    local mdir="${bin/sim_/vl_}"
    if [ ! -f "$mdir/vsim" ]; then
      
      verilator --binary --timing -j 2 --unroll-count 4096 ${VL_EXTRA:-} -Wno-fatal -Wno-lint \
        -Wno-style --top-module tb_isa -GWB=$wb -GPOL=$pol -GWAYS=$ways \
        -GSETS=$sets -GPRED=$pred -GPF=$pf --Mdir "$mdir" -o vsim \
        $RTL "$ROOT/tb/tb_isa.sv" >/dev/null 2>&1 \
        || { echo "BUILD_FAIL" ; return 1; }
    fi
    echo "$mdir/vsim"
    return 0
  fi
  if [ ! -f "$bin" ]; then
    iverilog -g2012 -o "$bin" $RTL "$ROOT/tb/tb_isa.sv" \
      -P tb_isa.WB=$wb -P tb_isa.POL=$pol \
      -P tb_isa.WAYS=$ways -P tb_isa.SETS=$sets -P tb_isa.PRED=$pred \
      -P tb_isa.PF=$pf 2>/dev/null \
      || { echo "BUILD_FAIL" ; return 1; }
  fi
  echo "$bin"
}

run_cell() {
  local study=$1 bench=$2 wb=$3 pol=$4 ways=$5 sets=$6 pred=${7:-0} pf=${8:-0}
  local wp; [ "$wb" = "1" ] && wp="WB" || wp="WT"
  local pname="${POLNAME[$pol]:-P$pol}"
  local prname="${PREDNAME[$pred]:-B$pred}"
  local hex="$ROOT/sw/bench/$bench.hex"

  if [ ! -f "$hex" ]; then
    echo "$study,$bench,$pname,$prname,$ways,$sets,$wp,NOHEX,0,0,0,0,0,0,0,0,0,0,0,0,0,0" >> "$OUT"
    return
  fi

  local bin; bin=$(build_sim "$wb" "$pol" "$ways" "$sets" "$pred" "$pf")
  if [ "$bin" = "BUILD_FAIL" ] || [ -z "$bin" ]; then
    echo "$study,$bench,$pname,$prname,$ways,$sets,$wp,BUILDFAIL,0,0,0,0,0,0,0,0,0,0,0,0,0,0" >> "$OUT"
    return
  fi

  # run, capture RESULT and the CSV data line (the one that is NOT the header)
  local log
  if [ "${SIM:-iverilog}" = "verilator" ]; then
    log=$(timeout "${SIM_TIMEOUT:-180}" "$bin" "+hex=$hex" 2>/dev/null)
  else
    log=$(timeout "${SIM_TIMEOUT:-180}" vvp "$bin" "+hex=$hex" 2>/dev/null)
  fi
  local result; result=$(echo "$log" | grep -o "RESULT: PASS" | head -1)
  local csv;    csv=$(echo "$log" | grep "^CSV," | grep -v "cycles,instret" | head -1)
  local sb="0,0,0,0"
  if [ "$pf" != "0" ]; then
    sb=$(echo "$log" | grep "^SB," | head -1); sb="${sb#SB,}"
    [ -n "$sb" ] || csv=""                    # PF on but no SB line: not a PASS
  fi

  if [ "$result" = "RESULT: PASS" ] && [ -n "$csv" ]; then
    # strip the leading "CSV," tag -> 13 numeric fields
    local nums="${csv#CSV,}"
    # cpi = cycles/instret (field 1 / field 2), computed in awk
    local cpi; cpi=$(echo "$nums" | awk -F',' '{ if ($2>0) printf "%.4f", $1/$2; else print "0" }')
    echo "$study,$bench,$pname,$prname,$ways,$sets,$wp,PASS,$nums,$cpi,$pf,$sb" >> "$OUT"
    printf "   %-3s %-10s %-6s %-9s %dw/%-3ds %-2s pf%s  CPI=%s\n" "$study" "$bench" "$pname" "$prname" "$ways" "$sets" "$wp" "$pf" "$cpi"
  else
    echo "$study,$bench,$pname,$prname,$ways,$sets,$wp,FAIL,0,0,0,0,0,0,0,0,0,0,0,0,0,0" >> "$OUT"
    printf "   %-3s %-10s %-6s %dw/%-3ds %-2s  FAIL\n" "$study" "$bench" "$pname" "$ways" "$sets" "$wp"
  fi
}


STUDIES="${STUDIES:-S1 S1b S2 S2b S3 S4 S5 S6}"

BP="${BASE_POL:-0}"
want() { case " $STUDIES " in *" $1 "*) return 0;; *) return 1;; esac; }

run_grid() {
  echo "$HEADER" > "$OUT"

  want S1 && {
  echo "== S1 associativity (LRU, WT): DM / 2-way / 4-way =="
  for b in $BENCHES; do
    run_cell S1 "$b" 0 "$BP" 1 128   # DM
    run_cell S1 "$b" 0 "$BP" 2 64    # 2-way
    run_cell S1 "$b" 0 "$BP" 4 32    # 4-way
  done
  }

  want S1b && {
  echo "== S1b associativity (LRU, WB): DM / 2-way / 4-way =="
  for b in $BENCHES; do
    run_cell S1b "$b" 1 "$BP" 1 128   # DM
    run_cell S1b "$b" 1 "$BP" 2 64    # 2-way
    run_cell S1b "$b" 1 "$BP" 4 32    # 4-way
  done
  }

  want S2 && {
  echo "== S2 policy (4-way, WT): all policies =="
  for b in $BENCHES; do
    for pol in "${!POLNAME[@]}"; do
      run_cell S2 "$b" 0 "$pol" 4 32
    done
  done
  }

  want S2b && {
  echo "== S2b policy (4-way, WB): all policies =="
  for b in $BENCHES; do
    for pol in "${!POLNAME[@]}"; do
      run_cell S2b "$b" 1 "$pol" 4 32
    done
  done
  }

  want S3 && {
  echo "== S3 write policy (2-way, LRU): WT vs WB =="
  for b in $BENCHES; do
    run_cell S3 "$b" 0 "$BP" 2 64    # WT
    run_cell S3 "$b" 1 "$BP" 2 64    # WB
  done
  }

  want S4 && {
  echo "== S4 capacity (4-way LRU WB, gshare): 4 KB vs 8 KB D-cache =="
  for b in $BENCHES; do
    run_cell S4 "$b" 1 "$BP" 4 32 4    # 4 KB
    run_cell S4 "$b" 1 "$BP" 4 64 4    # 8 KB
  done
  }

  want S5 && {
  echo "== S5 predictors (4-way LRU, WB): the Phase 6 comparison =="

for pred in ${S5_PREDS:-0 1 3 2 4 7 5 6}; do
  for bench in $BENCHES; do
    run_cell S5 "$bench" 1 "$BP" 4 32 "$pred"
  done
done
  }

  want S6 && {
  echo "== S6 final configs (4-way LRU WB): gshare/TAGE x stream buffer off/mode 2 =="
  for pred in ${S6_PREDS:-4 5}; do
    for pf in ${S6_PFS:-0 2}; do
      for bench in $BENCHES; do
        run_cell S6 "$bench" 1 "$BP" 4 32 "$pred" "$pf"
      done
    done
  done
  }

  want S7 && {
  echo "== S7 capacity x policy (4-way WB, no predictor): 1 .. 16 KB D-cache =="
  for sets in ${S7_SETS:-8 16 32 64 128}; do
    for b in $BENCHES; do
      for pol in 0 1 2 3 4 5 6; do
        run_cell S7 "$b" 1 "$pol" 4 "$sets"
      done
    done
  done
  }

  want S8 && {
  echo "== S8 capacity x predictor (4-way LRU WB): 1 .. 16 KB D-cache =="
  for sets in ${S8_SETS:-8 16 32 64 128}; do
    for pred in ${S8_PREDS:-0 1 3 2 4 7 5}; do
      for bench in $BENCHES; do
        run_cell S8 "$bench" 1 "$BP" 4 "$sets" "$pred"
      done
    done
  done
  }

echo "== wrote $OUT ($(($(wc -l < "$OUT") - 1)) data rows) =="
}

if [ "${1:-}" = "--check" ]; then
  [ -f "$OUT" ] || { echo "no $OUT to check against - run without --check first"; exit 1; }
  TMP="$WORK/results_recheck.csv"
  cp "$OUT" "$WORK/results_committed.csv"
  OUT="$TMP"
  build_benches
  run_grid
  if diff -q "$WORK/results_committed.csv" "$TMP" >/dev/null; then
    echo "DETERMINISM OK: rerun identical to committed results.csv"
    exit 0
  else
    echo "DETERMINISM FAIL: rerun differs from results.csv"
    diff "$WORK/results_committed.csv" "$TMP" | head -20
    exit 1
  fi
fi

[ "${SKIP_BENCH_BUILD:-0}" = 1 ] || build_benches   # 1: parallel runs share one build
run_grid
