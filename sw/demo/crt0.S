    .section .text.init
    .globl _start
_start:
    li sp, 0x80010000

    la t0, _sidata
    la t1, _sdata
    la t2, _edata
    bgeu t1, t2, 2f
1:  lw t3, 0(t0)
    sw t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t1, t2, 1b
2:
    la t0, _sbss
    la t1, _ebss
    bgeu t0, t1, 4f
3:  sw zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, 3b
4:
    call main

    sll a0, a0, 1
    ori a0, a0, 1
    la a1, tohost
    sw a0, 0(a1)
5:  j 5b

    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0
