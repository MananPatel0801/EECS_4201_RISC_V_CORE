# Cold taken-branch recovery. The first fetch at direction_branch misses
# in the BTB and falls through. The always-taken BEQ uses x0 operands, so
# EX can redirect without waiting for operand data.
# At taken, x5 and x6 must both be zero after the two wrong-path writes
# are squashed. The ECALL signature is x1 = 1 for PASS or x1 = 0 for FAIL.
#
# Rebuild using an existing GNU RISC-V toolchain (no compressed instructions):
# riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -o /tmp/wrong-direction.o wrong-direction.S
# riscv64-unknown-elf-ld -m elf32lriscv --no-relax -Ttext=0x01000000 -e _start -o /tmp/wrong-direction.elf /tmp/wrong-direction.o
# riscv64-unknown-elf-objcopy -O binary -j .text /tmp/wrong-direction.elf /tmp/wrong-direction.bin
# Convert each successive four binary bytes to one little-endian 8-digit hex
# word per line in wrong-direction.x, as used by the existing .x tests.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=wrong-direction

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless all checks complete
    addi x5, x0, 0          # first wrong-path marker
    addi x6, x0, 0          # second wrong-path marker

direction_branch:
    beq  x0, x0, taken     # actual taken, sequential fetch is wrong
    addi x5, x0, 1         # wrong path: must not retire
    addi x6, x0, 1         # wrong path: must not retire

taken:
    or   x7, x5, x6
    bne  x7, x0, fail
    addi x1, x0, 1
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
