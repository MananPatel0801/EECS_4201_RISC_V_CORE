# A non-branch whose PC aliases a taken jump in the BTB.
# far_jump sits exactly 0x8000 bytes after alias, so the two PCs share the
# BTB index (pc[6:2]) and the partial tag (pc[14:7]); they differ only in
# pc[15], which the BTB does not store. far_jump runs once and writes the
# entry (BR_JALR, target b_target). After that, every fetch of alias (a
# plain addi) hits that entry and is predicted taken to b_target. Execute
# sees a non-branch that was predicted taken, redirects to alias + 4 and
# squashes the two instructions fetched from b_target. A non-branch never
# updates the BTB, so the false entry stays and the alias hits on all four
# passes.
# Expected: alias runs 4 times (x9 = 4), and b_target's two instructions
# retire only once, from the real jump (x5 = 1, x8 = 1).
#
# main_memory loads at most 1000 words from the .x file, so far_jump cannot
# be part of the image. The program copies it there instead: instruction
# and data share one array, and data address A is instruction PC
# 0x01000000 + A, so %lo(label) is a label's data address (the image is
# under 2 KB). The copied jalr uses an absolute base register (x20 =
# 0x01000000), so its encoding does not depend on where it lands.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in btb-alias-nonbranch.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=btb-alias-nonbranch

    .option norvc
    .option norelax
    .section .text
    .balign 4
    .globl _start

_start:
    addi x1, x0, 0          # fail unless every check completes
    addi x5, x0, 0          # b_target arrivals (first instruction)
    addi x8, x0, 0          # b_target arrivals (second instruction)
    addi x9, x0, 0          # alias executions
    addi x3, x0, 0          # loop counter
    addi x4, x0, 4          # iterations
    lui  x20, 0x01000       # base of the image, used by far_jump
    lui  x21, 0x8           # data address 0x8000 = PC 0x01008000
    lw   x7, %lo(far_template)(x0)
    sw   x7, %lo(alias)(x21)  # far_jump = alias + 0x8000
    lui  x22, 0x01008
    addi x0, x0, 0          # let the store land before far_jump is fetched
    jalr x0, %lo(alias)(x22)  # go to far_jump: trains the BTB entry

b_target:
    addi x5, x5, 1          # real path once; wrong path after each false hit
    addi x8, x8, 1

loop:
alias:
    addi x9, x9, 1          # non-branch, same BTB index and tag as far_jump
    addi x3, x3, 1
    blt  x3, x4, loop

    addi x11, x0, 4
    bne  x9, x11, fail      # alias must run exactly four times
    addi x11, x0, 1
    bne  x5, x11, fail      # b_target must retire only from the real jump
    bne  x8, x11, fail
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

    # Never executed here: copied to alias + 0x8000 at run time.
far_template:
    jalr x0, %lo(b_target)(x20)
