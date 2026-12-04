#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0
  csrw mscratch, zero
  la   a0, tdat
  la   a2, flag
  lw   t3, 0(a0)
  li   t6, 0xBAD

  li   TESTNUM, 2
  li   t1, 0
  lw   t0, 0(a0)
  bne  t0, x0, 2f
  sw   t6, 0(a2)
  addi t1, t1, 1
  j    fail
2:
  lw   t2, 0(a2)
  bnez t2, fail
  bnez t1, fail

  li   TESTNUM, 3
  li   t1, 0
  li   t4, 3
  lw   t0, 0(a0)
  addi t5, t4, 1
  blt  x0, t0, 3f
  mul  t1, t4, t4
  lw   t1, 8(a0)
  j    fail
3:
  bnez t1, fail
  li   t2, 4
  bne  t5, t2, fail

  li   TESTNUM, 4
  lw   t0, 12(a0)
  jalr ra, 0(t0)
  csrw mscratch, t6
  j    fail
tgt4:
  csrr t2, mscratch
  bnez t2, fail

  li   TESTNUM, 5
  li   t4, 100
  li   t1, 7
  lw   t0, 0(a0)
  bnez t0, 5f
  ecall
  div  t4, t4, t1
  j    fail
5:
  bnez s3, fail
  li   t2, 100
  bne  t4, t2, fail

  li   TESTNUM, 6
  li   t1, 0
  lw   t0, 4(a0)
  lw   t2, 0(a0)
  bnez t0, fail
  bnez t2, 6f
  sw   t6, 0(a2)
  addi t1, t1, 1
  j    fail
6:
  lw   t2, 0(a2)
  bnez t2, fail
  bnez t1, fail

  li   TESTNUM, 7
  lw   t0, 4(a0)
  bnez t0, fail
  csrw mscratch, t6
  csrr t2, mscratch
  bne  t2, t6, fail
  csrw mscratch, zero

  li   TESTNUM, 8
  la   a1, tdat_cold
  li   t1, 0
  lw   t0, 0(a1)
  bne  t0, x0, 8f
  sw   t6, 0(a2)
  addi t1, t1, 1
  j    fail
8:
  lw   t2, 0(a2)
  bnez t2, fail
  bnez t1, fail

  li   TESTNUM, 9
  li   t4, 2
  lw   t0, 0(a0)
  addi t5, t4, 3
  beq  t0, t5, 9f
  j    fail
9:
  lw   t0, 0(a0)
  addi t5, t4, 4
  beq  t0, t5, fail

  li   TESTNUM, 10
  addi a3, a0, 16
  li   t1, 0
10:
  lw   t0, 0(a3)
  addi a3, a3, 4
  addi t1, t1, 1
  bnez t0, 10b
  li   t2, 7
  bne  t1, t2, fail
  addi a3, a0, 16
  li   t1, 0
11:
  addi t1, t1, 1
  lw   t0, 0(a3)
  addi a3, a3, 4
  bnez t0, 11b
  li   t2, 7
  bne  t1, t2, fail

  li   TESTNUM, 12
  lw   t0, 0(a0)
  beq  t0, t0, 12f
  j    fail
12:
  lw   t0, 0(a0)
  bltu t0, t0, fail
  lw   t0, 0(a0)
  bgeu t0, t0, 13f
  j    fail
13:

  li   TESTNUM, 14
  li   t4, 3
  lw   t0, 0(a0)
  bltu t4, t0, 14f
  j    fail
14:
  lw   t0, 0(a0)
  blt  t0, t4, fail

  li   TESTNUM, 15
  lw   t0, 4(a0)
  addi t0, x0, 9
  bnez t0, 15f
  j    fail
15:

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
tdat:      .word 5, 0, 7, tgt4, 1, 1, 1, 1, 1, 1, 0
flag:      .word 0
  .align 6
tdat_cold: .word 7
RVTEST_DATA_END
