"""
Run (from tb/cocotb/):
  make -f Makefile.policy POLICY_MOD=policy_random TEST=test_policy_random WAYS=4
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


async def victim_stream(dut, n):
    seq = []
    for _ in range(n):
        await Timer(1, unit="ns")
        seq.append(int(dut.victim_way.value))
        await RisingEdge(dut.clk)
    return seq


@cocotb.test()
async def test_victim_in_range(dut):
    await setup(dut)
    seq = await victim_stream(dut, 200)
    for v in seq:
        assert 0 <= v < WAYS, f"victim {v} out of range [0,{WAYS})"


@cocotb.test()
async def test_coverage_all_ways(dut):
    await setup(dut)
    seq = await victim_stream(dut, 500)
    seen = set(seq)
    expected = set(range(WAYS))
    assert seen == expected, \
        f"victim did not cover all ways: saw {sorted(seen)}, expected {sorted(expected)}"


@cocotb.test()
async def test_determinism(dut):
    await setup(dut)
    s1 = await victim_stream(dut, 100)
    # reset again and re-collect
    dut.rst_n.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    s2 = await victim_stream(dut, 100)
    assert s1 == s2, "LFSR not deterministic across resets (seed/reset bug)"


@cocotb.test()
async def test_actually_varies(dut):
    await setup(dut)
    seq = await victim_stream(dut, 50)
    assert len(set(seq)) > 1, "victim never changed - LFSR frozen?"
    # at least one consecutive change
    assert any(seq[i] != seq[i+1] for i in range(len(seq)-1)), \
        "victim never changed between consecutive cycles"
