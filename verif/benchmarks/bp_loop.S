# bp_loop.S
#
# Positive branch-prediction benchmark.
# Repeats a simple backward conditional branch many times.
# A 2-bit BHT should learn that the branch is usually taken.

.section .text
.globl _start

_start:
    li x1, 0          # loop counter
    li x2, 20         # number of iterations

loop:
    addi x1, x1, 1
    blt  x1, x2, loop

    # Simple correctness check:
    # x1 should equal 20 after the loop
    li x3, 20
    bne x1, x3, fail

pass:
    li x1, 1
    ecall
    # Let the testbench's five-cycle ECALL check finish before the fail ECALL.
    .rept 4
    nop
    .endr

fail:
    li x1, 0
    ecall
