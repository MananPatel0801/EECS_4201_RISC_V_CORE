# Two cold taken branches linked by their targets. The first BEQ redirects
# in EX to the second BEQ, which must then reach EX and redirect to reached.
# The branches are consecutive on the executed path. Recovery refills the
# pipeline between them.
# PASS requires both wrong-path marker pairs (x5/x6 and x7/x8) to remain
# zero and exactly one visit to reached (x9 = 1). The ECALL signature is
# x1 = 1 for PASS or x1 = 0 for FAIL.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in back-to-back.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=back-to-back

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless every check completes
    addi x5, x0, 0          # first redirect: wrong-path markers
    addi x6, x0, 0
    addi x7, x0, 0          # second redirect: wrong-path markers
    addi x8, x0, 0
    addi x9, x0, 0          # final target execution count

first:
    beq  x0, x0, second
    addi x5, x0, 1         # first wrong path: must not retire
    addi x6, x0, 1

second:
    beq  x0, x0, reached   # next valid instruction after first branch
    addi x7, x0, 1         # second wrong path: must not retire
    addi x8, x0, 1

reached:
    addi x9, x9, 1         # final correct path must execute exactly once
    or   x10, x5, x6
    or   x11, x7, x8
    or   x10, x10, x11
    bne  x10, x0, fail     # all four wrong-path markers must remain zero
    addi x11, x0, 1
    bne  x9, x11, fail     # final target marker must equal one
    addi x1, x0, 1
    ecall
    # Keep the fail block beyond top_tb's five-cycle ECALL delay.
    .rept 8
    addi x0, x0, 0
    .endr

fail:
    addi x1, x0, 0
    ecall
    .rept 8
    addi x0, x0, 0
    .endr
