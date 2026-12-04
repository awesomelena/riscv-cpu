"""
Run (from tb/cocotb/):
  make -f Makefile.1b WAYS=4
  make -f Makefile.1b WAYS=2
  make -f Makefile.1b WAYS=8
"""

import os
import random
import cocotb
from cocotb.triggers import RisingEdge, Timer
from cocotb.clock import Clock

WAYS = int(os.environ.get("WAYS", "4"))
HALF = max(1, WAYS // 2)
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


async def victim(dut, s=SET):
    dut.query_set.value = s
    await Timer(1, unit="ns")
    return int(dut.victim_way.value)


async def touch(dut, way, s=SET):
    dut.touch_valid.value = 1
    dut.touch_way.value = way
    dut.touch_set.value = s
    await RisingEdge(dut.clk)
    dut.touch_valid.value = 0
    await Timer(1, unit="ns")


async def alloc(dut, way, s=SET):
    dut.alloc_valid.value = 1
    dut.alloc_way.value = way
    dut.alloc_set.value = s
    await RisingEdge(dut.clk)
    dut.alloc_valid.value = 0
    await Timer(1, unit="ns")


class Model1b:
    def __init__(self, ways, sets):
        self.ways, self.half_n = ways, max(1, ways // 2)
        self.half = [0] * sets       # which half was used last, per set
        self.cnt = 0                 # the global FIFO counter

    def use(self, s, way):
        self.half[s] = way // self.half_n

    def alloc(self, s, way):
        self.use(s, way)
        self.cnt = (self.cnt + 1) % self.half_n

    def victim(self, s):
        return (1 - self.half[s]) * self.half_n + (self.cnt if self.ways > 2 else 0)


@cocotb.test()
async def test_victim_avoids_last_used_half(dut):
    await setup(dut)
    for w in range(WAYS):
        await touch(dut, w)
        v = await victim(dut)
        assert v // HALF != w // HALF, \
            f"after touching way {w} the victim {v} is in the same half"


@cocotb.test()
async def test_hits_do_not_advance_the_counter(dut):
    await setup(dut)
    await touch(dut, 0)
    first = await victim(dut)
    for _ in range(5):
        await touch(dut, 0)
        assert await victim(dut) == first, "a hit moved the victim"


@cocotb.test()
async def test_counter_is_global(dut):
    if WAYS <= 2:
        return
    await setup(dut)
    await touch(dut, 0)                        # set 0: upper half is the candidate
    before = await victim(dut)
    await alloc(dut, 0, s=1)                   # an allocation in set 1
    after = await victim(dut)
    assert after != before and after // HALF == before // HALF, \
        f"set-1 allocation did not advance the global counter ({before} -> {after})"


@cocotb.test()
async def test_random_soak_against_model(dut):
    rnd = random.Random(11)
    await setup(dut)
    m = Model1b(WAYS, 32)
    for i in range(1500):
        s, w = rnd.randrange(4), rnd.randrange(WAYS)
        if rnd.random() < 0.5:
            await touch(dut, w, s)
            m.use(s, w)
        else:
            await alloc(dut, w, s)
            m.alloc(s, w)
        for q in range(4):
            v = await victim(dut, q)
            assert v == m.victim(q), f"event {i} set {q}: dut {v} != model {m.victim(q)}"
