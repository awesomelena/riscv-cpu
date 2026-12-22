# riscv-cpu

**A 32-bit RISC-V processor with configurable caches and branch predictors, running at 100 MHz on a PYNQ-Z2 FPGA board.**

This is my bachelor's thesis project at the School of Electrical Engineering, University of Belgrade.
I wrote the whole processor in SystemVerilog: a 5-stage pipeline, caches, seven cache replacement
algorithms, seven branch predictors, a floating-point unit and a small system around it with an
HDMI text console. The main question of the thesis is simple: **how much does each cache and
branch-prediction idea really help, and how much hardware does it cost?** To answer it, every
part can be swapped with a parameter, and every version is tested and measured the same way.

![The whole system](docs/img/readme/system.svg)

## At a glance

| | |
|---|---|
| **Instruction set** | RV32IMFD + Zicsr + Zba/Zbb (integer, multiply/divide, single and double floating point, bit manipulation), machine mode |
| **Pipeline** | 5 stages, in order, full forwarding |
| **Clock** | 100 MHz on the PYNQ-Z2 (Xilinx Zynq-7020), in every configuration I checked |
| **CoreMark** | **3.139 CoreMark/MHz** measured on the board (314 iterations per second) |
| **Caches** | instruction cache 1–16 KB; data cache 1–16 KB, 1/2/4/8 ways, write-through or write-back, 7 replacement algorithms; optional stream buffer |
| **Branch prediction** | BTFNT, 1-bit and 2-bit counters, gshare, Bi-Mode, TAGE and TAGE with override |
| **Floating point** | F + D in hardware, 1.57× faster on Embench-IoT than software floating point |
| **Size on the chip** | 19,574 LUTs (37 %) with the FPU, 11,002 LUTs (21 %) without it |
| **Board vs. simulation** | every number the board prints matches the RTL simulation **cycle for cycle** |

## What is inside

### The pipeline

![Detailed datapath](docs/img/readme/pipeline.png)
<sub>Every register, multiplexer and forwarding path of the core. Click the picture to see it in full size.</sub>

The core is a classic five-stage pipeline: fetch (IF), decode (ID), execute (EX), memory (MEM) and
write-back (WB). Some details I am happy with:

- **Forwarding without long paths.** The forwarding choice is computed one stage early, in ID, so
  the EX stage only has a multiplexer left. This was needed to reach 100 MHz.
- **Late branches.** A branch that needs a value still being loaded from memory does not wait for
  it in EX. It goes through EX unresolved and is checked one stage later, in MEM.
- **Decoupled fetch.** An instruction-cache miss stops only the fetch stage. Older instructions keep
  going and drain.
- **Multiply and divide.** The multiplier is pipelined on 4 DSP blocks. The divider does 2 bits per
  cycle and stops as soon as it knows the answer, so a divide takes 4 to 19 cycles.
- **Precise traps and interrupts.** Buttons and switches raise interrupts through a small
  interrupt controller.
- **Floating-point unit.** It sits next to EX: a pipelined fused multiply-add (8 cycles), a divide /
  square-root unit and a unit for compares, conversions and moves. Integer code runs exactly as fast
  as before; the FPU is only a parameter (`FPU = 0, 1, 2`).

### Caches and memory

![Memory system](docs/img/readme/memory.png)

Both caches are the same module with different parameters. A line is 32 bytes and moves in a burst
of 8 words. The main memory is block RAM with an **artificial 30-cycle delay**, made with counters,
so that it behaves like real DRAM. Without the delay a miss would be cheap and the replacement
algorithms would all look the same. The memory can hold two requests at once, so the refill of a
new line and the write-back of a dirty one overlap (about 46 cycles instead of 76).

The replacement algorithm is a separate module behind one small interface (which line was used,
which line was filled, which line should go). Adding a new algorithm does not touch the cache:

| Algorithm | Idea | LUTs* | Flip-flops* |
|---|---|---|---|
| LRU | throw out the line that was used longest ago (exact order, a stack of way numbers) | 198 | 264 |
| pseudo-LRU | a tree of 3 bits points to the "older" half | 284 | 96 |
| NRU | one "recently used" bit per line | 210 | 128 |
| 1-bit | one bit per set remembers which half was used last | 126 | 33 |
| FIFO | throw out the line that came in first (a 2-bit counter per set) | 157 | 64 |
| Random | a 16-bit LFSR picks the line | 3 | 16 |
| SLRU | lines start "on probation" and become "protected" after a hit | 232 | 329 |

\* cost of the algorithm alone, 4-way data cache with 32 sets. The algorithms follow the definitions
from my course at ETF and from D. Gille's thesis (KTH, 2007), and they are checked against models
written straight from those definitions.

### Branch predictors

All predictors sit behind one interface and share the same branch target buffer (BTB, 64 or 256
entries), so they differ only in how they guess the direction. Each predictor learns from the
exact entries it used at fetch time; doing this right raised TAGE's accuracy on CoreMark from
91.5 % to 96.7 %.

| Predictor | How it guesses | LUTs |
|---|---|---|
| BTFNT | static: backward branches taken, forward ones not | 289 |
| 1-bit / 2-bit counters | a table of counters indexed by the branch address | 284 / 294 |
| gshare | counters indexed by address XOR global history | 368 |
| Bi-Mode | two tables (mostly taken / mostly not taken) and a choice table | 409 |
| TAGE | a base table plus four tagged tables with history lengths 4, 8, 16 and 32 | 678 |
| TAGE with override | gshare guesses first, TAGE corrects it one cycle later | 743 |

## Results

### CoreMark

![CoreMark step by step](docs/img/readme/coremark.png)

Each bar is one improvement, measured in simulation. On the board the final design gives
**3.139 CoreMark/MHz** (3.053 without the Zba/Zbb instructions). That puts it next to cores like
SiFive's E31, and it includes real caches and the slow 30-cycle memory.

### Replacement algorithms

![Replacement algorithms](docs/img/readme/policies.png)

- **Pseudo-LRU gives the same hit rate as LRU with about a third of the flip-flops** (96 against
  264); the number of LUTs is similar. NRU is even a bit better than LRU, at every cache size from
  1 to 16 KB.
- **The size of the cache matters much more than the algorithm.** Going from 4 to 8 KB adds almost
  4 points of hit rate; the best algorithm adds about 0.6. The bigger the cache, the less the
  algorithm matters.
- **No algorithm wins everywhere.** On a loop that touches one more line than the set can hold,
  LRU and FIFO always throw out the line that is needed next, and Random wins. On binary search,
  LRU is best.
- That is why the board uses an **8 KB 4-way data cache with pseudo-LRU**: at that size it has more
  hits than LRU (95.01 % against 94.68 %) and fewer than half of its flip-flops.

### Branch predictors

![Branch predictors](docs/img/readme/predictors.png)

- On my 12 small programs, **Bi-Mode is the most accurate** (93.95 %).
- On real code (Embench-IoT and CoreMark) **TAGE wins** (87.7 % and 96.7 %), because it can tell
  apart branches that share a table entry in the simpler predictors.
- A bigger table helps gshare and Bi-Mode, but almost does not help the 2-bit counters: their
  problem is not the size, it is that they do not use history.
- The gain from a predictor is the same number of cycles for every cache size, so it matters more
  when the cache is good (10.6 % faster with a 1 KB data cache, 16.5 % with 16 KB).

### Floating point

![FPU speed-up](docs/img/readme/fpu.png)

Embench's four floating-point programs, timed on the board against the same programs with
software floating point. The geometric mean over all of Embench-IoT is **1.57×**.

## How it is tested

I tried to follow one rule: **a check is only useful if it can fail.** So the checks come with a
control case that must fail, to show that the check really looks at something.

- **Instruction set:** the official riscv-tests (89 of 89 with write-through, 88 of 88 with
  write-back) plus my own directed tests, one for every bug I found.
- **Spike co-simulation:** whole programs are run on the RTL and on Spike, the reference RISC-V
  simulator, and compared instruction by instruction.
- **Caches:** a reference model in Python predicts every hit and miss of a random access stream; the
  real cache must give the same sequence for all seven algorithms.
- **Timing changes:** every change made only for timing keeps the old logic in simulation as a
  "shadow" and checks on every cycle that both give the same result.
- **Mutation tests:** 15 of 15 deliberately injected bugs were caught.
- **Code coverage** (Verilator, 834 runs merged): **96.6 % of lines, 91.6 % of branches and
  78.9 % of signal bits toggled** in the thesis part of the design. Without code that cannot run
  in this build (the FPU when it is off, simulation-only checks, unreachable defaults) it is 99.6 %
  of lines and 97.3 % of branches. Every replacement algorithm and predictor is at 100 % of lines.
- **One command runs everything:** `scripts/regress.sh` (58 checks, all passing).
- **Board:** every board program has a testbench that replays it in simulation with the same button
  presses. The board and the simulation agree to the cycle.

## Try it

You need Linux or WSL2 with Icarus Verilog 12, Verilator 5, cocotb 2, `riscv64-unknown-elf-gcc`,
Spike and Python 3. For the board you need Vivado 2025.2.

```bash
bash scripts/run_riscv_tests.sh                          # instruction-set tests (write-through)
WB=1 POL=5 PRED=5 bash scripts/run_riscv_tests.sh        # write-back, pseudo-LRU, TAGE
QUICK=1 bash scripts/regress.sh                          # 46 checks, about an hour
bash scripts/regress.sh                                  # all 58 checks, several hours
bash scripts/cosim.sh sw/bench/sort.elf                  # compare with Spike instruction by instruction
SIM=verilator bash scripts/run_matrix.sh                 # all 432 measurements, into results.csv
```

The configuration is picked with environment variables:

| Variable | Meaning | Values |
|---|---|---|
| `WB` | data cache write policy | 0 write-through, 1 write-back |
| `POL` | replacement algorithm | 0 LRU, 1 1-bit, 2 Random, 3 FIFO, 4 NRU, 5 pseudo-LRU, 6 SLRU |
| `PRED` | branch predictor | 0 none, 1 BTFNT, 2 2-bit, 3 1-bit, 4 gshare, 5 TAGE, 6 TAGE override, 7 Bi-Mode |
| `PF` | stream buffer | 0 off, 1 next line, 2 confirmed stream |

**On the board.** Bitstreams are not in the repository (they are large), so build one first:

```bash
vivado -mode batch -source scripts/board_build.tcl -tclargs 0 launcher.hex demo 5 5 4 1 4 2 0 16 256 8
```

Then open Vivado's Hardware Manager, connect to the board (JTAG jumper on, micro-USB cable in) and
program the `.bit` file. A menu appears on the HDMI monitor:
the buttons start a program that measures its own CPI, an interrupt demo and a small paint program.

## Repository layout

```
rtl/            the processor: core, caches, replacement algorithms, predictors, memory, peripherals
rtl/fpu/        the floating-point unit
rtl/video/      HDMI output: timing, text buffer, font, TMDS encoder
rtl/board/      the top level for the PYNQ-Z2
tb/             testbenches (instruction-set runner, system tests, board replays)
tb/cocotb/      cache and replacement-algorithm tests, reference cache model
tb/fpu/         FPU unit testbenches against Berkeley SoftFloat
sw/             test programs, the 12 benchmark programs, CoreMark, Embench support, board demos
scripts/        test, measurement and Vivado scripts
constraints/    PYNQ-Z2 pins and clock
docs/           figures and images
```

## License

This project is released under the [MIT License](LICENSE). CoreMark in `sw/coremark/` is
EEMBC's work and keeps its own license (`sw/coremark/LICENSE.md`).
