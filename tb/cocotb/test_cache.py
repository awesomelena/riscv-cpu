import os
import random

import cocotb
from cocotb.triggers import RisingEdge, ReadOnly, ClockCycles

WORDS = 64 * 1024 // 4          # backing memory size (words)
HIT_THRESHOLD = 2               # accepted in < this many wait cycles => hit

CACHEABLE_BASE = 0x8000_0000    # matches is_cacheable in the cache
SETS, LINE_BYTES = 128, 32      # must match tb_cache_top parameters

R_SMOKE, R_BYTES, R_CONF, R_RAND, R_INVAL, R_EVICT = (
    0x0000, 0x1000, 0x2000, 0x4000, 0x8000, 0x8000 + 0x1000)


def word_index(addr: int) -> int:
    return (addr >> 2) % WORDS


class RefMem:
    def __init__(self):
        self.mem = {}                       # word index -> 32-bit value

    def read(self, addr: int) -> int:
        return self.mem.get(word_index(addr), 0)

    def write(self, addr: int, data: int, strb: int):
        old = self.read(addr)
        new = 0
        for b in range(4):
            byte = (data if (strb >> b) & 1 else old) >> (8 * b) & 0xFF
            new |= byte << (8 * b)
        self.mem[word_index(addr)] = new


class Stats:
    def __init__(self):
        self.reads = self.writes = self.hits = 0
        self.total_wait = 0

    def report(self, dut, name):
        ops = self.reads + self.writes
        avg = self.total_wait / ops if ops else 0
        dut._log.info(
            f"[{name}] ops={ops} (r={self.reads} w={self.writes}) "
            f"fast-accepts={self.hits} avg-wait={avg:.1f} cycles")


async def reset(dut):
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




async def _handshake(dut, stats):
    waited = 0
    while True:
        await ReadOnly()
        if dut.cpu_req_ready.value:
            break
        waited += 1
        assert waited < 500, (
            f"cache never accepted (hang): addr={int(dut.cpu_req_addr.value):08x} "
            f"we={dut.cpu_req_we.value} ready={dut.cpu_req_ready.value!r} "
            f"state={dut.u_cache.state.value!r} hit={dut.u_cache.hit.value!r}")
        await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)            # consume the handshake edge
    stats.total_wait += waited
    if waited < HIT_THRESHOLD:
        stats.hits += 1
    return waited


async def cpu_read(dut, ref: RefMem, addr: int, stats: Stats) -> int:
    dut.cpu_req_valid.value = 1
    dut.cpu_req_we.value = 0
    dut.cpu_req_addr.value = addr
    await _handshake(dut, stats)
    dut.cpu_req_valid.value = 0

    await ReadOnly()
    assert dut.cpu_resp_valid.value, \
        f"read @{addr:08x}: no resp_valid one cycle after accept"
    got = int(dut.cpu_resp_rdata.value)
    await RisingEdge(dut.clk)

    expect = ref.read(addr)
    assert got == expect, \
        f"READ @{addr:08x}: dut={got:08x} expected={expect:08x}"
    stats.reads += 1
    return got


async def cpu_write(dut, ref: RefMem, addr: int, data: int, strb: int,
                    stats: Stats):
    dut.cpu_req_valid.value = 1
    dut.cpu_req_we.value = 1
    dut.cpu_req_addr.value = addr
    dut.cpu_req_wdata.value = data
    dut.cpu_req_wstrb.value = strb
    await _handshake(dut, stats)
    dut.cpu_req_valid.value = 0
    dut.cpu_req_we.value = 0

    await ReadOnly()
    assert not dut.cpu_resp_valid.value, \
        f"write @{addr:08x}: unexpected resp_valid after a write"
    await RisingEdge(dut.clk)

    ref.write(addr, data, strb)
    stats.writes += 1


@cocotb.test()
async def test_smoke_read_write(dut):
    ref, st = RefMem(), Stats()
    await reset(dut)
    for i in range(8):
        a = CACHEABLE_BASE + R_SMOKE + 4 * i
        await cpu_write(dut, ref, a, 0xA0A0_0000 + i, 0xF, st)
    for i in range(8):
        await cpu_read(dut, ref, CACHEABLE_BASE + R_SMOKE + 4 * i, st)
    st.report(dut, "smoke")


@cocotb.test()
async def test_byte_strobes(dut):
    ref, st = RefMem(), Stats()
    await reset(dut)
    rnd = random.Random(int(os.environ.get("RANDOM_SEED", 1)))
    for i in range(64):                       # self-initialize the region
        await cpu_write(dut, ref, CACHEABLE_BASE + R_BYTES + 4 * i, 0, 0xF, st)
    for _ in range(60):
        a = CACHEABLE_BASE + R_BYTES + 4 * rnd.randrange(64)
        strb = rnd.choice([0x1, 0x2, 0x4, 0x8, 0x3, 0xC, 0xF])
        await cpu_write(dut, ref, a, rnd.getrandbits(32), strb, st)
        if rnd.random() < 0.5:
            await cpu_read(dut, ref, a, st)
    for i in range(64):
        await cpu_read(dut, ref, CACHEABLE_BASE + R_BYTES + 4 * i, st)
    st.report(dut, "byte_strobes")


@cocotb.test()
async def test_same_set_conflict(dut):
    ref, st = RefMem(), Stats()
    await reset(dut)
    stride = SETS * LINE_BYTES                  # same index, different tag
    a, b = CACHEABLE_BASE + R_CONF + 0x40, CACHEABLE_BASE + R_CONF + 0x40 + stride
    await cpu_write(dut, ref, a, 0x1111_1111, 0xF, st)
    await cpu_write(dut, ref, b, 0x2222_2222, 0xF, st)
    for _ in range(10):
        await cpu_read(dut, ref, a, st)
        await cpu_read(dut, ref, b, st)
    st.report(dut, "conflict")


@cocotb.test()
async def test_random_with_locality(dut):
    ref, st = RefMem(), Stats()
    await reset(dut)
    rnd = random.Random(int(os.environ.get("RANDOM_SEED", 42)))
    hot = [CACHEABLE_BASE + R_RAND + 4 * rnd.randrange(256) for _ in range(32)]
    for _ in range(300):
        a = (rnd.choice(hot) if rnd.random() < 0.7
             else CACHEABLE_BASE + R_RAND + 4 * rnd.randrange(2048))
        if rnd.random() < 0.35:
            await cpu_write(dut, ref, a, rnd.getrandbits(32), 0xF, st)
        else:
            await cpu_read(dut, ref, a, st)
    st.report(dut, "random_locality")


@cocotb.test()
async def test_invalidate(dut):
    import os
    if int(os.environ.get("WB", "0")) == 1:
        dut._log.info("[invalidate] skipped: invalidate is ILLEGAL on a WB cache (asserted in RTL)")
        return
    ref, st = RefMem(), Stats()
    await reset(dut)
    for i in range(16):
        a = CACHEABLE_BASE + R_INVAL + 4 * i
        await cpu_write(dut, ref, a, 0xFEED_0000 + i, 0xF, st)
        await cpu_read(dut, ref, a, st)

    dut.invalidate.value = 1
    await ClockCycles(dut.clk, 1)
    dut.invalidate.value = 0
    await ClockCycles(dut.clk, 1)

    for i in range(16):
        await cpu_read(dut, ref, CACHEABLE_BASE + R_INVAL + 4 * i, st)
    st.report(dut, "invalidate")


@cocotb.test()
async def test_uncached_region(dut):
    ref, st = RefMem(), Stats()
    await reset(dut)
    for i in range(6):
        a = 0x1000_0100 + 4 * i                 # not cacheable
        await cpu_write(dut, ref, a, 0x0DD0_0000 + i, 0xF, st)
        await cpu_read(dut, ref, a, st)
    st.report(dut, "uncached")


@cocotb.test()
async def test_dirty_eviction(dut):
    import os
    if int(os.environ.get("WB", "0")) == 0:
        dut._log.info("[evict] skipped: WT config (run with WB=1)")
        return
    ref, st = RefMem(), Stats()
    await reset(dut)
    stride = 4096  # same set index for SETS in {64,128}, LINE_BYTES=32
    a = CACHEABLE_BASE + R_EVICT + 0x40
    for off, val in ((0, 0xDEADBEEF), (4, 0x0BADF00D), (12, 0xCAFE1234)):
        await cpu_write(dut, ref, a + off, val, 0xF, st)
    for k in range(1, 3):          # touch WAYS other lines in the set
        await cpu_read(dut, ref, a + k * stride, st)
    for off in (0, 4, 12):         # must round-trip via writeback + refill
        await cpu_read(dut, ref, a + off, st)
    st.report(dut, "evict")
