#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   a0, data
  lw   t0, 0(a0)
  li   t3, 1000
  li   t4, 7

  li   TESTNUM, 2
  lw   t5, 4(a0)
  lbu  t1, 1(a0)
  divu t2, t3, t4
  li   t6, 0x22
  bne  t1, t6, fail

  li   TESTNUM, 3
  lw   t5, 4(a0)
  lw   t1, 8(a0)
  div  t2, t3, t4
  li   t6, 0x33445566
  bne  t1, t6, fail

  li   TESTNUM, 4
  lw   t5, 4(a0)
  lh   t1, 12(a0)
  rem  t2, t3, t4
  li   t6, 0xFFFF8877
  bne  t1, t6, fail

  li   TESTNUM, 5
  lw   t5, 4(a0)
  lw   t1, 16(a0)
  mul  t2, t3, t4
  li   t6, 0x0BADF00D
  bne  t1, t6, fail

  li   TESTNUM, 6
  lw   t5, 4(a0)
  lw   t1, 8(a0)
  divu t2, t3, t4
  addi t1, t1, 1
  li   t6, 0x33445567
  bne  t1, t6, fail

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 5
data:
  .word 0x00002200
  .word 0x11111111
  .word 0x33445566
  .word 0x00008877
  .word 0x0BADF00D
  TEST_DATA
RVTEST_DATA_END
