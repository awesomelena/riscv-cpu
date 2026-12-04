# test_wb.S - write-traffic microbenchmark

    .section .text.init
    .globl _start
_start:
    li   gp, 1                  
    li   t0, 16                 # 16 outer passes
outer:
    li   t1, 0x80009000         # restart the pointer each pass
inner:
    add  t2, t1, t0             # value = address + pass counter
    
    sw   t2, 0(t1)              
    addi t1, t1, 4              
    li   t3, 0x80009040         # one past the last hot word
    bne  t1, t3, inner          # more words in this pass?
    addi t0, t0, -1             # one pass done
    bnez t0, outer              # more passes?


    li   t1, 0x8000A000
    lw   t4, 0(t1)              # conflicts with hot line 0 (set 0)
    li   t1, 0x8000A020
    lw   t4, 0(t1)              # conflicts with hot line 1 (set 1)
    
    li   t1, 0x8000B000
    lw   t4, 0(t1)              # 3rd unique tag for set 0: evicts dirty hot line 0
    li   t1, 0x8000B020
    lw   t4, 0(t1)              # 3rd unique tag for set 1: evicts dirty hot line 1
  

    li   t1, 0x80009000
    lw   t2, 0(t1)              # refills hot line 0 from memory
    li   t3, 0x80009001         # expected: address + 1
    bne  t2, t3, fail
    li   gp, 2                  # test number 2: second word
    li   t1, 0x8000903C
    lw   t2, 0(t1)
    li   t3, 0x8000903D
    bne  t2, t3, fail

# exit idiom: identical to test_m.S
pass:
    li   a0, 1                  # 1 = all tests passed
    la   a1, tohost
    sw   a0, 0(a1)
1:  j    1b

fail:
    sll  a0, gp, 1              # (test number << 1) | 1
    or   a0, a0, 1
    la   a1, tohost
    sw   a0, 0(a1)
1:  j    1b


    .section .tohost, "aw", @progbits
    .align 6
    .globl tohost
tohost:   .dword 0
    .align 6
    .globl fromhost
fromhost: .dword 0
