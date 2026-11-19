# One leaf function called from four call sites, plus a two-level call chain
# (outer -> inner) called from two sites, in a 50-iteration loop.
# A return's target is the call site it came from. The leaf's return goes
# to a different site on every call and outer's return alternates between
# two sites, so a BTB, which remembers only the last target, mispredicts
# those returns; a return-address stack predicts them. inner is only called
# from outer, so its return is the one the BTB already gets right.
# Per iteration: 4 leaf calls, 2 outer calls, 2 inner calls.
# Every function runs at least two instructions before its return, so the
# return is fetched after the call has updated the RAS in execute.
.section .text
.globl _start

_start:
    li x2, 0          # avoids the TB's stack-end check on ret
    li x3, 0          # completed iterations
    li x4, 50         # iteration count
    li x6, 0          # leaf calls
    li x7, 0          # inner calls
    li x8, 0          # outer calls

loop:
    jal x1, leaf      # site 1
    jal x1, leaf      # site 2
    jal x1, outer     # chain site A
    jal x1, leaf      # site 3
    jal x1, outer     # chain site B
    jal x1, leaf      # site 4
    addi x3, x3, 1
    blt x3, x4, loop

    li x9, 200
    bne x6, x9, fail
    li x9, 100
    bne x7, x9, fail
    bne x8, x9, fail
    bne x3, x4, fail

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
    .rept 4
    nop
    .endr
    # Padding: keeps the functions' calls and returns out of the BTB entries
    # the loop's calls use (32 entries, so PCs 128 bytes apart collide).
    .rept 12
    nop
    .endr

leaf:
    addi x6, x6, 1
    addi x20, x20, 3
    jalr x0, 0(x1)    # return to one of four call sites

outer:
    addi x21, x1, 0   # keep the return address across the inner call
    addi x8, x8, 1
    jal x1, inner
    addi x22, x22, 5
    addi x1, x21, 0
    jalr x0, 0(x1)    # return to one of two call sites

inner:
    addi x7, x7, 1
    addi x23, x23, 7
    jalr x0, 0(x1)    # return to outer (single site)
