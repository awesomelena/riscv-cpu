#include "riscv_test.h"
#include "test_macros.h"

#define AT_LINE_END  .balign 32; .fill 7, 4, 0x00000013
#define AT_LINE_END2 .balign 32; .fill 6, 4, 0x00000013
#define AT_LINE_END3 .balign 32; .fill 5, 4, 0x00000013

RVTEST_RV32U
  .option norelax
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0
  la   a0, tdat
  lw   t3, 0(a0)

  li   TESTNUM, 2
  li   t1, 0
  li   t3, 2
  .balign 32
21:
  addi t1, t1, 1
  beq  t1, t3, 23f
  j    22f
  AT_LINE_END
22:
  bnez t1, 21b
  j    fail
  .balign 32
23:
  li   t2, 2
  bne  t1, t2, fail

  li   TESTNUM, 3
  li   t1, 1
  AT_LINE_END
  bnez t1, 31f
  j    fail
  .balign 32
  j    fail
  .balign 32
31:
  addi t1, t1, 1
  li   t2, 2
  bne  t1, t2, fail

  li   TESTNUM, 4
  li   t1, 1
  AT_LINE_END
  bnez t1, 41f
  j    fail
41:
  addi t1, t1, 1
  li   t2, 2
  bne  t1, t2, fail

  li   TESTNUM, 5
  li   t1, 0
  AT_LINE_END3
  lw   t0, 0(a0)
  bnez t0, 51f
  addi t1, t1, 1
  j    fail
51:
  bnez t1, fail

  li   TESTNUM, 6
  AT_LINE_END
  ecall
  li   t2, 1
  bne  s3, t2, fail

  li   TESTNUM, 7
  li   t1, 0
  AT_LINE_END
  fence.i
  addi t1, t1, 1
  li   t2, 1
  bne  t1, t2, fail

  li   TESTNUM, 8
  la   a1, tdat_cold
  AT_LINE_END2
  lw   t0, 0(a1)
  addi t4, x0, 3
  add  t5, t0, t4
  li   t2, 10
  bne  t5, t2, fail

  li   TESTNUM, 9
  lw   t1, 0(a0)
  lw   t2, 4(a0)
  lw   t4, 8(a0)
  AT_LINE_END2
  div  t5, t1, t2
  div  t6, t4, t2
  bnez t5, fail
  li   t3, 14
  bne  t6, t3, fail
  divu t6, t4, t2
  bne  t6, t3, fail

  li   TESTNUM, 10
  j    far10
back10:
  li   t2, 1
  bne  s3, t2, fail

  li   TESTNUM, 11
  j    far11
  .balign 32
  .fill 8, 4, 0x0000006f
back11:
  li   t2, 1
  bne  s3, t2, fail

  li   TESTNUM, 12
  la   a1, dset
  li   t4, 1024
  sw   t4, 0(a1)
  add  a2, a1, t4
  sw   t4, 0(a2)
  add  a2, a2, t4
  sw   t4, 0(a2)
  add  a2, a2, t4
  sw   t4, 0(a2)
  add  a2, a2, t4
  AT_LINE_END
  lw   t0, 0(a2)
  bnez t0, fail
  lw   t0, 0(a1)
  bne  t0, t4, fail

  TEST_PASSFAIL

  .balign 32
handler:
  addi s3, s3, 1
  csrr t2, mepc
  addi t2, t2, 4
  csrw mepc, t2
  nop
  nop
  nop
  mret
  j    fail

RVTEST_CODE_END

  .org 0x3FE0
  j    fail
t10:
  j    back10

  .org 0x7FD8
far10:
  nop
  jal  x0, t10
  .org 0x7FF8
far11:
  nop
  jal  x0, back11

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
tdat:      .word 5, 7, 100
  .align 6
tdat_cold: .word 7
  .align 6
dset:      .skip 4200
RVTEST_DATA_END
