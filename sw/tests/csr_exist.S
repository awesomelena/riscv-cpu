#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0
  li   s2, 0

  li   TESTNUM, 2
  csrr t1, 0x310;  bnez t1, fail
  csrr t1, 0x320;  bnez t1, fail
  csrr t1, 0xF15;  bnez t1, fail
  csrr t1, 0xB03;  bnez t1, fail
  csrr t1, 0xB1F;  bnez t1, fail
  csrr t1, 0xB83;  bnez t1, fail
  csrr t1, 0xB9F;  bnez t1, fail
  csrr t1, 0x323;  bnez t1, fail
  csrr t1, 0x33F;  bnez t1, fail
  csrr t1, 0x343
  bnez s3, fail

  li   TESTNUM, 3
  li   t0, -1
  csrw 0xB03, t0;  csrr t1, 0xB03;  bnez t1, fail
  csrw 0x323, t0;  csrr t1, 0x323;  bnez t1, fail
  bnez s3, fail

  li   TESTNUM, 4
  li   t0, 0x12345678
  csrw 0x343, t0
  csrr t1, 0x343
  bne  t0, t1, fail

  li   TESTNUM, 5
  .word 0x047304B3
  li   t0, 1;    bne s3, t0, fail
  li   t0, 2;    bne s2, t0, fail
  csrr t1, 0x343
  li   t0, 0x047304B3
  bne  t0, t1, fail

  li   TESTNUM, 6
  li   t0, 0x5A5A5A5A
  csrw 0x343, t0
  ecall
  li   t0, 2;    bne s3, t0, fail
  li   t0, 11;   bne s2, t0, fail
  csrr t1, 0x343
  bnez t1, fail

  li   TESTNUM, 7
  csrw 0xF15, zero
  li   t0, 3;    bne s3, t0, fail
  li   t0, 2;    bne s2, t0, fail

  li   TESTNUM, 8
  csrr t1, 0x321
  csrr t1, 0x322
  csrr t1, 0xB01
  csrr t1, 0x3A0
  csrr t1, 0x3B0
  li   t0, 8;    bne s3, t0, fail

  TEST_PASSFAIL

  .align 2
handler:
  addi s3, s3, 1
  csrr s2, mcause
  csrr t4, mepc
  addi t4, t4, 4
  csrw mepc, t4
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
