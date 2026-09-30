/*
 * Module: stall_flush_logic
 *
 * Description: Stall and flush logic
 *
 * Inputs:
 * 1) hazard_i
 * 2) br_jump_i
 * Outputs:
 * 1) pc_en_o -- Signal to determine whether to stall fetch
 * 2) stall_o -- Signal to determine whether to stall pipeline
 * 3) flush_o -- Signal to determine whether to flush pipeline
 */


// Stall Logic Module
module stall_flush_logic (
   input logic hazard_i,
   input logic br_jump_i,
   output logic pc_en_o,
   output logic stall_o,
   output logic flush_o
);
    // A resolved branch/jump always flushes the two younger instructions
    // that were fetched speculatively before it resolved in execute.
    assign flush_o = br_jump_i;

    // A data hazard (load-use or writeback/decode same-cycle) only needs to
    // stall when we are not already flushing; the flush already discards
    // the instruction that would otherwise need to stall.
    assign stall_o = hazard_i && !br_jump_i;

    // Freeze fetch's PC register only while stalling. On a flush the PC
    // still needs to load the resolved branch/jump target this same cycle.
    assign pc_en_o = !stall_o;
endmodule: stall_flush_logic
