# Four outer iterations, each containing eight inner iterations.
# Two backward branch PCs repeatedly learn taken, then encounter loop exits.
.section .text
.globl _start

_start:
    li x2, 0          # completed outer iterations
    li x3, 4          # outer limit
    li x5, 8          # inner limit
    li x6, 0          # total inner iterations

outer:
    li x4, 0          # reset inner counter
inner:
    addi x6, x6, 1
    addi x4, x4, 1
    blt x4, x5, inner
    addi x2, x2, 1
    blt x2, x3, outer

    li x7, 32
    bne x6, x7, fail
    bne x2, x3, fail
    bne x4, x5, fail

pass:
    li x1, 1
    ecall
    # Keep the fail ECALL outside the testbench's five-cycle check window.
    .rept 4
    nop
    .endr

fail:
    li x1, 0
    ecall
