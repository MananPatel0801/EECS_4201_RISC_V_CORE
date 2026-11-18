# jalr x0, 0(x7) is a plain indirect jump, not a return: rs1 is not a link
# register, so in the RISC-V hint table it neither pushes nor pops (BR_JALR
# in bp_pkg). It is made inside a called function, so the RAS holds that
# call's return address the whole time. The jump goes to tgt, and tgt then
# returns to main through x1. If the indirect jump wrongly popped the RAS,
# that return would lose its entry; if it wrongly read the RAS, the jump
# would be steered to main. Each step shifts a digit into x6. Expected per
# pass:  in f (1), at tgt (2), back in main (3)  ->  x6 = 0x123
# The loop runs four times. The two instructions after the indirect jump
# and after the return must never retire; they are only fetched on a
# mispredicted jump or return.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-indirect-jump.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-indirect-jump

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
    addi x8, x0, 0x123      # expected sequence

loop:
    addi  x6, x0, 0
    jal   x1, f
    slli  x6, x6, 4         # back in main
    ori   x6, x6, 3
    bne   x6, x8, fail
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
    # Padding: keeps f's indirect jump and return out of the BTB entries the
    # loop's jal and blt use (32 entries, so PCs 128 bytes apart collide).
    .rept 2
    addi x0, x0, 0
    .endr

f:
    slli  x6, x6, 4         # in f
    ori   x6, x6, 1
tgt_addr:
    auipc x7, %pcrel_hi(tgt)
    addi  x7, x7, %pcrel_lo(tgt_addr)
    jalr  x0, 0(x7)         # plain indirect jump: no push, no pop
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

tgt:
    slli  x6, x6, 4         # at the indirect jump's target
    ori   x6, x6, 2
    jalr  x0, 0(x1)         # return to main
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
