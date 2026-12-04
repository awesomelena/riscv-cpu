#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  li   TESTNUM, 2
  la   a0, tdat
  lw   t3, 0(a0)
  li   t4, 1
  li   t5, 2
  li   t1, 0
  lw   t0, 0(a0)
  beq  t4, t5, fail
  beq  t0, x0, fail
  addi t1, t1, 1
  addi t1, t1, 2
  li   t2, 3
  bne  t1, t2, fail

  li   TESTNUM, 3
  li   t1, 0
  li   t6, 8
3:
  lw   t0, 0(a0)
  bne  t4, t4, fail
  beq  t0, x0, fail
  addi t1, t1, 1
  addi t6, t6, -1
  bnez t6, 3b
  li   t2, 8
  bne  t1, t2, fail

  li   TESTNUM, 4
  la   a1, tptr
  lw   t3, 0(a1)
  li   t1, 0
  lw   t0, 0(a1)
  blt  t5, t4, fail
  jalr x0, 0(t0)
  j    fail
4:
  addi t1, t1, 7
  li   t2, 7
  bne  t1, t2, fail

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
tdat: .word 5
tptr: .word 4b
RVTEST_DATA_END
