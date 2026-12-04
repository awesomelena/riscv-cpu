#!/usr/bin/env bash
# cosim.sh - run one ELF on both Spike and the core, diff the traces.
#
# Usage:   ./scripts/cosim.sh path/to/program.elf
# Example: cd sw && make && cd .. && ./scripts/cosim.sh sw/test.elf
#
# Requirements: spike on PATH, iverilog, riscv gcc, python3.
# The ELF must follow the project conventions: linked at 0x80000000
# with a tohost symbol (sw/link.ld does all of this) and terminate by
# storing to tohost - Spike exits on that store (HTIF convention), the
# testbench likewise.

set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
PREFIX="${PREFIX:-riscv64-unknown-elf-}"

WORK="${WORK:-$ROOT/work_cosim}"
SPIKE_TIMEOUT="${SPIKE_TIMEOUT:-600}"

[ $# -ge 1 ] || { echo "usage: $0 <elf>"; exit 1; }
ELF="$1"
NAME=$(basename "$ELF" .elf)
mkdir -p "$WORK"

WB="${WB:-0}"; PRED="${PRED:-0}"

MEM_KB="${MEM_KB:-64}"; TIMEOUT="${TIMEOUT:-2000000}"
WBFLAG=""; [ "$WB" = "1" ] && WBFLAG="-P tb_isa.WB=1"
PREDFLAG="-P tb_isa.PRED=$PRED"

PF="${PF:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.PF=$PF"

POL="${POL:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.POL=$POL"

FPU="${FPU:-0}"
PREDFLAG="$PREDFLAG -P tb_isa.FPU=$FPU"

EXTRA_P="${EXTRA_P:-}"
PREDFLAG="$PREDFLAG $EXTRA_P"

[ -f "$ELF" ] || { echo "COSIM FAIL: no such ELF: $ELF (expected e.g. sw/bench/mix_kernel.elf)"; exit 1; }


SPIKE_DEF=rv32im_zba_zbb_zicsr_zifencei
[ "$FPU" -eq 1 ] && SPIKE_DEF=rv32imf_zba_zbb_zicsr_zifencei
[ "$FPU" -gt 1 ] && SPIKE_DEF=rv32imfd_zba_zbb_zicsr_zifencei
SPIKE_ISA="${SPIKE_ISA:-$SPIKE_DEF}"
timeout $SPIKE_TIMEOUT spike --isa=$SPIKE_ISA --priv=m --pmpregions=0 -l --log-commits "$ELF" 2> "$WORK/$NAME.spike.log"
[ $? -eq 124 ] && { echo "COSIM FAIL: spike did not finish within $SPIKE_TIMEOUT s (WFI? infinite loop?)"; exit 1; }
SPIKE_LINES=$(grep -c 'core ' "$WORK/$NAME.spike.log")
echo "spike done: $SPIKE_LINES log lines"
[ "$SPIKE_LINES" -gt 0 ] || { echo "COSIM FAIL: spike logged 0 instructions - check spike on PATH and the ELF"; tail -3 "$WORK/$NAME.spike.log"; exit 1; }


SIM="$WORK/sim_cosim_wb${WB}_p${PRED}_f${PF}_m${MEM_KB}" 
[ "$POL" != "0" ] && SIM="${SIM}_pol${POL}"            
[ "$FPU" != "0" ] && SIM="${SIM}_fpu${FPU}"   
[ -n "$EXTRA_P" ] && SIM="${SIM}_x$(echo "$EXTRA_P" | md5sum | cut -c1-8)"  

RUNSIM="vvp -n $(basename "$SIM")"
if [ "$FPU" -gt 0 ]; then SIM="${SIM}_vl"; RUNSIM="$(basename "$SIM")/vsim"; fi
if [ ! -e "$SIM" ] || [ -n "$(find "$ROOT/rtl" "$ROOT/tb/tb_isa.sv" -name '*.sv' -newer "$SIM" 2>/dev/null)" ]; then
  RTL="$ROOT/rtl/riscv_pkg.sv $(ls "$ROOT"/rtl/*.sv | grep -v riscv_pkg)"
  if [ "$FPU" -gt 0 ]; then
    RTL="$ROOT/rtl/fpu/fpu_pkg.sv $RTL $(ls "$ROOT"/rtl/fpu/*.sv | grep -v fpu_pkg)"
    VFLAGS=$(echo "$WBFLAG $PREDFLAG -P tb_isa.MEM_KB=$MEM_KB" | sed 's/-P tb_isa\./-G/g')
    rm -rf "$SIM"
    verilator --binary --timing -j 4 --unroll-count 4096 -Wno-fatal -Wno-lint -Wno-style \
      --top-module tb_isa $VFLAGS --Mdir "$SIM" -o vsim $RTL "$ROOT"/tb/tb_isa.sv \
      > "$WORK/vl_build.log" 2>&1 || { tail -20 "$WORK/vl_build.log"; exit 1; }
  else
    iverilog -g2012 -o "$SIM" $RTL "$ROOT"/tb/tb_isa.sv $WBFLAG $PREDFLAG -P tb_isa.MEM_KB=$MEM_KB || exit 1
  fi
fi

${PREFIX}objcopy -O binary "$ELF" "$WORK/$NAME.bin"
python3 "$ROOT/sw/bin2hex.py" "$WORK/$NAME.bin" "$WORK/$NAME.hex" > /dev/null

FTRACE=""; FTARG=""
if [ "$FPU" -gt 0 ]; then FTRACE="$WORK/$NAME.dut.ftrace"; FTARG="+ftrace=$NAME.dut.ftrace"; rm -f "$FTRACE"; fi
DUT_RESULT=$(cd "$WORK" && $RUNSIM "+hex=$NAME.hex" "+timeout=$TIMEOUT" \
                "+trace=$NAME.dut.trace" $FTARG 2>&1 | grep -a "RESULT:" | head -1)
echo "$DUT_RESULT"

case "$DUT_RESULT" in
  *"RESULT: PASS"*) ;;
  *) echo "COSIM FAIL: the dut did not report PASS (${DUT_RESULT:-no RESULT line})"; exit 1 ;;
esac

if [ -n "$FTRACE" ] && [ ! -f "$FTRACE" ]; then
  echo "COSIM FAIL: FPU=$FPU but the dut wrote no FP trace ($FTRACE)"; exit 1
fi
python3 "$ROOT/scripts/cosim_diff.py" \
  "$WORK/$NAME.spike.log" "$WORK/$NAME.dut.trace" $FTRACE
