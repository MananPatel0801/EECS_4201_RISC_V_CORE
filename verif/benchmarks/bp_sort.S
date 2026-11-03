# Bubble-sort eight signed integers, then check every result exactly.
# Seven shrinking passes perform 28 adjacent comparisons.
.option norvc
.section .text
.globl _start

_start:
    la x3, values
    li x4, 7                 # comparisons remaining in this pass

outer:
    mv x5, x3                # current adjacent pair
    mv x6, x4                # inner-loop counter
inner:
    lw x7, 0(x5)
    lw x8, 4(x5)
    bge x8, x7, no_swap       # signed comparison: skip already ordered pairs
    sw x8, 0(x5)
    sw x7, 4(x5)
no_swap:
    addi x5, x5, 4
    addi x6, x6, -1
    bne x6, x0, inner         # loop control: one exit per pass
    addi x4, x4, -1
    bne x4, x0, outer         # loop control: seven passes

    la x5, expected
    li x6, 8
verify:
    lw x7, 0(x3)
    lw x8, 0(x5)
    bne x7, x8, fail          # verify exact values, including the duplicate
    addi x3, x3, 4
    addi x5, x5, 4
    addi x6, x6, -1
    bne x6, x0, verify        # verification loop control

    # The TB watches fetch: keep ECALL beyond a taken loop's wrong path.
    .rept 4
    nop
    .endr
pass:
    li x1, 1                 # existing ECALL pass convention
    ecall
    # Keep failure code beyond the testbench's five-cycle delayed check.
    .rept 8
    nop
    .endr
fail:
    li x1, 0
    ecall
    .rept 8
    nop
    .endr
    j fail                   # never execute the inline data

.balign 4
values:
    .word 7, -3, 5, 0, -1, 5, 2, -8
expected:
    .word -8, -3, -1, 0, 2, 5, 5, 7
