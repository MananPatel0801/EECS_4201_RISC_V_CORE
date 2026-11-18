# Recursion six levels deep, deeper than the default RAS_DEPTH of 4,
# repeated three times. rec(n) saves its return address and n on a memory
# stack (x8), calls rec(n - 1), then on the way back shifts n into x6 and
# returns through the reloaded x1. With a 4-entry RAS the two outermost
# returns have lost their entries, but every return must still land on the
# instruction after its own call. Expected per pass:
#   unwind levels 1, 2, 3, 4, 5, 6  ->  x6 = 0x123456, x8 back where it started
# Each return follows a load of x1, so it also covers a return that waits on
# a load-use stall. The two instructions after every return must never
# retire; they are only fetched on a mispredicted return.
#
# x2 is cleared first: it resets to the stack top, and top_tb ends any
# program that fetches jalr x0, 0(x1) while x2 still holds that value. The
# recursion stack uses x8 instead, well below the end of memory.
#
# Assemble/link at 0x01000000 using -march=rv32i -mabi=ilp32, --no-relax;
# objcopy .text to binary, then emit each four bytes as one little-endian
# eight-digit hex word per line in ras-deep-recursion.x.
# Run from the repository root:
# make -C verif sim TEST_DIR=stage4-directed TEST=ras-deep-recursion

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
    lui  x8, 0x010F0        # recursion stack pointer 0x010F0000
    addi x13, x8, 0         # its starting value, checked after each pass
    addi x3, x0, 0          # loop counter
    addi x4, x0, 3          # iterations
    lui  x7, 0x123          # expected sequence 0x123456
    addi x7, x7, 0x456

loop:
    addi  x6, x0, 0
    addi  x12, x0, 6        # recursion depth
    jal   x1, rec
    bne   x6, x7, fail
    bne   x8, x13, fail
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
    # Padding: keeps the recursive call out of the BTB entry main's call uses
    # (32 entries, so PCs 128 bytes apart collide).
    addi x0, x0, 0

rec:
    beq   x12, x0, rec_base
    addi  x8, x8, -8
    sw    x1, 0(x8)
    sw    x12, 4(x8)
    addi  x12, x12, -1
    jal   x1, rec
    lw    x12, 4(x8)
    slli  x6, x6, 4         # unwound one level: record n
    or    x6, x6, x12
    addi  x8, x8, 8
    lw    x1, -8(x8)
    jalr  x0, 0(x1)         # return one level up, stalls on the load
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire

rec_base:
    jalr  x0, 0(x1)         # deepest level: return straight away
    addi  x10, x0, 1        # wrong path: must not retire
    addi  x11, x0, 1        # wrong path: must not retire
