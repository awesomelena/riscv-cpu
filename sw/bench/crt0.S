# crt0.S - Minimal boot environment for C benchmarks
    .section .text.init
    .globl _start
_start:
    # 1. Initialize Stack Pointer to top of 64KB memory (0x80010000)
    li sp, 0x80010000

    # 2. Zero the BSS section (uninitialized globals)
    la t0, _sbss
    la t1, _ebss
    bge t0, t1, 2f
1:  sw zero, 0(t0)
    addi t0, t0, 4
    blt t0, t1, 1b
2:
    # 3. Call main() in the C code
    call main

    # 4. Exit idiom (write (return_val << 1) | 1 to tohost)
    sll a0, a0, 1
    ori a0, a0, 1
    la a1, tohost
    sw a0, 0(a1)
3:  j 3b

# The tohost mailbox
    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0