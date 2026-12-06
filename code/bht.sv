/*
 * Two-bit saturating branch history table; interface defined in bp_pkg.
 * Combinational lookup, synchronous active-high reset and updates.
 */
`include "bp_pkg.sv"

module bht #(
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
    import bp_pkg::*;

    localparam int unsigned IDX_W = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;
    ctr_t counters [ENTRIES];
    logic [IDX_W-1:0] lookup_idx, upd_idx;

    // Fetch and EX each index by the low bits of their word PC. The table is
    // untagged, so PCs with the same index share a counter.
    generate
        if (ENTRIES == 1) begin : g_single_entry
            // A one-entry table needs no PC bits for either index.
            assign lookup_idx = '0;
            assign upd_idx = '0;
        end else begin : g_indexed
            assign lookup_idx = lookup_pc_i[IDX_W+1:2];
            assign upd_idx = upd_pc_i[IDX_W+1:2];
        end
    endgenerate

    // The counter MSB gives the combinational prediction. If IF samples the
    // entry on the edge that EX trains it, IF sees the pre-update value.
    assign pred_taken_o = counters[lookup_idx][CTR_W-1];

    always_ff @(posedge clk) begin
        if (rst) begin
            // Synchronous reset sets every counter to weakly not taken (01).
            for (int i = 0; i < ENTRIES; i++)
                counters[i] <= CTR_RESET;
        end else if (upd_valid_i) begin
            // Taken moves toward 11 and not taken toward 00. The endpoint
            // checks prevent wraparound and preserve the strongest states.
            if (upd_taken_i) begin
                if (counters[upd_idx] != CTR_MAX)
                    counters[upd_idx] <= counters[upd_idx] + ctr_t'(1);
            end else begin
                if (counters[upd_idx] != CTR_MIN)
                    counters[upd_idx] <= counters[upd_idx] - ctr_t'(1);
            end
        end
    end
endmodule : bht
