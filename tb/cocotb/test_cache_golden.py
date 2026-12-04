import os
import random

import cocotb
from cocotb.triggers import RisingEdge, ReadOnly, ClockCycles
from cocotb.clock import Clock

from cache_model import CacheModel, is_cacheable, LINE_BYTES, POLICIES

SETS = int(os.environ.get("SETS", "32"))
WAYS = int(os.environ.get("WAYS", "4"))
POL  = int(os.environ.get("POL",  "0"))
WB   = int(os.environ.get("WB",   "0"))

DETERMINISTIC = POLICIES[POL].deterministic

CACHEABLE_BASE = 0x8000_0000


class Mirror:
    WORD_INDEX_BITS = 14            # log2(64KB / 4) - mirrors backing_mem AW
    WORD_MASK = (1 << WORD_INDEX_BITS) - 1

    def __init__(self):
        self.mem = {}

    def _widx(self, addr):
        return (addr >> 2) & self.WORD_MASK

    def read(self, addr):
        return self.mem.get(self._widx(addr), 0)

    def write(self, addr, data, strb):
        old = self.read(addr)
        new = 0
        for b in range(4):
            byte = (data if (strb >> b) & 1 else old) >> (8*b) & 0xFF
            new |= byte << (8*b)
        self.mem[self._widx(addr)] = new


async def reset(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.cpu_req_valid.value = 0
    dut.cpu_req_we.value = 0
    dut.cpu_req_addr.value = 0
    dut.cpu_req_wdata.value = 0
    dut.cpu_req_wstrb.value = 0
    dut.invalidate.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)


async def _present_and_classify(dut):
    waited = 0
    classified = None
    while classified is None:
        await ReadOnly()
        h = int(dut.stat_hit.value)
        m = int(dut.stat_miss.value)
        assert not (h and m), "stat_hit and stat_miss both high"
        ready_now = int(dut.cpu_req_ready.value)
        if h or m:
            classified = "hit" if h else "miss"
          
            await RisingEdge(dut.clk)
            if ready_now:
                return classified, waited
            break
        waited += 1
        assert waited < 600, "cache never classified the request (hang)"
        await RisingEdge(dut.clk)

    while True:
        await ReadOnly()
        ready = int(dut.cpu_req_ready.value)
        await RisingEdge(dut.clk)
        if ready:
            return classified, waited


async def _announce(dut, addr):
    dut.cpu_req_valid.value = 0
    dut.cpu_req_addr.value = addr
    await RisingEdge(dut.clk)


async def do_read(dut, ref, model, addr, errors, counts):
    await _announce(dut, addr)
    dut.cpu_req_valid.value = 1
    dut.cpu_req_we.value = 0
    dut.cpu_req_addr.value = addr

    predicted = model.access(addr, is_write=False)
    if predicted is None:
        # uncacheable: complete the handshake, no stat check
        await _complete_uncacheable(dut)
        dut.cpu_req_valid.value = 0
        return

    got_class, _ = await _present_and_classify(dut)
    dut.cpu_req_valid.value = 0

    counts[got_class] += 1
    if DETERMINISTIC and got_class != predicted:
        errors.append(f"READ @{addr:08x}: DUT={got_class} MODEL={predicted}")

    waited = 0
    while True:
        await ReadOnly()
        if int(dut.cpu_resp_valid.value):
            got = int(dut.cpu_resp_rdata.value)
            want = ref.read(addr)
            if got != want:
                errors.append(f"DATA @{addr:08x}: DUT=0x{got:08x} REF=0x{want:08x} (class={got_class})")
            await RisingEdge(dut.clk)
            break
        waited += 1
        assert waited < 600, f"no cpu_resp_valid after read @{addr:08x}"
        await RisingEdge(dut.clk)


async def _complete_uncacheable(dut):
    waited = 0
    while True:
        await ReadOnly()
        ready = int(dut.cpu_req_ready.value)
        await RisingEdge(dut.clk)
        if ready:
            break
        waited += 1
        assert waited < 600, "uncacheable req never accepted"


async def do_write(dut, ref, model, addr, data, strb, errors, counts):
    await _announce(dut, addr)
    dut.cpu_req_valid.value = 1
    dut.cpu_req_we.value = 1
    dut.cpu_req_addr.value = addr
    dut.cpu_req_wdata.value = data
    dut.cpu_req_wstrb.value = strb

    predicted = model.access(addr, is_write=True)
    ref.write(addr, data, strb)

    if predicted is None:
        await _complete_uncacheable(dut)
        dut.cpu_req_valid.value = 0
        dut.cpu_req_we.value = 0
        return

    got_class, _ = await _present_and_classify(dut)
    dut.cpu_req_valid.value = 0
    dut.cpu_req_we.value = 0

    counts[got_class] += 1
    if DETERMINISTIC and got_class != predicted:
        errors.append(f"WRITE @{addr:08x}: DUT={got_class} MODEL={predicted}")

@cocotb.test()
async def test_golden_random_soak(dut):
    model = CacheModel(SETS, WAYS, policy_code=POL, write_back=bool(WB))
    ref = Mirror()
    await reset(dut)

    errors = []
    counts = {"hit": 0, "miss": 0}

    stride = SETS * LINE_BYTES
    SEEDS = [12345, 0xBEEF, 0x1234_5678, 99, 0xC0FFEE, 7]
    OPS_PER_SEED = 600

    for si, seed in enumerate(SEEDS):
        rnd = random.Random(seed)
        
        n_sets = rnd.choice([4, 6, 8])
        lines_per_set = WAYS + rnd.choice([1, 2, 3])
        set_base = rnd.choice([0, 4, 8, 12]) % SETS
        
        addr_base = CACHEABLE_BASE + 0x8100
        addr_base &= ~0x1F
        hot_addrs = []
        for s in range(n_sets):
            for l in range(lines_per_set):
                hot_addrs.append(addr_base + ((set_base + s) % SETS)*LINE_BYTES + l*stride)
       
        write_frac = rnd.choice([0.2, 0.35, 0.5])

        for i in range(OPS_PER_SEED):
            a = rnd.choice(hot_addrs)
            if rnd.random() < write_frac:
                wsel = rnd.random()
                data = rnd.getrandbits(32)
                if wsel < 0.34:
                    waddr, strb = a, 0xF                 # sw
                elif wsel < 0.67:
                    half = rnd.choice([0, 2])            # sh
                    waddr = a + half
                    strb = 0b0011 << half
                else:
                    lane = rnd.randint(0, 3)             # sb
                    waddr = a + lane
                    strb = 1 << lane
                await do_write(dut, ref, model, waddr, data, strb, errors, counts)
            else:
                await do_read(dut, ref, model, a, errors, counts)

        
        if DETERMINISTIC and errors:
            dut._log.error(f"seed {seed} (#{si}) produced disagreements")
            for e in errors[:10]:
                dut._log.error(e)
            assert False, f"seed {seed}: {errors[0]}"
        data_errs = [e for e in errors if e.startswith("DATA")]
        assert not data_errs, f"seed {seed}: data mismatch {data_errs[0]}"

    total = counts["hit"] + counts["miss"]
    dut._log.info(f"[golden soak] {len(SEEDS)} seeds x {OPS_PER_SEED} ops = "
                  f"{len(SEEDS)*OPS_PER_SEED}, hits={counts['hit']} misses={counts['miss']}, "
                  f"{len(errors)} disagreements, deterministic={DETERMINISTIC}")
    if DETERMINISTIC:
        assert not errors, f"{len(errors)} disagreements (first: {errors[0]})"
    else:
        assert counts["miss"] > 0 and counts["hit"] > 0, \
            "non-det policy: implausible all-hit or all-miss across all seeds"
        dut._log.info("[golden soak] non-deterministic policy: counts-in-band check passed")


@cocotb.test()
async def test_golden_subword_directed(dut):
    model = CacheModel(SETS, WAYS, policy_code=POL, write_back=bool(WB))
    ref = Mirror()
    await reset(dut)
    errors = []
    counts = {"hit": 0, "miss": 0}

    base = CACHEABLE_BASE + 0x3000   # directed-test slot

    # establish a word with a recognizable pattern
    await do_write(dut, ref, model, base, 0xAABBCCDD, 0xF, errors, counts)
    # overwrite each byte lane in turn; read back the full word each time
    new_bytes = [0x11, 0x22, 0x33, 0x44]
    for lane in range(4):
        await do_write(dut, ref, model, base + lane,
                       new_bytes[lane] << (8*lane), 1 << lane, errors, counts)
        await do_read(dut, ref, model, base, errors, counts)
    # halfword stores: low half then high half
    await do_write(dut, ref, model, base, 0x5566, 0b0011, errors, counts)
    await do_read(dut, ref, model, base, errors, counts)
    await do_write(dut, ref, model, base + 2, 0x7788 << 16, 0b1100, errors, counts)
    await do_read(dut, ref, model, base, errors, counts)

    dut._log.info(f"[golden subword] {len(errors)} disagreements, WB={WB}")
    data_errs = [e for e in errors if e.startswith("DATA")]
    assert not data_errs, f"sub-word DATA mismatch (first: {data_errs[0]})"
    if DETERMINISTIC:
        assert not errors, f"sub-word mismatch (first: {errors[0] if errors else None})"


async def do_invalidate(dut, model):
    # make sure we're idle and not mid-handshake
    dut.cpu_req_valid.value = 0
    await RisingEdge(dut.clk)
    dut.invalidate.value = 1
    await RisingEdge(dut.clk)
    dut.invalidate.value = 0
    await RisingEdge(dut.clk)
    model.invalidate_all()


@cocotb.test()
async def test_golden_invalidate(dut):
    if WB:
        dut._log.info("[golden invalidate] skipped: invalidate is WT-only (illegal on WB)")
        return

    model = CacheModel(SETS, WAYS, policy_code=POL, write_back=False)
    ref = Mirror()
    await reset(dut)
    errors = []
    counts = {"hit": 0, "miss": 0}

    stride = SETS * LINE_BYTES
    base = CACHEABLE_BASE + 0x3800          # directed-test slot
    base &= ~0x1F
    lines = [base + k*64 for k in range(6)]   # 64B apart -> different sets

    for a in lines:
        await do_read(dut, ref, model, a, errors, counts)   # miss
    warm_hits_before = counts["hit"]
    for a in lines:
        await do_read(dut, ref, model, a, errors, counts)   # should hit now
    hits_gained = counts["hit"] - warm_hits_before
    assert hits_gained == len(lines), \
        f"pre-invalidate: expected {len(lines)} hits on re-read, got {hits_gained}"

    await do_invalidate(dut, model)

    miss_before = counts["miss"]
    for a in lines:
        await do_read(dut, ref, model, a, errors, counts)   # must miss
    misses_gained = counts["miss"] - miss_before
    assert misses_gained == len(lines), \
        f"post-invalidate: expected {len(lines)} misses (all cold), got {misses_gained} " \
        f"- invalidate did not flash-clear valid bits!"

    dut._log.info(f"[golden invalidate] {len(errors)} disagreements; "
                  f"all {len(lines)} lines correctly cold after FENCE.I")
    data_errs = [e for e in errors if e.startswith("DATA")]
    assert not data_errs, f"invalidate data mismatch (first: {data_errs[0]})"
    if DETERMINISTIC:
        assert not errors, f"invalidate mismatch (first: {errors[0] if errors else None})"


@cocotb.test()
async def test_golden_sequential_fill(dut):
    model = CacheModel(SETS, WAYS, policy_code=POL, write_back=bool(WB))
    ref = Mirror()
    await reset(dut)
    errors = []
    counts = {"hit": 0, "miss": 0}

    stride = SETS * LINE_BYTES
    base = CACHEABLE_BASE + 0x1000   # directed-test slot
    # access WAYS+1 distinct lines in the same set, twice around
    lines = [base + k*stride for k in range(WAYS + 1)]
    for _ in range(3):
        for a in lines:
            await do_read(dut, ref, model, a, errors, counts)

    dut._log.info(f"[golden seqfill] {len(errors)} disagreements, deterministic={DETERMINISTIC}")
    if DETERMINISTIC:
        assert not errors, f"seqfill mismatch (first: {errors[0] if errors else None})"
    else:
        assert counts["miss"] > 0, "non-det seqfill: zero misses (impossible)"
