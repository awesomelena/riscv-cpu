#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0
  la   a2, flag
  li   t6, 0xBAD
  li   a4, 6
  li   a5, 7

  li   TESTNUM, 2
  .balign 32
  li   t1, 0
  mul  t0, a4, a5
  addi t2, x0, 41
  bltu t2, t0, 2f
  sw   t6, 0(a2)
  addi t1, t1, 1
  j    fail
2:
  lw   t3, 0(a2)
  bnez t3, fail
  bnez t1, fail

  li   TESTNUM, 3
  .balign 32
  mul  t0, a4, a5
  mul  t1, a5, a4
  bne  t0, t1, fail

  li   TESTNUM, 4
  .balign 32
  mulhu t0, a4, a5
  bnez t0, fail
  mul  t0, a4, a4
  li   t2, 36
  bne  t0, t2, fail

  li   TESTNUM, 5
  .balign 32
  li   t1, 0
  max  t0, a4, a5
  nop
  beq  t0, a5, 5f
  addi t1, t1, 1
  j    fail
5:
  bnez t1, fail
  .balign 32
  li   t2, 0xF0F0
  cpop t0, t2
  addi t3, x0, 8
  bne  t0, t3, fail

  li   TESTNUM, 6
  .balign 32
  la   t2, 6f
  srli t2, t2, 1
  li   t3, 2
  mul  t0, t2, t3
  nop
  jalr x0, 0(t0)
  j    fail
6:

  li   TESTNUM, 7
  .balign 32
  li   t1, 0
  li   t4, 5
7:
  addi t1, t1, 1
  mul  t0, t1, t1
  nop
  blt  t0, t4, 7b
  li   t2, 3
  bne  t1, t2, fail

  bnez s3, fail
  TEST_PASSFAIL

  .align 2
handler:
  addi s3, s3, 1
  csrr t2, mepc
  addi t2, t2, 4
  csrw mepc, t2
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
flag:      .word 0
RVTEST_DATA_END
