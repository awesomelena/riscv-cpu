#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32UF
RVTEST_CODE_BEGIN

  la   a0, fdat
  flw  f2, 0(a0)
  flw  f3, 4(a0)
  flw  f6, 8(a0)
  flw  f9, 12(a0)
  fmv.w.x f0, zero
  csrwi fflags, 0

  li   TESTNUM, 2
  fdiv.s f1, f2, f3
  fadd.s f4, f1, f1
  fmv.x.w t0, f4
  li   t1, 0x40800000
  bne  t0, t1, fail

  li   TESTNUM, 3
  fsqrt.s f5, f6
  fmul.s f7, f5, f5
  fmv.x.w t0, f7
  li   t1, 0x41800000
  bne  t0, t1, fail

  li   TESTNUM, 4
  fdiv.s f8, f2, f3
  fadd.s f8, f9, f9
  fmv.x.w t0, f8
  li   t1, 0x41200000
  bne  t0, t1, fail

  li   TESTNUM, 5
  fdiv.s f10, f2, f3
  flw  f10, 16(a0)
  fmv.x.w t0, f10
  li   t1, 0x40E00000
  bne  t0, t1, fail

  li   TESTNUM, 6
  fmul.s f11, f2, f3
  addi x0, x0, 0
  addi x0, x0, 0
  addi x0, x0, 0
  addi x0, x0, 0
  fsgnj.s f12, f2, f2
  fmv.x.w t0, f11
  li   t1, 0x41900000
  bne  t0, t1, fail
  fmv.x.w t0, f12
  li   t1, 0x40C00000
  bne  t0, t1, fail

  li   TESTNUM, 7
  csrwi fflags, 0
  fdiv.s f13, f2, f0
  csrr t0, fflags
  li   t1, 0x08
  bne  t0, t1, fail

  li   TESTNUM, 8
  fadd.s f14, f2, f3
  fsw  f14, 24(a0)
  lw   t0, 24(a0)
  li   t1, 0x41100000
  bne  t0, t1, fail

  li   TESTNUM, 9
  feq.s t2, f2, f2
  addi t3, t2, 1
  li   t1, 2
  bne  t3, t1, fail
  flt.s t2, f3, f2
  addi x0, x0, 0
  beqz t2, fail
  fle.s t2, f2, f3
  bnez t2, fail

  li   TESTNUM, 10
  li   t4, 0
  fdiv.s f16, f2, f3
  lw   t4, 20(a0)
  addi x0, x0, 0
  fmv.w.x f16, t4
  fmv.x.w t0, f16
  li   t1, 0x12345678
  bne  t0, t1, fail

  li   TESTNUM, 11
  fdiv.s f17, f2, f3
  lw   a1, 28(a0)
  addi x0, x0, 0
  flw  f17, 0(a1)
  fmv.x.w t0, f17
  li   t1, 0x40E00000
  bne  t0, t1, fail

  li   TESTNUM, 12
  csrwi fflags, 0
  fdiv.s f18, f9, f3
  lw   t5, 32(a0)
  addi x0, x0, 0
  csrw fflags, t5
  csrr t0, fflags
  li   t1, 0x04
  bne  t0, t1, fail

  li   TESTNUM, 13
  li   t0, 0x6000
  csrc mstatus, t0
  li   t0, 0x4000
  csrs mstatus, t0
  fadd.s f19, f2, f3
  csrr t0, mstatus
  li   t1, 0x80006000
  and  t0, t0, t1
  bne  t0, t1, fail

  li   TESTNUM, 14
  fdiv.s f20, f2, f3
  fdiv.s f21, f9, f9
  fmv.x.w t0, f20
  li   t1, 0x40000000
  bne  t0, t1, fail
  fmv.x.w t0, f21
  li   t1, 0x3F800000
  bne  t0, t1, fail

  li   TESTNUM, 15
  li   t1, 0x42100000
  .irp gap, 6, 7, 8, 9, 10
    fmul.s f22, f2, f3
    .rept \gap
      addi x0, x0, 0
    .endr
    fadd.s f23, f22, f22
    fmv.x.w t0, f23
    bne  t0, t1, fail
  .endr
  li   t1, 0x40E00000
  .irp gap, 0, 1, 2, 3
    fmv.w.x f24, zero
    flw  f24, 16(a0)
    .rept \gap
      addi x0, x0, 0
    .endr
    fsgnj.s f25, f24, f24
    fmv.x.w t0, f25
    bne  t0, t1, fail
  .endr

  li   TESTNUM, 16
  la   a2, fh_cold
  lw   t2, 0(a2)
  fadd.s f26, f2, f3
  lw   t3, 512(a2)
  fsgnj.s f27, f9, f9
  fmv.x.w t0, f26
  li   t1, 0x41100000
  bne  t0, t1, fail
  fmv.x.w t0, f27
  li   t1, 0x40A00000
  bne  t0, t1, fail
  li   t1, 0x0BADF00D
  bne  t2, t1, fail
  bne  t3, t1, fail

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 4
fdat:
  .float 6.0
  .float 3.0
  .float 16.0
  .float 5.0
  .float 7.0
  .word  0x12345678
  .word  0
  .word  fdat + 16
  .word  0x04
  .align 12
fh_cold:
  .word  0x0BADF00D
  .space 508
  .word  0x0BADF00D
  TEST_DATA
RVTEST_DATA_END
