# Nested calls three deep, returning in order, repeated four times.
# main -> f1 -> f2 -> f3, then f3 returns to f2, f2 to f1, f1 to main.
# Each step shifts a digit into x6, so a return that lands anywhere but the
# instruction after its own call breaks the sequence. Expected per pass:
#   enter f1 (1), enter f2 (2), enter f3 (3),
#   back in f2 (4), back in f1 (5), back in main (6)  ->  x6 = 0x123456
# f1 and f2 keep their own return address in x20/x21 across the inner call
# (no memory stack). The two instructions after every return must never
# retire; they are only fetched on a mispredicted return.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-nested-calls.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-nested-calls

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x2, x0, 0          # keep top_tb's stack-end check from firing
    addi x1, x0, 0          # fail unless every check completes
    addi x10, x0, 0         # wrong-path markers
    addi x11, x0, 0
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations
    lui  x7, 0x123          # expected sequence 0x123456
    addi x7, x7, 0x456

loop:
    addi  x6, x0, 0
    jal   x1, f1
    slli  x6, x6, 4         # back in main
    ori   x6, x6, 6
    bne   x6, x7, fail
    addi  x3, x3, 1
    blt   x3, x4, loop

    or    x9, x10, x11
    bne   x9, x0, fail
    addi  x1, x0, 1
    ecall
    # top_tb detects ECALL in fetch and waits five cycles. Keep the fail
    # block beyond that window so it cannot overwrite the pass signature.
    .rept 8
    addi x0, x0, 0
    .endr

fail:
    addi x1, x0, 0
    ecall
    .rept 8
    addi x0, x0, 0
    .endr

f1:
    slli  x6, x6, 4         # enter f1
    ori   x6, x6, 1
    addi  x20, x1, 0
    jal   x1, f2
    slli  x6, x6, 4         # back in f1
    ori   x6, x6, 5
    addi  x1, x20, 0
    jalr  x0, 0(x1)         # return to main
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

f2:
    slli  x6, x6, 4         # enter f2
    ori   x6, x6, 2
    addi  x21, x1, 0
    jal   x1, f3
    slli  x6, x6, 4         # back in f2
    ori   x6, x6, 4
    addi  x1, x21, 0
    jalr  x0, 0(x1)         # return to f1
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

f3:
    slli  x6, x6, 4         # enter f3
    ori   x6, x6, 3
    jalr  x0, 0(x1)         # return to f2
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
