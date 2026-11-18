# A call immediately followed by a return: the leaf function is a single
# jalr x0, 0(x1), so the return is the first instruction fetched at the call
# target, while the call itself is still in decode. The RAS is updated in
# execute, so this is the closest a return can follow its call. Two calls
# sit back to back in the loop body and the loop runs four times.
# Every return must land on the instruction after its own call; x6 counts
# the landings and must reach 8. The two instructions after the return
# must never retire; they are only fetched on a mispredicted return.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-leaf-return.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-leaf-return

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
    addi x6, x0, 0          # return landings
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations

loop:
    jal   x1, leaf
    addi  x6, x6, 1         # landed after the first call
    jal   x1, leaf
    addi  x6, x6, 1         # landed after the second call
    addi  x3, x3, 1
    blt   x3, x4, loop

    addi  x7, x0, 8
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
    jalr  x0, 0(x1)         # the whole function: return straight away
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
