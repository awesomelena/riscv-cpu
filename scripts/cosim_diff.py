#!/usr/bin/env python3
# Compares one program run on my processor with the same run on Spike,
# the reference RISC-V simulator.
#
# How to run:
#   python3 cosim_diff.py spike.log dut.trace
#
# spike.log = instructions executed by Spike
# dut.trace = instructions executed by the processor
#
# Exit code 0 = both runs are the same
# Exit code 1 = they differ, and the first difference is printed

import re
import sys

SPIKE_RE = re.compile(
    r"core\s+\d+:\s+\d+\s+0x([0-9a-f]+)\s+\(0x([0-9a-f]+)\)(.*)$")
REG_RE = re.compile(r"\bx\s*(\d+)\s+0x([0-9a-f]+)")
FREG_RE = re.compile(r"\bf\s*(\d+)\s+0x([0-9a-f]+)")


TOHOST = 0x8000_8000   # fixed by link.ld; every test and benchmark reports here


def parse_spike(path):
    lines = []
    fwrites = []
    tohost_idx = None
    boot = 0                        # boot-ROM instructions Spike retired
    for raw in open(path, errors="replace"):
        m = SPIKE_RE.search(raw)
        if not m:
            continue
        pc = int(m.group(1), 16)
        if pc < 0x8000_0000:        # skip Spike's boot ROM
            boot += 1
            continue
        instr = int(m.group(2), 16)
        rest = m.group(3)
        if tohost_idx is None and re.search(r"\bmem\s+0x0*%x\b" % TOHOST, rest):
            tohost_idx = len(lines)
        for fm in FREG_RE.finditer(rest):
            fwrites.append((len(lines), int(fm.group(1)), int(fm.group(2), 16)))
        rm = REG_RE.search(rest)
        if rm and int(rm.group(1)) != 0:
            val = int(rm.group(2), 16)
        
            if (instr & 0x7f) == 0x73 and (instr >> 12) & 7 and \
               (instr >> 20) in (0xB02, 0xC02):
                val = (val - boot) & 0xFFFF_FFFF
            lines.append(f"{pc:08x} {instr:08x} x{int(rm.group(1))} "
                         f"{val:08x}")
        else:
            lines.append(f"{pc:08x} {instr:08x}")
    return lines, tohost_idx, fwrites


def parse_dut(path):
    return [ln.strip() for ln in open(path) if ln.strip()]


def check_fp(fwrites, tohost_idx, ftrace_path):
    ref = {}
    for idx, rd, val in fwrites:
        if idx <= tohost_idx:
            ref.setdefault(rd, []).append((idx, val))
    dut = {}
    for ln in parse_dut(ftrace_path):
        rd, val = ln.split()
        dut.setdefault(int(rd[1:]), []).append(int(val, 16))
    for rd in sorted(set(ref) | set(dut)):
        r, d = ref.get(rd, []), dut.get(rd, [])
        for k in range(max(len(r), len(d))):
            if k >= len(r) or k >= len(d) or r[k][1] != d[k]:
                rv = (f"{r[k][1]:016x} (instruction #{r[k][0]})"
                      if k < len(r) else "(none)")
                dv = f"{d[k]:016x}" if k < len(d) else "(none)"
                print(f"FP DIVERGENCE: f{rd}, write #{k} of that register:")
                print(f"   spike: {rv}")
                print(f"   dut:   {dv}")
                sys.exit(1)
    return sum(len(v) for v in ref.values())


def main():
    if len(sys.argv) < 3:
        sys.exit("usage: python3 cosim_diff.py spike.log dut.trace")
    ref, tohost_idx, fwrites = parse_spike(sys.argv[1])
    dut = parse_dut(sys.argv[2])
    ftrace = sys.argv[3] if len(sys.argv) > 3 else None
    ctx = 5

    if tohost_idx is None:
        print("COSIM FAIL: spike never stored to tohost - the program did "
              "not report a result (check the ELF / link script)")
        sys.exit(1)
    need = tohost_idx + 1
    if len(dut) < need:
        for i in range(len(dut)):
            if ref[i] != dut[i]:
                break
        else:
            print(f"COSIM FAIL: dut trace ends after {len(dut)} retired "
                  f"instructions; spike's program runs to #{need - 1} "
                  f"(the tohost store). The dut stopped early.")
            if dut:
                print(f"   last dut: {dut[-1]}")
            print(f"   next ref: {ref[len(dut)]}")
            sys.exit(1)

    n = need
    for i in range(n):
        if ref[i] != dut[i]:
            print(f"DIVERGENCE at retired instruction #{i}:")
            print(f"{'':12}{'SPIKE (reference)':34} DUT (your core)")
            for j in range(max(0, i - ctx), min(n, i + 2)):
                mark = ">>" if j == i else "  "
                print(f"{mark} #{j:<7} {ref[j]:34} {dut[j]}")
            sys.exit(1)

    nf = check_fp(fwrites, tohost_idx, ftrace) if ftrace else None

    print(f"traces MATCH for {n} retired instructions, whole program "
          f"through the tohost store (#{tohost_idx}) "
          f"(spike logged {len(ref)}, dut logged {len(dut)})")
    if nf is not None:
        print(f"FP writes MATCH: {nf} f-register writes, each register's "
              f"sequence")
    if len(dut) > len(ref):
        print("note: dut tail beyond spike's exit "
              "(e.g. ebreak after the tohost store) - this is normal")
    if len(ref) > len(dut):
        tail_pcs = {ln.split()[0] for ln in ref[len(dut):]}
        if len(tail_pcs) <= 2:
            print(f"note: spike's extra {len(ref) - len(dut)} lines are "
                  "the post-tohost spin loop (HTIF polls periodically) "
                  "- this is normal")
        else:
            print("warning: spike ran past the dut through varied code - "
                  "check that the dut actually reached the tohost write")
    sys.exit(0)


if __name__ == "__main__":
    main()
