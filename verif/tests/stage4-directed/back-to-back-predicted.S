# Two predicted-taken JALs fetched in consecutive cycles.
# j1 jumps to j2, and j2 is itself a JAL. After the first pass both are in
# the BTB, so fetch predicts j1 taken, fetches j2 the next cycle and
# predicts it taken too, with no bubble between them. Neither should
# mispredict on the warm passes, and the fall-through instructions after
# each jump must never retire.
# This differs from back-to-back.S, which runs once with a cold predictor
# and checks two redirects from execute.
# Expected: x10 = 4 (j3 reached once per pass), x12 = 0 (wrong-path marker).
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in back-to-back-predicted.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=back-to-back-predicted

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless every check completes
    addi x10, x0, 0         # j3 arrivals
    addi x12, x0, 0         # wrong-path marker
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations

loop:
j1:
    jal  x0, j2
    addi x12, x12, 1        # fall-through: must not retire
    addi x12, x12, 1
j2:
    jal  x0, j3             # first instruction at j1's target
    addi x12, x12, 1        # fall-through: must not retire
    addi x12, x12, 1
j3:
    addi x10, x10, 1
    addi x3, x3, 1
    blt  x3, x4, loop

    addi x13, x0, 4
    bne  x10, x13, fail     # j3 once per pass
    bne  x12, x0, fail      # no wrong-path write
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
