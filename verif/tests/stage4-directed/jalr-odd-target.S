# JALR with an odd target address: the spec says target = (rs1 + imm) & ~1.
# x7 holds the landing label's address plus one. After the jump, AUIPC
# captures the PC actually reached; it must be the even label address.
# The two younger instructions after the JALR must also be squashed.
#
# The base register is x7 on purpose: JALR with rs1 = x1 or x5 and rd = x0 is
# the RISC-V return hint (BR_RET in bp_pkg), so it would test the RAS path
# instead of a plain indirect jump. top_tb also treats jalr x0, 0(x1) as ret.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in jalr-odd-target.x.
# Run from the repository root with the existing package-order workaround:
# sources="$(pwd)/code/bp_pkg.sv $(find "$(pwd)/code" -maxdepth 1 -name '*.sv' ! -name bp_pkg.sv | sort)"
# make -C verif sim TEST_DIR=stage4-directed TEST=jalr-odd-target DESIGN_SRCS="$sources"

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless every check completes
    addi x10, x0, 0         # wrong-path markers
    addi x11, x0, 0

target_addr:
    auipc x7, %pcrel_hi(landing)
    addi  x7, x7, %pcrel_lo(target_addr)
    addi  x7, x7, 1         # odd target: bit 0 must be ignored
    jalr  x0, 0(x7)
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

landing:
    auipc x6, 0             # PC we actually landed on
    addi  x8, x7, -1        # expected: the even label address
    bne   x6, x8, fail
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
