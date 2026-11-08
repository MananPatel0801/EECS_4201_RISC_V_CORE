# Taken-branch direction recovery: architectural baseline test.
# The current core fetches sequentially, then redirects a taken branch in EX.
# Both younger instructions must be squashed. Separate markers detect either
# wrong-path instruction retiring; x0 operands avoid branch data hazards.
#
# PASS now means redirect/squash correctness on the current baseline core.
# A dynamic predictor is not integrated: predicted-vs-actual direction and
# recovery from a predicted-taken/actual-not-taken branch await integration.
# No predictor state, update gating, target prediction, or aliasing is checked.
#
# Rebuild using an existing GNU RISC-V toolchain (no compressed instructions):
# riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 -o /tmp/wrong-direction.o wrong-direction.S
# riscv64-unknown-elf-ld -m elf32lriscv --no-relax -Ttext=0x01000000 -e _start -o /tmp/wrong-direction.elf /tmp/wrong-direction.o
# riscv64-unknown-elf-objcopy -O binary -j .text /tmp/wrong-direction.elf /tmp/wrong-direction.bin
# Convert each successive four binary bytes to one little-endian 8-digit hex
# word per line in wrong-direction.x, as used by the existing .x tests.
# Run from the repository root:
# The current Makefile's wildcard lists bht.sv before bp_pkg.sv. Supply the
# package first on the command line (no Makefile change required):
# sources="$(pwd)/code/bp_pkg.sv $(find "$(pwd)/code" -maxdepth 1 -name '*.sv' ! -name bp_pkg.sv | sort)"
# make -C verif sim TEST_DIR=stage4-directed TEST=wrong-direction DESIGN_SRCS="$sources"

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
