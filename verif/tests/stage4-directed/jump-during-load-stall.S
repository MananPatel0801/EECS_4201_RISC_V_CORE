# A predicted-taken JAL is in fetch while decode stalls on a load-use hazard.
# lw x9 is in EX and add x10, x10, x9 is in decode, so hazard_unit stalls;
# the JAL right behind them is in fetch during that stall. From the second
# pass on, the JAL hits in the BTB and fetch predicts it taken while the
# stall holds F/D. The stall must not lose the JAL, skip its target, or let
# a fall-through instruction retire, and the add must see the loaded 7.
# Expected: x10 = 28 (4 passes x 7), x12 = 0 (wrong-path marker).
# Scratch byte offset 2044 is outside this program's instruction image.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in jump-during-load-stall.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=jump-during-load-stall

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x8, x0, 7          # value to load; settle before the store
    addi x1, x0, 0          # fail unless every check completes
    addi x10, x0, 0         # sum of loaded values
    addi x12, x0, 0         # wrong-path marker
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations
    sw   x8, 2044(x0)

loop:
    lw   x9, 2044(x0)
    add  x10, x10, x9       # adjacent consumer: load-use stall
    jal  x0, skip           # in fetch during the stall
    addi x12, x12, 1        # fall-through: must not retire
    addi x12, x12, 1

skip:
    addi x3, x3, 1
    blt  x3, x4, loop

    addi x13, x0, 28
    bne  x10, x13, fail     # every add saw the loaded value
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
