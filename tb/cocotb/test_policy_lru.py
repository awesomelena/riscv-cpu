"""
Run (from tb/cocotb/):
  make -f Makefile.policy WAYS=4
  make -f Makefile.policy WAYS=2
  make -f Makefile.policy WAYS=8
"""

import os
import cocotb
from cocotb.triggers import RisingEdge, Timer
from cocotb.clock import Clock

WAYS = int(os.environ.get("WAYS", "4"))
SET = 0  # all directed tests use set 0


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


@cocotb.test()
async def test_cold_victim_is_highest_index(dut):
    await setup(dut)
    v = await victim(dut)
    assert v == WAYS - 1, f"cold victim should be way {WAYS-1}, got {v}"


@cocotb.test()
async def test_touch_sequence_lru(dut):
    await setup(dut)
    for w in range(WAYS):
        await touch(dut, w)
    v = await victim(dut)
    assert v == 0, f"after touching 0..{WAYS-1}, LRU should be 0, got {v}"

    await touch(dut, 0)
    v = await victim(dut)
    assert v == 1, f"after re-touching 0, LRU should be 1, got {v}"


@cocotb.test()
async def test_alloc_promotes_like_touch(dut):
    await setup(dut)
    for w in range(WAYS):
        await alloc(dut, w)
    v = await victim(dut)
    assert v == 0, f"after alloc 0..{WAYS-1}, LRU should be 0, got {v}"


@cocotb.test()
async def test_full_lru_walk(dut):
    await setup(dut)
    for w in range(WAYS):
        await touch(dut, w)
 
    expected_after = [(i + 1) % WAYS for i in range(WAYS)]
    seen = []
    for step in range(WAYS):
        cur = await victim(dut)
        seen.append(cur)
        await touch(dut, cur)   # promote the current LRU
    
    assert seen == list(range(WAYS)), \
        f"LRU walk should be {list(range(WAYS))}, got {seen}"


@cocotb.test()
async def test_touch_middle_then_victim(dut):
  
    await setup(dut)
    if WAYS >= 3:
        await touch(dut, 1)          # promote way 1
        v = await victim(dut)
        assert v == WAYS - 1, f"victim should still be {WAYS-1}, got {v}"
        assert v != 1, "just-touched way 1 must not be the victim"
