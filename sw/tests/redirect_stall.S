#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  li   TESTNUM, 2
  la   a0, tdat
  lw   t3, 0(a0)
  li   t1, 0
  lw   t0, 0(a0)
  beq  x0, x0, 2f
  beq  t0, x0, fail
  li   t1, 222
  j    fail
2:
  li   t1, 111
  li   t2, 111
  bne  t1, t2, fail

  li   TESTNUM, 3
  la   a0, tdat_cold
  li   t1, 0
  lw   t0, 0(a0)
  beq  x0, x0, 3f
  beq  t0, x0, fail
  li   t1, 222
  j    fail
3:
  li   t1, 111
  li   t2, 111
  bne  t1, t2, fail

  li   TESTNUM, 4
  la   a0, tdat
  lw   t3, 0(a0)
  la   a1, 4f
  li   t1, 0
  lw   t0, 0(a0)
  jalr x0, 0(a1)
  beq  t0, x0, fail
  li   t1, 222
  j    fail
4:
  li   t1, 111
  li   t2, 111
  bne  t1, t2, fail

  li   TESTNUM, 5
  la   t0, 5f
  csrw mtvec, t0
  la   a0, tdat
  lw   t3, 0(a0)
  li   t1, 0
  lw   t0, 0(a0)
  ecall
  beq  t0, x0, fail
  li   t1, 222
  j    6f
  .align 2
5:
  li   t1, 111
  li   t2, 111
  bne  t1, t2, fail
  csrr t2, mepc
  addi t2, t2, 4
  csrw mepc, t2
  mret
6:

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
tdat:      .word 5
  .align 6
tdat_cold: .word 7
RVTEST_DATA_END
