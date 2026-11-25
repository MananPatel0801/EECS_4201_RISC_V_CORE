/*
 * Modules: bht_stub, btb_stub, ras_stub
 *
 * Description: Placeholder predictor tables for stub-first integration
 * (playbook section 4, step B). Each stub has exactly the ports agreed in
 * bp_pkg, so swapping in the real table is a one-word change in
 * branch_predictor.sv (bht_stub -> bht, btb_stub -> btb, ras_stub -> ras).
 *
 * The outputs are constant and chosen so the core behaves exactly like the
 * Stage 2 baseline:
 *   bht_stub - always predicts not taken
 *   btb_stub - always misses, so fetch always goes to PC + 4
 *   ras_stub - always empty
 *
 * Inputs are accepted but ignored. These modules hold no state, so the
 * clock and reset are unused as well.
 *
 * Delete each stub once its real table has been swapped in.
 */

`include "bp_pkg.sv"

/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */

module bht_stub #(
    parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES
)(
    input  logic        clk,
    input  logic        rst,
    input  logic [31:0] lookup_pc_i,
    output logic        pred_taken_o,
    input  logic        upd_valid_i,
    input  logic [31:0] upd_pc_i,
    input  logic        upd_taken_i
);
    assign pred_taken_o = 1'b0;
endmodule : bht_stub

module btb_stub
    import bp_pkg::*;
#(
    parameter int unsigned ENTRIES = bp_pkg::BTB_ENTRIES,
    parameter int unsigned TAG_W   = bp_pkg::BTB_TAG_BITS
)(
    input  logic        clk,
    input  logic        rst,
    input  logic [31:0] lookup_pc_i,
    output logic        hit_o,
    output logic [31:0] target_o,
    output br_kind_e    kind_o,
    input  logic        upd_valid_i,
    input  logic [31:0] upd_pc_i,
    input  logic [31:0] upd_target_i,
    input  br_kind_e    upd_kind_i
);
    assign hit_o    = 1'b0;
    assign target_o = '0;
    assign kind_o   = BR_COND;
endmodule : btb_stub

module ras_stub #(
    parameter int unsigned DEPTH = bp_pkg::RAS_DEPTH
)(
    input  logic        clk,
    input  logic        rst,
    output logic        valid_o,
    output logic [31:0] top_o,
    input  logic        push_i,
    input  logic [31:0] push_addr_i,
    input  logic        pop_i
);
    assign valid_o = 1'b0;
    assign top_o   = '0;
endmodule : ras_stub

/* verilator lint_on UNUSEDPARAM */
/* verilator lint_on UNUSEDSIGNAL */
