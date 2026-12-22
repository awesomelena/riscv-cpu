"""
Run (from tb/cocotb/):
  make -f Makefile.fifo WAYS=4
  make -f Makefile.fifo WAYS=2
  make -f Makefile.fifo WAYS=8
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


async def alloc(dut, way):
    dut.alloc_valid.value = 1
    dut.alloc_way.value = way
    dut.alloc_set.value = SET
    await RisingEdge(dut.clk)
    dut.alloc_valid.value = 0
    await Timer(1, unit="ns")


async def touch(dut, way):
    dut.touch_valid.value = 1
    dut.touch_way.value = way
    dut.touch_set.value = SET
    await RisingEdge(dut.clk)
    dut.touch_valid.value = 0
    await Timer(1, unit="ns")


@cocotb.test()
async def test_counter_starts_at_way_0(dut):
    await setup(dut)
    v = await victim(dut)
    assert v == 0, f"after reset the counter should point to way 0, got {v}"


@cocotb.test()
async def test_insertion_order_victim(dut):
    await setup(dut)
    for w in range(WAYS):
        await alloc(dut, w)
    v = await victim(dut)
    assert v == 0, f"after alloc 0..{WAYS-1}, FIFO victim should be 0, got {v}"
    await alloc(dut, 0)          # 0 reinserted -> newest; 1 now oldest
    v = await victim(dut)
    assert v == 1, f"after re-alloc 0, FIFO victim should be 1, got {v}"


@cocotb.test()
async def test_touch_does_not_reorder(dut):
    await setup(dut)
    for w in range(WAYS):
        await alloc(dut, w)
    assert await victim(dut) == 0, "setup: victim should be 0"

    await touch(dut, 0)          # LRU would save way 0; FIFO ignores this
    v = await victim(dut)
    assert v == 0, f"FIFO victim must stay 0 after touching it, got {v} (promoted on touch -> it's acting like LRU!)"

    for w in range(WAYS):
        await touch(dut, w)
    v = await victim(dut)
    assert v == 0, f"FIFO victim must stay 0 after touching all ways, got {v}"


@cocotb.test()
async def test_full_fifo_walk(dut):
    await setup(dut)
    for w in range(WAYS):
        await alloc(dut, w)
    seen = []
    for _ in range(WAYS):
        cur = await victim(dut)
        seen.append(cur)
        
        await touch(dut, (cur + 1) % WAYS)
        await alloc(dut, cur) 
    assert seen == list(range(WAYS)), \
        f"FIFO walk should be {list(range(WAYS))}, got {seen}"
