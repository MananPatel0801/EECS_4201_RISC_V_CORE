/*
 * Module: btb
 *
 * Description: Branch target buffer for the Stage 4 branch predictor.
 * Direct-mapped: each PC maps to exactly one entry, and a new entry simply
 * overwrites whatever was there. Each entry holds a valid bit, a partial tag,
 * the target address and the kind of control-flow instruction (bp_pkg).
 *
 * Inputs:
 * 1) clk, rst        -- active-high synchronous reset clears every valid bit
 * 2) lookup_pc_i     -- IF: PC being fetched
 * 3) upd_valid_i     -- EX: a real branch/jump resolved TAKEN (write it)
 * 4) upd_pc_i        -- EX: its PC
 * 5) upd_target_i    -- EX: its actual target
 * 6) upd_kind_i      -- EX: its kind (BR_COND / BR_JAL / BR_JALR / BR_RET)
 * Outputs:
 * 1) hit_o           -- IF: entry is valid and its tag matches lookup_pc_i
 * 2) target_o        -- IF: stored target (only meaningful when hit_o)
 * 3) kind_o          -- IF: stored kind   (only meaningful when hit_o)
 *
 * Timing: the lookup is combinational, in the same cycle as fetch. Writes
 * happen on the rising edge, so a lookup of an entry being written in the
 * same cycle sees the old contents (bp_pkg read-old-value rule).
 *
 * Address split (instructions are 4-byte aligned, so PC[1:0] is ignored):
 *   index = pc[IDX_W+1 : 2]
 *   tag   = pc[IDX_W+TAG_W+1 : IDX_W+2]
 * The tag is partial, so two PCs that share index and tag bits alias. That
 * only costs a mispredict: execute checks every prediction.
 */
`include "bp_pkg.sv"

module btb
    import bp_pkg::*;
#(
    parameter int unsigned ENTRIES = bp_pkg::BTB_ENTRIES,  // power of two
    parameter int unsigned TAG_W   = bp_pkg::BTB_TAG_BITS  // at least 1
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

    // A 1-entry table has no index bits; keep the index 1 bit wide and tie it
    // to 0 so the arrays and slices stay legal.
    localparam int unsigned IDX_W   = (ENTRIES > 1) ? $clog2(ENTRIES) : 0;
    localparam int unsigned IDX_W_S = (IDX_W > 0) ? IDX_W : 1;

    // ---------- Storage ---------- //
    // Targets are word-aligned, so only bits [31:2] are stored.
    logic              valid_q  [ENTRIES];
    logic [TAG_W-1:0]  tag_q    [ENTRIES];
    logic [31:2]       target_q [ENTRIES];
    br_kind_e          kind_q   [ENTRIES];

    // ---------- Index / tag split ---------- //
    logic [IDX_W_S-1:0] lookup_idx, upd_idx;
    logic [TAG_W-1:0]   lookup_tag, upd_tag;

    generate
        if (IDX_W == 0) begin : g_single_entry
            assign lookup_idx = '0;
            assign upd_idx    = '0;
        end else begin : g_indexed
            assign lookup_idx = lookup_pc_i[IDX_W+1:2];
            assign upd_idx    = upd_pc_i[IDX_W+1:2];
        end
    endgenerate

    assign lookup_tag = lookup_pc_i[IDX_W+TAG_W+1:IDX_W+2];
    assign upd_tag    = upd_pc_i[IDX_W+TAG_W+1:IDX_W+2];

    // ---------- Lookup (IF, combinational) ---------- //
    always_comb begin : lookup
        hit_o    = valid_q[lookup_idx] && (tag_q[lookup_idx] == lookup_tag);
        target_o = {target_q[lookup_idx], 2'b00};
        kind_o   = kind_q[lookup_idx];
    end

    // ---------- Update (EX, clocked) ---------- //
    // Reset only needs to clear the valid bits; tag/target/kind of an invalid
    // entry are never used.
    always_ff @(posedge clk) begin : btb_update
        if (rst) begin
            for (int i = 0; i < ENTRIES; i++)
                valid_q[i] <= 1'b0;
        end
        else if (upd_valid_i) begin
            valid_q[upd_idx]  <= 1'b1;
            tag_q[upd_idx]    <= upd_tag;
            target_q[upd_idx] <= upd_target_i[31:2];
            kind_q[upd_idx]   <= upd_kind_i;
        end
    end

    // ---------- Parameter checks ---------- //
    generate
        if ((ENTRIES & (ENTRIES - 1)) != 0) begin : g_bad_entries
            $error("btb: ENTRIES (%0d) must be a power of two", ENTRIES);
        end
        if (TAG_W < 1) begin : g_bad_tag_w
            $error("btb: TAG_W must be at least 1");
        end
        if (IDX_W + TAG_W + 2 > 32) begin : g_too_wide
            $error("btb: IDX_W + TAG_W + 2 (%0d) exceeds 32 PC bits", IDX_W + TAG_W + 2);
        end
    endgenerate

`ifndef SYNTHESIS
    // An update with unknown bits would write garbage into the table.
    always @(posedge clk) begin : chk_upd_known
        if (!rst && upd_valid_i)
            assert (!$isunknown({upd_pc_i, upd_target_i, upd_kind_i}))
                else $error("btb: update with unknown pc/target/kind");
    end
`endif

endmodule : btb
