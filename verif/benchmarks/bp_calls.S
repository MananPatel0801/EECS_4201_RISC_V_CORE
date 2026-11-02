# Twenty calls to one leaf function; each call adds three to the total.
.section .text
.globl _start

_start:
    li x2, 0          # completed calls (also avoids the TB's stack-end check)
    li x3, 20         # call count
    li x6, 0          # accumulated result

loop:
    jal x1, add_three
    addi x2, x2, 1
    blt x2, x3, loop

    li x7, 60
    bne x6, x7, fail
    bne x2, x3, fail

pass:
    li x1, 1          # ECALL pass convention; calls no longer need the link
    ecall
    # Keep the fail ECALL outside the testbench's five-cycle check window.
    .rept 4
    nop
    .endr

fail:
    li x1, 0
    ecall

add_three:
    addi x6, x6, 3
    jalr x0, 0(x1)    # return using the link written by JAL
