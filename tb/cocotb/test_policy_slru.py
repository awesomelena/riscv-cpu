"""
Run (from tb/cocotb/):
  make -f Makefile.slru WAYS=4
"""

import os
import cocotb
from cocotb.triggers import RisingEdge, Timer
from cocotb.clock import Clock

WAYS = int(os.environ.get("WAYS", "4"))
PROT_CAP = max(1, WAYS // 2)
SET = 0


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.touch_valid.value = 0
    dut.alloc_valid.value = 0
    dut.touch_set.value = 0
    dut.touch_way.value = 0
    dut.alloc_set.value = 0
    dut.alloc_way.value = 0
    dut.query_set.value = SET
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def victim(dut):
    dut.query_set.value = SET
    await Timer(1, unit="ns")
    return int(dut.victim_way.value)


async def touch(dut, way):
    dut.touch_valid.value = 1
    dut.touch_way.value = way
    dut.touch_set.value = SET
    await RisingEdge(dut.clk)
    dut.touch_valid.value = 0
    await Timer(1, unit="ns")


async def alloc(dut, way):
    dut.alloc_valid.value = 1
    dut.alloc_way.value = way
    dut.alloc_set.value = SET
    await RisingEdge(dut.clk)
    dut.alloc_valid.value = 0
    await Timer(1, unit="ns")


class ModelSLRU:
    def __init__(self, ways):
        self.ways = ways
        self.cap = max(1, ways // 2)
        self.prob = list(range(ways))    # front=MRU ... back=LRU
        self.prot = []

    def touch(self, w):
        if w in self.prot:
            self.prot.remove(w)
        else:
            self.prob.remove(w)
            if len(self.prot) >= self.cap:
                self.prob.insert(0, self.prot.pop())
        self.prot.insert(0, w)

    def alloc(self, w):
        if w in self.prot:
            self.prot.remove(w)
        else:
            self.prob.remove(w)
        self.prob.insert(0, w)

    def victim(self):
        return self.prob[-1] if self.prob else self.prot[-1]


@cocotb.test()
async def test_cold_victim_is_highest_index(dut):
    await setup(dut)
    v = await victim(dut)
    assert v == WAYS - 1, f"cold victim should be {WAYS-1}, got {v}"


@cocotb.test()
async def test_allocs_stay_probationary(dut):
    await setup(dut)
    first = await victim(dut)
    for _ in range(WAYS):
        v = await victim(dut)
        await alloc(dut, v)
    # after a full round the oldest install is the victim again
    v = await victim(dut)
    assert v == first, f"pure-alloc rotation broken: expected {first}, got {v}"


@cocotb.test()
async def test_scan_resistance(dut):
    await setup(dut)
    for _ in range(WAYS):                      # fill
        await alloc(dut, await victim(dut))
    protected = list(range(PROT_CAP))          # promote ways 0..cap-1
    for w in protected:
        await touch(dut, w)
    for i in range(8 * WAYS):                  # the scan
        v = await victim(dut)
        assert v not in protected, \
            f"scan step {i}: victim {v} is a PROTECTED way - scan resistance broken"
        await alloc(dut, v)


@cocotb.test()
async def test_capacity_demotion(dut):
    await setup(dut)
    for _ in range(WAYS):
        await alloc(dut, await victim(dut))
    for w in range(PROT_CAP + 1):
        await touch(dut, w)
    seen = set()
    for _ in range(WAYS):
        v = await victim(dut)
        seen.add(v)
        await alloc(dut, v)
    assert 0 in seen, "demoted way 0 never became evictable (demotion broken)"
    for w in range(1, PROT_CAP + 1):
        assert w not in seen, f"way {w} should still be protected, was evicted"


@cocotb.test()
async def test_demotion_to_probation_mru(dut):
    if WAYS < 4:
        return
    await setup(dut)
    for _ in range(WAYS):                      # fill
        await alloc(dut, await victim(dut))
    for w in range(PROT_CAP):                  # protect 0..cap-1
        await touch(dut, w)
    for _ in range(WAYS - PROT_CAP):           # fresh probationary lines
        await alloc(dut, await victim(dut))
    b = await victim(dut)                      # promote the probationary LRU
    await touch(dut, b)
    v = await victim(dut)
    assert v != 0, "the demoted way 0 is the next victim - it was not moved to the probationary MRU"
    assert v != b and v >= PROT_CAP, f"victim {v} is not a probationary line"


@cocotb.test()
async def test_random_soak_against_model(dut):
    import random
    rnd = random.Random(60)
    await setup(dut)
    model = ModelSLRU(WAYS)
    for i in range(800):
        w = rnd.randrange(WAYS)
        if rnd.random() < 0.5:
            await touch(dut, w)
            model.touch(w)
        else:
            await alloc(dut, w)
            model.alloc(w)
        v = await victim(dut)
        mv = model.victim()
        assert v == mv, f"event {i}: dut victim {v} != model {mv} " \
                        f"(prob={model.prob} prot={model.prot})"
