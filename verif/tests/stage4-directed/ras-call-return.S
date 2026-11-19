# Simple call and return, repeated four times from the same call site.
# JAL x1 calls a leaf that adds one to x6 and returns with jalr x0, 0(x1)
# (the RISC-V return hint, BR_RET in bp_pkg). Every return must land on the
# instruction after the call, and the two instructions placed after the
# return must never retire (they are only fetched on a mispredicted return).
# Repeating the call warms the BTB, so later returns take the RAS/BTB
# prediction path instead of the cold-miss path.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-call-return.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-call-return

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
    addi x6, x0, 0          # leaf call count
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations

loop:
    jal   x1, leaf
    addi  x3, x3, 1
    blt   x3, x4, loop

    addi  x7, x0, 4
    bne   x6, x7, fail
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

leaf:
    addi  x6, x6, 1
    jalr  x0, 0(x1)         # return
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
