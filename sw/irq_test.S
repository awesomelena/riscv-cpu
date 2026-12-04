# irq_test.S - directed external-interrupt test
    .section .text.init
    .globl _start
_start:
    la   t0, handler
    csrw mtvec, t0
    li   tp, 0                    # handler-entry count

    # A1: pending but disabled must be deferred
    li   t0, (1 << 11)
    csrw mie, t0                  # MEIE=1, but mstatus.MIE still 0
    li   t1, 1
    li   t2, 0x40008010           # ACK_ADDR: uncacheable, tb-decoded
    sw   t1, 0(t2)                # tell tb: RAISE the line
    li   t3, 200
1:  addi t3, t3, -1
    bnez t3, 1b
    bnez tp, fail2                # any handler entry here is a bug

    # A2: the pending interrupt must be VISIBLE in mip
    csrr t4, mip
    srli t4, t4, 11
    andi t4, t4, 1
    beqz t4, fail3

    # A3: enabling MIE takes it
    csrsi mstatus, 8              # MIE=1
    li   t5, 1
    li   t3, 200
2:  beq  tp, t5, roundB
    addi t3, t3, -1
    bnez t3, 2b
    j    fail4

    # B: four more rounds; round 3 under a D$-miss storm
roundB:
    li   s0, 2                    # next expected count
round_loop:
    
    li   t0, 3
    bne  s0, t0, no_storm
    la   t1, _start               # stride reads over 8KB: guaranteed
    li   t2, 32                   #   conflict+capacity misses at 4KB D$
storm:
    lw   t3, 0(t1)
    addi t1, t1, 256
    addi t2, t2, -1
    bnez t2, storm
no_storm:
    li   t1, 1
    li   t2, 0x40008010
    sw   t1, 0(t2)                # RAISE
    li   t3, 2000
3:  beq  tp, s0, round_done
    addi t3, t3, -1
    bnez t3, 3b
    j    fail5
round_done:
    addi s0, s0, 1
    li   t0, 6
    bne  s0, t0, round_loop

    # PASS
    li   a0, 1
    la   a1, tohost
    sw   a0, 0(a1)
    ebreak

fail2:  li a0, 5   # (2<<1)|1
    j    report
fail3:  li a0, 7
    j    report
fail4:  li a0, 9
    j    report
fail5:  li a0, 11
report:
    la   a1, tohost
    sw   a0, 0(a1)
    ebreak

    # handler: verify cause, count, drop the line, return
    .align 2
handler:
    csrr s10, mcause
    li   s11, 0x8000000B          # machine external interrupt
    bne  s10, s11, bad_cause
    addi tp, tp, 1
    li   s10, 0x40008010
    sw   zero, 0(s10)             # tell tb: DROP the line
    mret
bad_cause:
    li   s10, 13                  # (6<<1)|1
    la   s11, tohost
    sw   s10, 0(s11)
    ebreak

    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0
