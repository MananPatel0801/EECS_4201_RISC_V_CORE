# One fixed conditional branch alternates T,N for 128 iterations.
# Each outcome has its own counter; the loop branch is separately biased taken.
.option norvc
.section .text
.globl _start

_start:
    li x1, 0                 # fail unless all checks complete
    li x2, 0                 # completed iterations
    li x3, 128               # 64 repetitions of T,N
    li x4, 0                 # toggles between zero and one
    li x5, 0                 # not-taken count
    li x6, 0                 # taken count

pattern:
    beq x4, x0, taken        # stressed PC: 0x01000018; T,N,T,N,...
    addi x5, x5, 1
    jal x0, next
taken:
    addi x6, x6, 1
next:
    xori x4, x4, 1
    addi x2, x2, 1
    blt x2, x3, pattern       # loop control: 127 taken, then not taken

    bne x2, x3, fail
    li x7, 64
    bne x5, x7, fail
    bne x6, x7, fail
    bne x4, x0, fail          # even iteration count restores the toggle
    # TB detects ECALL at fetch, so protect against speculative fetches.
    .rept 4
    nop
    .endr
pass:
    li x1, 1
    ecall
    # Keep failure code outside the TB's five-cycle delayed pass check.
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
