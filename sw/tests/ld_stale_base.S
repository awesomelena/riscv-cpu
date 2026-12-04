#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   s0, ptrs
  la   s1, cold
  lw   t0, 0(s0)
  li   s4, 0x5A5AA5A5

  li   s2, 2
  li   s3, 6
1:
  mv   TESTNUM, s2
  lw   a0, 0(s0)
  lw   t1, 0(s1)
  lw   t2, 0(a0)
  bne  t2, s4, fail
  addi s1, s1, 256
  addi s2, s2, 1
  bne  s2, s3, 1b

  li   s3, 10
1:
  mv   TESTNUM, s2
  lw   a0, 0(s0)
  lw   t1, 0(s1)
  sw   s2, 4(a0)
  lw   t2, 4(a0)
  bne  t2, s2, fail
  addi s1, s1, 256
  addi s2, s2, 1
  bne  s2, s3, 1b

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 5
ptrs:
  .word target
  .align 5
target:
  .word 0x5A5AA5A5
  .word 0
  .align 8
cold:
  .space 2560
  TEST_DATA
RVTEST_DATA_END
