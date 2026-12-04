#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  li   TESTNUM, 2
  la   a0, buf
  lw   t0, 0(a0)
  lw   t0, 32(a0)
  li   t1, 0x22222222
  sw   t1, 64(a0)
  lw   t2, 64(a0)
  bne  t2, t1, fail

  li   TESTNUM, 3
  la   a0, buf
  addi a1, a0, 320
  li   t1, 0x44444444
  sw   t1, 0(a1)
  lw   t0, -64(a1)
  lw   t0, -32(a1)
  li   t3, 1024
  add  a2, a1, t3
  lw   t0, 0(a2)
  add  a2, a2, t3
  lw   t0, 0(a2)
  add  a2, a2, t3
  lw   t0, 0(a2)
  add  a2, a2, t3
  lw   t0, 0(a2)
  add  a2, a2, t3
  lw   t0, 0(a2)
  lw   t2, 0(a1)
  bne  t2, t1, fail

  RVTEST_PASS

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

  .align 5
buf:
  .rept 16
  .word 0x33333333, 0x33333333, 0x33333333, 0x33333333
  .word 0x33333333, 0x33333333, 0x33333333, 0x33333333
  .endr
  .space 5632

RVTEST_DATA_END
