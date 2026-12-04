#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  li   TESTNUM, 2
  li   t0, 1000
  li   t1, 7
  div  t2, t0, t1
  li   t3, 142
  bne  t2, t3, fail

  li   TESTNUM, 3
  li   s0, 5
  li   t0, -2000
  li   t1, 9
  div  t2, t0, t1
  add  s1, s0, s0
  li   t3, 10
  bne  s1, t3, fail
  li   t3, -222
  bne  t2, t3, fail

  li   TESTNUM, 4
  li   t0, 91
  li   t1, 13
  divu t2, t0, t1
  addi t3, t2, 1
  addi t4, t2, 2
  li   t5, 8
  bne  t3, t5, fail
  li   t5, 9
  bne  t4, t5, fail

  li   TESTNUM, 5
  li   t0, 1000000
  li   t1, 10
  divu t2, t0, t1
  divu t3, t2, t1
  remu t4, t3, t1
  li   t5, 10000
  bne  t3, t5, fail
  bnez t4, fail

  li   TESTNUM, 6
  la   a0, data
  lw   a1, 0(a0)
  addi a2, a1, 1
  addi a3, a1, 2
  addi a4, a1, 3
  li   t5, 0x12345679
  bne  a2, t5, fail
  li   t5, 0x1234567A
  bne  a3, t5, fail
  li   t5, 0x1234567B
  bne  a4, t5, fail
  lw   a5, 64(a0)
  nop
  addi a6, a5, -1
  li   t5, 0x0000FFFF
  bne  a6, t5, fail

  li   TESTNUM, 7
  li   t0, 3
  mul  t1, t0, t0
  mul  t2, t1, t0
  mul  t3, t1, t2
  li   t5, 243
  bne  t3, t5, fail

  li   TESTNUM, 8
  la   a0, data
  lw   t0, 0(a0)
  lw   s2, 0(a0)
  li   s2, 77
  add  s3, s2, zero
  li   t5, 77
  bne  s3, t5, fail
  lw   s2, 0(a0)
  li   s2, 88
  add  s4, zero, s2
  li   t5, 88
  bne  s4, t5, fail

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 6
data:
  .word 0x12345678
  .skip 60
  .word 0x00010000
  TEST_DATA
RVTEST_DATA_END
