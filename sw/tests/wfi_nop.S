#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0

  li   TESTNUM, 2
  wfi
  bnez s3, fail

  li   TESTNUM, 3
  li   t1, 5
1:
  wfi
  addi t1, t1, -1
  bnez t1, 1b
  bnez s3, fail

  TEST_PASSFAIL

  .align 2
handler:
  addi s3, s3, 1
  csrr t0, mepc
  addi t0, t0, 4
  csrw mepc, t0
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
