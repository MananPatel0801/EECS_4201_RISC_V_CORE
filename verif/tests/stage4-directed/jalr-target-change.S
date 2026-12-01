# One JALR whose target changes on every execution.
# jalr x0, 0(x6) is a plain indirect jump (BR_JALR: rs1 is not a link
# register), so the BTB holds the last target it went to. The loop sends it
# to tgt_a, tgt_b, tgt_a, tgt_b. The first pass misses in the BTB (wrong
# direction). Each later pass hits and is predicted taken to the previous
# target: right direction, wrong target, three times. Execute must redirect
# to the real target and squash the two instructions fetched from the
# predicted one. Each target counts its own arrivals, so a wrong-path
# instruction that retired would change a count.
# Expected: x10 = 2 (tgt_a), x11 = 2 (tgt_b), x12 = 0 (wrong-path marker).
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in jalr-target-change.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=jalr-target-change

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless every check completes
    addi x10, x0, 0         # tgt_a arrivals
    addi x11, x0, 0         # tgt_b arrivals
    addi x12, x0, 0         # wrong-path marker
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations

loop:
    la   x6, tgt_a          # even pass: tgt_a
    andi x14, x3, 1
    beq  x14, x0, go
    la   x6, tgt_b          # odd pass: tgt_b
go:
    jalr x0, 0(x6)          # same PC every pass, target alternates
    addi x12, x12, 1        # fall-through: must not retire
    addi x12, x12, 1

tgt_a:
    addi x10, x10, 1
    jal  x0, next
tgt_b:
    addi x11, x11, 1
next:
    addi x3, x3, 1
    blt  x3, x4, loop

    addi x13, x0, 2
    bne  x10, x13, fail     # each target exactly twice
    bne  x11, x13, fail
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
