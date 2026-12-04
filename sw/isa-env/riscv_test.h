#ifndef _ENV_PHASE1_TEST_H
#define _ENV_PHASE1_TEST_H

#define RVTEST_FP_ENABLE                        \
  li a0, MSTATUS_FS & (MSTATUS_FS >> 1);        \
  csrs mstatus, a0;                             \
  csrwi fcsr, 0

#define RVTEST_RV32U  .macro init; .endm
#define RVTEST_RV64U  .macro init; .endm
#define RVTEST_RV32UF .macro init; RVTEST_FP_ENABLE; .endm
#define RVTEST_RV64UF .macro init; RVTEST_FP_ENABLE; .endm
#define RVTEST_RV32UD .macro init; RVTEST_FP_ENABLE; .endm
#define RVTEST_RV64UD .macro init; RVTEST_FP_ENABLE; .endm
#define TESTNUM gp

#define RVTEST_RV32M  .macro init; .endm
#define RVTEST_RV64M  .macro init; .endm
#define RVTEST_RV32S  .macro init; .endm
#define RVTEST_RV64S  .macro init; .endm

#ifndef MSTATUS_MPP
#define MSTATUS_MPP               0x00001800
#endif
#ifndef MSTATUS_FS
#define MSTATUS_FS                0x00006000
#endif
#ifndef CAUSE_MISALIGNED_FETCH
#define CAUSE_MISALIGNED_FETCH    0x0
#endif
#ifndef CAUSE_ILLEGAL_INSTRUCTION
#define CAUSE_ILLEGAL_INSTRUCTION 0x2
#endif
#ifndef CAUSE_BREAKPOINT
#define CAUSE_BREAKPOINT          0x3
#endif
#ifndef CAUSE_MISALIGNED_LOAD
#define CAUSE_MISALIGNED_LOAD     0x4
#endif
#ifndef CAUSE_MISALIGNED_STORE
#define CAUSE_MISALIGNED_STORE    0x6
#endif
#ifndef CAUSE_USER_ECALL
#define CAUSE_USER_ECALL          0x8
#endif
#ifndef CAUSE_MACHINE_ECALL
#define CAUSE_MACHINE_ECALL       0xb
#endif
#ifndef PRV_S
#define PRV_S                     1
#endif
#ifndef MSTATUS_MIE
#define MSTATUS_MIE               0x00000008
#endif
#ifndef MIP_SSIP
#define MIP_SSIP                  0x00000002
#endif
#ifndef SSTATUS_SPIE
#define SSTATUS_SPIE              0x00000020
#endif
#ifndef SSTATUS_SPP
#define SSTATUS_SPP               0x00000100
#endif
#ifndef SSTATUS_SUM
#define SSTATUS_SUM               0x00040000
#endif
#ifndef SSTATUS_MXR
#define SSTATUS_MXR               0x00080000
#endif
#ifndef MSTATUS_TVM
#define MSTATUS_TVM               0x00100000
#endif
#ifndef MSTATUS_TSR
#define MSTATUS_TSR               0x00400000
#endif

#define RVTEST_CODE_BEGIN \
  .section .text.init;    \
  .globl _start;          \
  .weak mtvec_handler;    \
_start:                   \
  la t0, 91f;             \
  csrw mtvec, t0;         \
  j 92f;                  \
  .align 2;               \
91:                       \
  la t5, mtvec_handler;   \
  beqz t5, 93f;           \
  jr t5;                  \
93:                       \
  sll a0, TESTNUM, 1;     \
  or a0, a0, 1;           \
  la a1, tohost;          \
  sw a0, 0(a1);           \
94:                       \
  j 94b;                  \
92:                       \
  init;                   \
  li TESTNUM, 0;

#define RVTEST_CODE_END \
  unimp;

#define RVTEST_PASS  \
  li   a0, 1;        \
  la   a1, tohost;   \
  sw   a0, 0(a1);    \
1: j   1b;

#define RVTEST_FAIL    \
  sll  a0, TESTNUM, 1; \
  or   a0, a0, 1;      \
  la   a1, tohost;     \
  sw   a0, 0(a1);      \
1: j   1b;

#define RVTEST_DATA_BEGIN                       \
  .align 4; .global begin_signature; begin_signature:

#define RVTEST_DATA_END                         \
  .align 4; .global end_signature; end_signature: \
  .pushsection .tohost, "aw", @progbits;        \
  .align 6; .global tohost;   tohost:   .dword 0; \
  .align 6; .global fromhost; fromhost: .dword 0; \
  .popsection;

#endif
