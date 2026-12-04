#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   a3, tdat
  li   a6, 0x00000123

  li   TESTNUM, 2
  lw   s0, 0(a3)
  sh1add s1, s0, a6
  lw   a4, 0(a3)
  slli a4, a4, 1
  add  a4, a4, a6
  bne  s1, a4, fail

  li   TESTNUM, 3
  lw   s0, 0(a3)
  sh2add s1, s0, a6
  lw   a4, 0(a3)
  slli a4, a4, 2
  add  a4, a4, a6
  bne  s1, a4, fail

  li   TESTNUM, 4
  lw   s0, 0(a3)
  sh3add s1, s0, a6
  lw   a4, 0(a3)
  slli a4, a4, 3
  add  a4, a4, a6
  bne  s1, a4, fail

  li   TESTNUM, 5
  lw   s0, 0(a3)
  addi a0, x0, 1
  sh2add s1, s0, a6
  lw   a4, 0(a3)
  slli a4, a4, 2
  add  a4, a4, a6
  bne  s1, a4, fail

  li   TESTNUM, 6
  lw   s0, 4(a3)
  sh3add s1, a6, s0
  slli a4, a6, 3
  addi a4, a4, 0x123
  bne  s1, a4, fail

  li   TESTNUM, 7
  lw   s0, 0(a3)
  sh1add s1, s0, s0
  lw   a4, 0(a3)
  slli a5, a4, 1
  add  a4, a5, a4
  bne  s1, a4, fail

  li   TESTNUM, 8
  lw   s0, 0(a3)
  sh2add s1, s0, a6
  addi a1, s1, 5
  sw   s1, 8(a3)
  lw   a4, 0(a3)
  slli a4, a4, 2
  add  a4, a4, a6
  addi a5, a4, 5
  bne  a1, a5, fail
  lw   a2, 8(a3)
  bne  a2, a4, fail

  li   TESTNUM, 9
  lw   s0, 0(a3)
  sext.b s1, s0
  li   a4, 0xFFFFFFC1
  bne  s1, a4, fail

  li   TESTNUM, 10
  lw   s0, 0(a3)
  sext.h s1, s0
  li   a4, 0xFFFFA3C1
  bne  s1, a4, fail

  li   TESTNUM, 11
  lbu  s0, 1(a3)
  addi a0, x0, 2
  sext.b s1, s0
  li   a4, 0xFFFFFFA3
  bne  s1, a4, fail

  li   TESTNUM, 12
  lhu  s0, 2(a3)
  sext.h s1, s0
  addi s1, s1, 1
  li   a4, 0xFFFF8766
  bne  s1, a4, fail

  li   TESTNUM, 13
  lw   s0, 4(a3)
  sext.b s1, s0
  li   a4, 0x23
  bne  s1, a4, fail

  li   TESTNUM, 14
  li   a6, 0x1FF
  lw   x5, 0(a3)
  addi a0, x0, 3
  sext.h s1, a6
  li   a4, 0x1FF
  bne  s1, a4, fail
  lw   a4, 0(a3)
  bne  x5, a4, fail

  li   TESTNUM, 15
  li   a6, 0x80
  mv   s5, tp
  lw   x4, 4(a3)
  addi a0, x0, 4
  sext.b s1, a6
  mv   tp, s5
  li   a4, 0xFFFFFF80
  bne  s1, a4, fail

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
tdat:
  .word 0x8765A3C1
  .word 0x00000123
  .word 0x00000000
RVTEST_DATA_END
