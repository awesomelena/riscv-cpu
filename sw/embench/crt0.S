    .section .text.init
    .globl _start
_start:
    li sp, 0x80020000

    la t0, _sbss
    la t1, _ebss
    bge t0, t1, 2f
1:  sw zero, 0(t0)
    addi t0, t0, 4
    blt t0, t1, 1b
2:
    call main

    sll a0, a0, 1
    ori a0, a0, 1
    la a1, tohost
    sw a0, 0(a1)
3:  j 3b

    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0
