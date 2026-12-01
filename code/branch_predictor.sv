/*
 * Module: branch_predictor
 *
 * Description: Top of the Stage 4 branch predictor. Looks up the PC being
 * fetched in the BHT, BTB and RAS, combines their outputs into one
 * prediction for fetch, and routes the outcome resolved in EX back into
 * the tables. All three tables are the real modules (bht.sv, btb.sv,
 * ras.sv); the stubs in bp_stubs.sv are no longer instantiated.
 *
 * Inputs:
 * 1) clk, rst      -- active-high synchronous reset
 * 2) f_pc_i        -- IF: PC being fetched this cycle
 * 3) x_upd_i       -- EX: resolved outcome of the control-flow instruction
 *                     in EX (x_upd_i.valid is low for bubbles and for
 *                     every non-control-flow instruction)
 * Outputs:
 * 1) f_pred_o      -- IF: prediction for f_pc_i (taken, target, BTB hit)
 *
 * Timing: the lookup is combinational, in the same cycle as fetch. Table
 * updates happen on the rising clock edge, and a lookup of an entry being
 * updated in the same cycle sees the old value (bp_pkg read-old rule).
 *
 * Direction for conditional branches comes from the BHT, or from gshare
 * when bp_pkg::USE_GSHARE = 1 (-DBP_USE_GSHARE=1). gshare is only built
 * when it is selected; the BHT is always built.
 *
 * Prediction rule (from bp_pkg):
 *   BTB miss                    -> not taken, fetch goes to PC + 4
 *   BTB hit, BR_COND            -> taken = BHT/gshare counter MSB, target = BTB
 *   BTB hit, BR_JAL / BR_JALR   -> taken, target = BTB
 *   BTB hit, BR_RET, RAS valid  -> taken, target = RAS top
 *   BTB hit, BR_RET, RAS empty  -> taken, target = BTB (the last return
 *                                  address this return used; the contract
 *                                  leaves this case open)
 * With BP_EN = 0 every prediction is "not taken", which is the Stage 2
 * baseline.
 */
`include "bp_pkg.sv"

module branch_predictor
    import bp_pkg::*;
(
    input  logic        clk,
    input  logic        rst,
    input  logic [31:0] f_pc_i,
    output bp_pred_t    f_pred_o,
    input  bp_update_t  x_upd_i
);

    // ---------- Table outputs (IF) ---------- //
    logic        bht_taken;
    logic        gsh_taken;
    ghr_t        gsh_ghr;     // history gshare used for this lookup
    logic        dir_taken;   // direction from whichever predictor is selected
    logic        btb_hit;
    logic [31:0] btb_target;
    br_kind_e    btb_kind;
    logic        ras_valid;
    logic [31:0] ras_top;

    // ---------- Table updates (EX) ---------- //
    // Only conditional branches train the direction counters.
    logic bht_upd_valid;
    assign bht_upd_valid = x_upd_i.valid && (x_upd_i.kind == BR_COND);

    // Only taken instructions are written to the BTB: a not-taken branch
    // already falls through to PC + 4 on a miss, so storing it gains nothing.
    logic btb_upd_valid;
    assign btb_upd_valid = x_upd_i.valid && x_upd_i.taken;

    // A call pushes its return address and a return pops it. A JALR whose
    // rd and rs1 are different link registers (jalr x1, 0(x5) or
    // jalr x5, 0(x1)) is both: BR_RET with is_call set. ras handles push and
    // pop in the same cycle as pop-then-push, which replaces the top.
    logic        ras_push, ras_pop;
    logic [31:0] ras_push_addr;
    assign ras_push      = x_upd_i.valid && x_upd_i.is_call;
    assign ras_pop       = x_upd_i.valid && (x_upd_i.kind == BR_RET);
    assign ras_push_addr = x_upd_i.pc + 32'd4;

    // ---------- Tables ---------- //
    bht #(
        .ENTRIES(BHT_ENTRIES)
    ) bht1 (
        .clk          (clk),
        .rst          (rst),
        .lookup_pc_i  (f_pc_i),
        .pred_taken_o (bht_taken),
        .upd_valid_i  (bht_upd_valid),
        .upd_pc_i     (x_upd_i.pc),
        .upd_taken_i  (x_upd_i.taken)
    );

    // gshare is only built when it predicts (USE_GSHARE = 1). Its history
    // length is checked against the table size only then, so BHT-only builds
    // can use any BHT_ENTRIES. It trains on the same resolved conditional
    // branches as the BHT. upd_ghr_i is the history this branch was looked up
    // with, carried down the pipeline in bp_pred_t.ghr and sent back in
    // bp_update_t.ghr.
    generate
        if (USE_GSHARE) begin : g_gshare
            gshare #(
                .ENTRIES(BHT_ENTRIES),
                .HIST   (GHR_BITS)
            ) gshare1 (
                .clk          (clk),
                .rst          (rst),
                .lookup_pc_i  (f_pc_i),
                .pred_taken_o (gsh_taken),
                .ghr_o        (gsh_ghr),
                .upd_valid_i  (bht_upd_valid),
                .upd_pc_i     (x_upd_i.pc),
                .upd_taken_i  (x_upd_i.taken),
                .upd_ghr_i    (x_upd_i.ghr)
            );
        end else begin : g_no_gshare
            assign gsh_taken = 1'b0;
            assign gsh_ghr   = '0;
        end
    endgenerate

    // Direction predictor for conditional branches: the BHT (bimodal) by
    // default, gshare with USE_GSHARE = 1.
    assign dir_taken = USE_GSHARE ? gsh_taken : bht_taken;

    btb #(
        .ENTRIES(BTB_ENTRIES),
        .TAG_W  (BTB_TAG_BITS)
    ) btb1 (
        .clk          (clk),
        .rst          (rst),
        .lookup_pc_i  (f_pc_i),
        .hit_o        (btb_hit),
        .target_o     (btb_target),
        .kind_o       (btb_kind),
        .upd_valid_i  (btb_upd_valid),
        .upd_pc_i     (x_upd_i.pc),
        .upd_target_i (x_upd_i.target),
        .upd_kind_i   (x_upd_i.kind)
    );

    ras #(
        .DEPTH(RAS_DEPTH)
    ) ras1 (
        .clk          (clk),
        .rst          (rst),
        .valid_o      (ras_valid),
        .top_o        (ras_top),
        .push_i       (ras_push),
        .push_addr_i  (ras_push_addr),
        .pop_i        (ras_pop)
    );

    // ---------- Combine into one prediction (IF) ---------- //
    always_comb begin : predict
        // Default: not taken, fetch falls through to PC + 4.
        f_pred_o     = '0;
        f_pred_o.ghr = gsh_ghr;   // carried to EX so gshare trains this index
        if (BP_EN && btb_hit) begin
            f_pred_o.hit = 1'b1;
            unique case (btb_kind)
                BR_COND: begin
                    f_pred_o.taken  = dir_taken;
                    f_pred_o.target = btb_target;
                end
                BR_JAL, BR_JALR: begin
                    f_pred_o.taken  = 1'b1;
                    f_pred_o.target = btb_target;
                end
                BR_RET: begin
                    f_pred_o.taken  = 1'b1;
                    f_pred_o.target = ras_valid ? ras_top : btb_target;
                end
            endcase
        end
    end

`ifndef SYNTHESIS
    // Every instruction is 4-byte aligned, so a predicted target that is not
    // means a table stored or returned a corrupted address.
    always @(posedge clk) begin : chk_pred_target_aligned
        if (!rst)
            assert (!(f_pred_o.taken && (f_pred_o.target[1:0] != 2'b00)))
                else $error("branch_predictor: misaligned predicted target %h", f_pred_o.target);
    end

    // Only JAL/JALR can be calls. A call is BR_JAL, BR_JALR (plain push) or
    // BR_RET (pop then push, rd and rs1 different link registers). A
    // conditional branch marked as a call would push a bogus return address.
    always @(posedge clk) begin : chk_call_kind
        if (!rst)
            assert (!(x_upd_i.valid && x_upd_i.is_call &&
                      !(x_upd_i.kind inside {BR_JAL, BR_JALR, BR_RET})))
                else $error("branch_predictor: call of kind %s (only JAL/JALR can call)",
                            x_upd_i.kind.name());
    end
`endif

endmodule : branch_predictor
