"""
Run (from tb/cocotb/):
  make -f Makefile.nru WAYS=4
  make -f Makefile.nru WAYS=2
  make -f Makefile.nru WAYS=8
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


@cocotb.test()
async def test_cold_victim_is_way0(dut):
    await setup(dut)
    v = await victim(dut)
    assert v == 0, f"cold NRU victim should be way 0, got {v}"


@cocotb.test()
async def test_touch_removes_from_candidacy(dut):
    await setup(dut)
    for w in range(WAYS - 1):
        await touch(dut, w)
        v = await victim(dut)
        assert v == w + 1, f"after touching ways 0..{w}, victim should be {w+1}, got {v}"


@cocotb.test()
async def test_all_set_clears_and_keeps_last(dut):
    await setup(dut)
    for w in range(WAYS):
        await touch(dut, w)
    
    v = await victim(dut)
    assert v == 0, f"after touching all ways, NRU should clear-others and victim=0, got {v}"
    
    await touch(dut, 0)
    v = await victim(dut)
    assert v == 1, f"after clear+touch(0), victim should be 1, got {v}"


@cocotb.test()
async def test_aging_never_stalls(dut):
    await setup(dut)
    seq = [0, 1, 2, 3, 0, 2, 1, 3, 3, 3, 0, 0] * 3
    for w in seq:
        await touch(dut, w % WAYS)
        v = await victim(dut)
        assert 0 <= v < WAYS, f"victim {v} out of range after touch {w%WAYS}"
