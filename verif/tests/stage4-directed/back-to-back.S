# Two taken conditional branches, consecutive on the executed path.
# The second branch is the first instruction at the first branch's target.
# Each redirect must squash its two younger register writes. The second
# branch must survive recovery from the first redirect and redirect again.
# Static branch addresses are 12 bytes apart; no non-branch instruction
# executes between them. This checks baseline control flow, not predictor
# state, update arbitration, or consecutive-cycle predictor requests.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in back-to-back.x.
# Run from the repository root with the existing package-order workaround:
# sources="$(pwd)/code/bp_pkg.sv $(find "$(pwd)/code" -maxdepth 1 -name '*.sv' ! -name bp_pkg.sv | sort)"
# make -C verif sim TEST_DIR=stage4-directed TEST=back-to-back DESIGN_SRCS="$sources"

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
