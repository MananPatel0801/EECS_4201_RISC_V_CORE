# JALR forms where both rd and rs1 are link registers (x1/x5). In the
# RISC-V return-address hint table:
#   jalr x1, 0(x5) and jalr x5, 0(x1)  rd != rs1  -> pop, then push
#   jalr x1, 0(x1)                     rd == rs1  -> push only
# The first two form a coroutine swap: main calls co through x5, co jumps
# back to main through x5 while linking x1, main jumps back into co through
# x1 while linking x5, and co finally returns through x5. Then main calls g
# with jalr x1, 0(x1), which must read the old x1 (g's address) before
# writing the link. Each step shifts a digit into x6. Expected per pass:
#   in co (1), back in main (2), back in co (3), back in main (4),
#   in g (5), back in main (6)  ->  x6 = 0x123456
# The loop runs four times. The two instructions after g's return must
# never retire; they are only fetched on a mispredicted return.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-link-swap.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-link-swap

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
    jal   x5, co            # call through x5: push
    slli  x6, x6, 4         # back in main from co
    ori   x6, x6, 2
    jalr  x5, 0(x1)         # rd = x5, rs1 = x1: pop, then push
    slli  x6, x6, 4         # back in main after co returns
    ori   x6, x6, 4
g_addr:
    auipc x1, %pcrel_hi(g)
    addi  x1, x1, %pcrel_lo(g_addr)
    jalr  x1, 0(x1)         # rd = rs1 = x1: push only
    slli  x6, x6, 4         # back in main from g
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

co:
    slli  x6, x6, 4         # in co
    ori   x6, x6, 1
    jalr  x1, 0(x5)         # rd = x1, rs1 = x5: pop, then push
    slli  x6, x6, 4         # back in co
    ori   x6, x6, 3
    jalr  x0, 0(x5)         # return through x5: pop
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

g:
    slli  x6, x6, 4         # in g
    ori   x6, x6, 5
    jalr  x0, 0(x1)         # return: pop
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
