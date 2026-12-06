# Start-up for the C benchmarks. Same pass convention as the bp_*.S programs:
# ecall with x1 = 1 on pass, 0 on fail.
.section .text._start
.globl _start
_start:
    # top_tb also ends a run on any fetched ret while sp holds its reset value,
    # so keep sp below that for the whole program.
    addi sp, sp, -16
    call main
    mv   x1, a0
    .rept 4
    nop
    .endr
    ecall
    # Let nothing real retire in the testbench's five-cycle check window.
    .rept 8
    nop
    .endr
