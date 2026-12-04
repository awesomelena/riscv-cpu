#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   s1, trap_count
  sw   zero, 0(s1)

  li   TESTNUM, 2
  csrr t0, misa
  andi t1, t0, 0x20
  beqz t1, fail

  li   TESTNUM, 3
  csrr t0, mstatus
  li   t1, 0x80006000
  and  t2, t0, t1
  bnez t2, fail

  li   TESTNUM, 4
  csrr t0, fflags
  lw   t1, 0(s1)
  li   t2, 1
  bne  t1, t2, fail

  li   TESTNUM, 5
  fmv.x.w t0, f0
  lw   t1, 0(s1)
  li   t2, 2
  bne  t1, t2, fail

  li   TESTNUM, 6
  li   t0, 0x2000
  csrs mstatus, t0
  li   t0, 0x123FF
  csrw fcsr, t0
  csrr t1, fcsr
  li   t2, 0xFF
  bne  t1, t2, fail
  csrr t1, frm
  li   t2, 7
  bne  t1, t2, fail
  csrr t1, fflags
  li   t2, 31
  bne  t1, t2, fail

  li   TESTNUM, 7
  csrr t0, mstatus
  li   t1, 0x80006000
  and  t0, t0, t1
  bne  t0, t1, fail

  li   TESTNUM, 8
  csrwi frm, 3
  csrr t1, fcsr
  li   t2, 0x7F
  bne  t1, t2, fail
  csrwi fflags, 0
  csrr t1, fcsr
  li   t2, 0x60
  bne  t1, t2, fail

  li   TESTNUM, 9
  csrwi frm, 5
  fadd.s ft0, ft1, ft2
  lw   t1, 0(s1)
  li   t2, 3
  bne  t1, t2, fail

  li   TESTNUM, 10
  csrwi frm, 0
  .word 0x0020D053 | (5 << 12)
  lw   t1, 0(s1)
  li   t2, 4
  bne  t1, t2, fail

  li   TESTNUM, 11
  li   t0, 0x6000
  csrc mstatus, t0
  csrr t0, frm
  lw   t1, 0(s1)
  li   t2, 5
  bne  t1, t2, fail

  TEST_PASSFAIL

  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t5, mcause
  li   t6, 2
  bne  t5, t6, fail
  la   t5, trap_count
  lw   t6, 0(t5)
  addi t6, t6, 1
  sw   t6, 0(t5)
  csrr t5, mepc
  addi t5, t5, 4
  csrw mepc, t5
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  .align 2
trap_count: .word 0
  TEST_DATA
RVTEST_DATA_END
