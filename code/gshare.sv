/*
 * Module: gshare
 *
 * Description: Gshare direction predictor for the Stage 4 branch predictor.
 * A table of 2-bit saturating counters (same as the BHT) indexed by
 * PC XOR global history, so one branch gets a different counter for each
 * recent pattern of taken/not-taken outcomes. That lets it learn patterns a
 * plain BHT cannot, e.g. a branch that alternates T, N, T, N.
 *
 * Inputs:
 * 1) clk, rst        -- active-high synchronous reset
 * 2) lookup_pc_i     -- IF: PC being fetched
 * 3) upd_valid_i     -- EX: a real conditional branch resolved
 * 4) upd_pc_i        -- EX: its PC
 * 5) upd_taken_i     -- EX: its actual outcome (1 = taken)
 * 6) upd_ghr_i       -- EX: the history it was looked up with (from ghr_o)
 * Outputs:
 * 1) pred_taken_o    -- IF: MSB of the selected counter
 * 2) ghr_o           -- IF: history used for this lookup; travels down the
 *                       pipeline in bp_pred_t.ghr and comes back as upd_ghr_i
 *
 * Index: pc[IDX_W+1:2] XOR history (history zero-extended to IDX_W bits).
 *
 * History (GHR): bit 0 is the most recent outcome. It is updated in EX, when
 * a branch resolves, not speculatively in IF. Only real branches reach EX
 * (wrong-path ones are flushed first), so the GHR never needs repairing
 * after a mispredict. The price: a lookup does not yet see the 1-2 older
 * branches still in flight. That is fine as long as the update trains the
 * same counter the lookup read, which is why the lookup history is carried
 * along and used for the update index instead of the current GHR.
 *
 * Timing: lookup is combinational; counters and GHR update on the rising
 * edge, so a same-cycle lookup sees old values (bp_pkg read-old rule).
 * HIST = 0 makes this an ordinary BHT (index = PC bits only).
 */
 `include "bp_pkg.sv"

module gshare
    import bp_pkg::*;
#(
    parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES,  // power of two
    parameter int unsigned HIST    = bp_pkg::GHR_BITS      // 0 .. log2(ENTRIES)
)(
    input  logic                              clk,
    input  logic                              rst,
    input  logic [31:0]                       lookup_pc_i,
    output logic                              pred_taken_o,
    output logic [((HIST > 0) ? HIST : 1)-1:0] ghr_o,
    input  logic                              upd_valid_i,
    input  logic [31:0]                       upd_pc_i,
    input  logic                              upd_taken_i,
    input  logic [((HIST > 0) ? HIST : 1)-1:0] upd_ghr_i
);

    localparam int unsigned IDX_W   = (ENTRIES > 1) ? $clog2(ENTRIES) : 0;
    localparam int unsigned IDX_W_S = (IDX_W > 0) ? IDX_W : 1;
    localparam int unsigned HW      = (HIST > 0) ? HIST : 1;

    // ---------- Storage ---------- //
    ctr_t           counters [ENTRIES];
    logic [HW-1:0]  ghr_q;

    // ---------- Index = PC bits XOR history ---------- //
    logic [IDX_W_S-1:0] lookup_idx, upd_idx;

    generate
        if (IDX_W == 0) begin : g_single_entry
            assign lookup_idx = '0;
            assign upd_idx    = '0;
        end else if (HIST == 0) begin : g_no_history
            assign lookup_idx = lookup_pc_i[IDX_W+1:2];
            assign upd_idx    = upd_pc_i[IDX_W+1:2];
        end else begin : g_hashed
            assign lookup_idx = lookup_pc_i[IDX_W+1:2] ^ IDX_W_S'(ghr_q);
            assign upd_idx    = upd_pc_i[IDX_W+1:2]    ^ IDX_W_S'(upd_ghr_i);
        end
    endgenerate

    // ---------- Lookup (IF, combinational) ---------- //
    assign pred_taken_o = counters[lookup_idx][CTR_W-1];
    assign ghr_o        = (HIST > 0) ? ghr_q : '0;

    // ---------- Update (EX, clocked) ---------- //
    always_ff @(posedge clk) begin : gshare_update
        if (rst) begin
            for (int i = 0; i < ENTRIES; i++)
                counters[i] <= CTR_RESET;
            ghr_q <= '0;
        end
        else if (upd_valid_i) begin
            // Train the counter the lookup read (index from upd_ghr_i).
            if (upd_taken_i) begin
                if (counters[upd_idx] != CTR_MAX)
                    counters[upd_idx] <= counters[upd_idx] + ctr_t'(1);
            end
            else begin
                if (counters[upd_idx] != CTR_MIN)
                    counters[upd_idx] <= counters[upd_idx] - ctr_t'(1);
            end
            // Shift the real outcome into the history: append it as the new
            // bit 0 and let the cast drop the oldest bit off the top.
            ghr_q <= HW'({ghr_q, upd_taken_i});
        end
    end

    // ---------- Parameter checks ---------- //
    generate
        if ((ENTRIES & (ENTRIES - 1)) != 0) begin : g_bad_entries
            $error("gshare: ENTRIES (%0d) must be a power of two", ENTRIES);
        end
        if (HIST > IDX_W) begin : g_hist_too_long
            $error("gshare: HIST (%0d) must be at most log2(ENTRIES) (%0d)", HIST, IDX_W);
        end
    endgenerate

`ifndef SYNTHESIS
    // An update with unknown bits would corrupt a counter or the history.
    always_ff @(posedge clk) begin : chk_upd_known
        if (!rst && upd_valid_i)
            assert (!$isunknown({upd_pc_i, upd_taken_i, upd_ghr_i}))
                else $error("gshare: update with unknown pc/outcome/history");
    end
`endif

endmodule : gshare
