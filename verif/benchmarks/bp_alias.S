# Intentional aliasing example, NOT an assumption about the final team BHT.
# For 64 entries / 6 index bits, index = (PC >> 2) & 63 = PC[7:2].
# A at 0x01000040 and B at 0x01000140 both select index 16.
# A is always taken; B is always not taken. Shared updates are (T,N) x 128.
# The loop branch at 0x0100014c selects index 19, avoiding this collision.
# Address padding is skipped rather than executed on every iteration.
.option norvc
.section .text
.globl _start

_start:
    li x1, 0                 # fail unless all checks complete
    li x2, 0                 # completed iterations
    li x3, 128
    li x5, 0                 # A taken-path count
    li x6, 0                 # B not-taken-path count
    li x7, 0                 # unexpected A fall-through count
    jal x0, alias_a

.org 0x40
alias_a:
    beq x2, x2, a_taken      # 0x01000040: T on all 128 executions
    addi x7, x7, 1          # must never retire
a_taken:
    addi x5, x5, 1
    jal x0, alias_b

.org 0x140
alias_b:
    bne x2, x2, fail         # 0x01000140: N on all 128 executions
    addi x6, x6, 1
    addi x2, x2, 1
    blt x2, x3, alias_a      # loop control: 127 T, then N

    bne x2, x3, fail
    bne x5, x3, fail
    bne x6, x3, fail
    bne x7, x0, fail
    # TB watches fetch: keep ECALL beyond speculative branch paths.
    .rept 4
    nop
    .endr
pass:
    li x1, 1
    ecall
    # Protect the testbench's five-cycle delayed ECALL pass check.
    .rept 8
    nop
    .endr
fail:
    li x1, 0
    ecall
    .rept 8
    nop
    .endr
    jal x0, fail
