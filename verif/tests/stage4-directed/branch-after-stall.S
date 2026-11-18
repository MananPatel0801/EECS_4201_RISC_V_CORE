# Branch immediately after a load-use stall (RV32I baseline correctness).
# lw in EX and bne in decode both name x9: hazard_unit must stall.
# x9 starts at zero, so using stale data would incorrectly fall through.
# The loaded 1 makes the branch taken; both younger writes must be squashed.
# Scratch byte offset 512 is outside this program's instruction image.
# This tests architectural recovery, not predictor state or update gating.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in branch-after-stall.x.
# Run from the repository root, with the existing package-order workaround:
# sources="$(pwd)/code/bp_pkg.sv $(find "$(pwd)/code" -maxdepth 1 -name '*.sv' ! -name bp_pkg.sv | sort)"
# make -C verif sim TEST_DIR=stage4-directed TEST=branch-after-stall DESIGN_SRCS="$sources"

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x8, x0, 1          # scratch value; settle before the store
    addi x1, x0, 0          # fail unless all checks complete
    addi x5, x0, 0          # first wrong-path marker
    addi x6, x0, 0          # second wrong-path marker
    addi x7, x0, 0          # correct-path execution marker
    addi x9, x0, 0          # stale branch operand would be not taken
    sw   x8, 512(x0)

load_use_pair:
    lw   x9, 512(x0)
    bne  x9, x0, taken     # adjacent consumer: real load-use stall
    addi x5, x0, 1         # wrong path: must not retire
    addi x6, x0, 1         # wrong path: must not retire

taken:
    addi x7, x7, 1         # target must execute exactly once
    or   x10, x5, x6
    bne  x10, x0, fail     # either wrong-path write is a failure
    addi x11, x0, 1
    bne  x7, x11, fail     # verify correct-path marker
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
