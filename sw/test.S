# test.S - smoke test, now Spike-compatible (cosim-ready)

    .section .text.init
    .globl _start
_start:
    addi  x1, x0, 5         # x1 = 5
    addi  x2, x0, 7         # x2 = 7
    add   x3, x1, x2        # x3 = 12
    la    x10, result
    sw    x3, 0(x10)        # result = 12
    lw    x5, 0(x10)        # x5 = 12 (round-trip through memory)

    addi  x6, x0, 0         # accumulator
    addi  x4, x0, 10        # loop counter
loop:
    add   x6, x6, x1        # x6 += 5
    addi  x4, x4, -1
    bne   x4, x0, loop      # x6 = 50 after 10 iterations

    sub   x7, x0, x3        # x7 = -12

    # report success via tohost (Spike exits here)...
    li    a0, 1
    la    a1, tohost
    sw    a0, 0(a1)
    # ...and halt the hardware
    ebreak

    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0

    .data
    .globl result
result: .word 0
