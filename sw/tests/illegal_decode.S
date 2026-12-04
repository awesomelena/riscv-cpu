#include "riscv_test.h"
#include "test_macros.h"

#define SENTINEL 0x5A5A

#define EXPECT_ILLEGAL(n, enc)          \
  li   TESTNUM, n;                       \
  li   x9, SENTINEL;                     \
  mv   s4, s3;                           \
  .word enc;                            \
  addi s4, s4, 1;                        \
  bne  s3, s4, fail;                     \
  li   t0, 2;                            \
  bne  s2, t0, fail;                     \
  li   t0, SENTINEL;                     \
  bne  x9, t0, fail;

#define EXPECT_LEGAL(n, enc)            \
  li   TESTNUM, n;                       \
  mv   s4, s3;                           \
  .word enc;                            \
  bne  s3, s4, fail;

RVTEST_RV32U
RVTEST_CODE_BEGIN

  la   t0, handler
  csrw mtvec, t0
  li   s3, 0
  li   s2, 0
  la   x6, tdat
  li   x7, 0x1234

  EXPECT_ILLEGAL( 2, 0x407324B3)
  EXPECT_ILLEGAL( 3, 0x047304B3)
  EXPECT_ILLEGAL( 4, 0x407314B3)
  EXPECT_ILLEGAL( 5, 0x407334B3)
  EXPECT_ILLEGAL( 6, 0x807304B3)

  EXPECT_ILLEGAL(23, 0x207304B3)
  EXPECT_ILLEGAL(24, 0x087344B3)
  EXPECT_ILLEGAL(25, 0x60331493)
  EXPECT_ILLEGAL(26, 0x28835493)
  EXPECT_ILLEGAL(27, 0x0A7304B3)

  EXPECT_ILLEGAL( 7, 0x000314E7)
  EXPECT_ILLEGAL( 8, 0x00732463)
  EXPECT_ILLEGAL( 9, 0x00733463)

  EXPECT_ILLEGAL(10, 0x00033483)
  EXPECT_ILLEGAL(11, 0x00036483)
  EXPECT_ILLEGAL(12, 0x00733023)

  li   TESTNUM, 13
  lw   t0, 0(x6)
  li   t1, 0x600DC0DE
  bne  t0, t1, fail

  EXPECT_ILLEGAL(14, 0x0000200F)
  EXPECT_ILLEGAL(15, 0x000044F3)
  EXPECT_ILLEGAL(16, 0x10200073)
  EXPECT_ILLEGAL(17, 0x7B200073)
  EXPECT_ILLEGAL(18, 0x00000000)

  EXPECT_LEGAL(20, 0x0FF0000F)
  EXPECT_LEGAL(21, 0x0000100F)
  li   TESTNUM, 22
  li   x9, 0
  xor  x9, x6, x7
  xor  t0, x6, x7
  bne  x9, t0, fail
  bne  s3, s4, fail
  li   TESTNUM, 28
  mv   s4, s3
  li   x9, 0
  .word 0x407344B3
  xor  t0, x6, x7
  not  t0, t0
  bne  x9, t0, fail
  bne  s3, s4, fail

  TEST_PASSFAIL

  .align 2
handler:
  csrr s2, mcause
  addi s3, s3, 1
  csrr t0, mepc
  addi t0, t0, 4
  csrw mepc, t0
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 2
tdat: .word 0x600DC0DE
RVTEST_DATA_END
