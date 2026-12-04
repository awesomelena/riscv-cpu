#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32UD
RVTEST_CODE_BEGIN

#if __riscv_flen == 64
  la   a0, ddat

  li   TESTNUM, 2
  fld  f1, 0(a0)
  fsd  f1, 64(a0)
  lw   t0, 64(a0)
  bnez t0, fail
  lw   t0, 68(a0)
  li   t1, 0x3FF80000
  bne  t0, t1, fail
  fld  f2, 64(a0)
  feq.d t0, f1, f2
  beqz t0, fail

  li   TESTNUM, 3
  addi a1, a0, 8
  fld  f3, 0(a1)
  fld  f4, 8(a0)
  feq.d t0, f3, f4
  beqz t0, fail
  fcvt.w.d t0, f3, rtz
  li   t1, 2
  bne  t0, t1, fail

  li   TESTNUM, 4
  fmul.d f5, f1, f3
  fsd  f5, 72(a0)
  lw   t0, 76(a0)
  li   t1, 0x400B0000
  bne  t0, t1, fail
  lw   t0, 72(a0)
  bnez t0, fail

  li   TESTNUM, 5
  fdiv.d f6, f1, f3
  fld  f6, 16(a0)
  fcvt.w.d t0, f6, rtz
  li   t1, -7
  bne  t0, t1, fail

  li   TESTNUM, 6
  fld  f7, 0(a0)
  fadd.d f8, f7, f7
  fcvt.w.d t0, f8, rtz
  li   t1, 3
  bne  t0, t1, fail

  li   TESTNUM, 7
  fld  f9, 24(a0)
  fcvt.w.d t0, f9, rtz
  li   t1, 10
  bne  t0, t1, fail
  fsd  f9, 88(a0)
  lw   t0, 92(a0)
  li   t1, 0x40240000
  bne  t0, t1, fail
  lw   t0, 88(a0)
  bnez t0, fail

  li   TESTNUM, 8
  fld  f10, 16(a0)
  fadd.d f10, f1, f3
  fsd  f10, 80(a0)
  lw   t0, 84(a0)
  li   t1, 0x400E0000
  bne  t0, t1, fail
  lw   t0, 80(a0)
  bnez t0, fail
  flw  f11, 0(a0)
  fadd.d f11, f1, f1
  fsd  f11, 80(a0)
  lw   t0, 84(a0)
  li   t1, 0x40080000
  bne  t0, t1, fail
  lw   t0, 80(a0)
  bnez t0, fail
#endif

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 5
ddat:
  .double 1.5
  .double 2.25
  .double -7.0
  .double 10.0
  .space  64
  TEST_DATA
RVTEST_DATA_END
