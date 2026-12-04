"""
Run (from tb/cocotb/):
  make -f Makefile.plru WAYS=4
  make -f Makefile.plru WAYS=2
  make -f Makefile.plru WAYS=8
"""

import os
import cocotb
from cocotb.triggers import RisingEdge, Timer
from cocotb.clock import Clock

WAYS = int(os.environ.get("WAYS", "4"))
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


def model_victim(tree, levels):
    n, v = 0, 0
    for d in range(levels - 1, -1, -1):
        direction = tree[n]
        v |= direction << d
        n = 2 * n + 1 + direction
    return v


@cocotb.test()
async def test_cold_victim_is_way0(dut):
    await setup(dut)
    v = await victim(dut)
    assert v == 0, f"cold victim should be way 0, got {v}"


@cocotb.test()
async def test_touched_way_is_never_the_victim(dut):
    await setup(dut)
    for w in range(WAYS):
        await touch(dut, w)
        v = await victim(dut)
        assert v != w, f"victim {v} == just-touched way {w}"


@cocotb.test()
async def test_fill_order_from_cold(dut):
    await setup(dut)
    seen = set()
    for _ in range(WAYS):
        v = await victim(dut)
        assert v not in seen, f"cold fill revisited way {v} before filling"
        seen.add(v)
        await alloc(dut, v)
    assert seen == set(range(WAYS))


@cocotb.test()
async def test_pseudo_divergence_from_true_lru(dut):
    if WAYS != 4:
        return  # the pinned sequence is 4-way-specific
    await setup(dut)
    for w in [0, 1, 2, 3, 0]:
        await touch(dut, w)
    v = await victim(dut)
    assert v == 2, f"expected the pseudo-LRU victim 2 (not true-LRU's 1), got {v}"


@cocotb.test()
async def test_random_soak_against_model(dut):
    import random
    rnd = random.Random(50)
    await setup(dut)
    levels = WAYS.bit_length() - 1
    tree = [0] * (WAYS - 1)
    for i in range(500):
        w = rnd.randrange(WAYS)
        # model update (same for touch and alloc)
        n = 0
        for d in range(levels - 1, -1, -1):
            direction = (w >> d) & 1
            tree[n] = 1 - direction
            n = 2 * n + 1 + direction
        if rnd.random() < 0.5:
            await touch(dut, w)
        else:
            await alloc(dut, w)
        v = await victim(dut)
        mv = model_victim(tree, levels)
        assert v == mv, f"event {i}: dut victim {v} != model {mv}"
