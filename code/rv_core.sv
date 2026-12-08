/*
 * Module: rv_core
 *
 * Description: Top level module for the 5-stage in-order pipelined RV32I
 * core (Stage 2). The five stages are Fetch (F), Decode (D), eXecute (X),
 * Memory (M) and Writeback (W). Pipeline registers between stages are
 * named after the two stages they sit between, e.g. f_d_* is the F/D
 * (IF/ID) register and its outputs feed the Decode stage.
 *
 * Hazards are handled by:
 * 1) hazard_unit: detects a load-use hazard, which stalls fetch/decode for
 *    one cycle. A writeback/decode same-cycle read needs no stall because
 *    the register file is write-first (WF_EN = 1); with WF_EN = 0 it stalls
 *    one cycle, as in Stage 2.
 * 2) forwarding_unit: forwards ALU/store-data results from the memory and
 *    writeback stages back into execute (and, for store data, into memory)
 *    so that most RAW hazards resolve without stalling.
 * 3) stall_flush_logic: turns the hazard signals and a mispredicted
 *    branch/jump into pc_en/stall/flush.
 *
 * Stage 4 adds a branch predictor (branch_predictor.sv). Fetch looks up the
 * PC it is fetching and, on a predicted-taken branch/jump, goes straight to
 * the predicted target instead of PC + 4. The prediction travels with the
 * instruction through F/D and D/X (the *_pred registers) so execute can
 * check it. Only a mispredict redirects fetch and flushes; a correct
 * prediction costs no cycles. With BP_EN = 0 every prediction is "not
 * taken", so every taken branch/jump mispredicts, which is exactly the
 * Stage 2 behaviour.
 *
 * Inputs:
 * 1) clk
 * 2) reset signal
 */

`include "constants.svh"
`include "bp_pkg.sv"

module rv_core
  import bp_pkg::*;
#(
  parameter int AWIDTH = 32,
  parameter int DWIDTH = 32
)(
  input logic clk,
  input logic reset,
  output logic busy
);

    // ---------- HAZARD / FORWARD / CONTROL SIGNALS ---------- //
    // hazard_unit and forwarding_unit are instantiated further down (after
    // the pipeline registers they read from are declared), but their
    // outputs are declared here since fetch/F-D/D-X below all consume them.
    // wb_data and x_m_wbval are likewise declared here even though they're
    // only driven near the writeback/memory stages further down, because
    // execute's forwarding mux (also below) needs them a few lines earlier
    // than they're otherwise declared.
    logic stall, flush, pc_en;
    logic x_mispredict;   // execute disagrees with the fetch prediction
    logic load_use;
    logic wb_d_stall;     // W->D same-cycle hazard stall, only without write-first (WF_EN = 0)
    logic mx_bypass_rs1, mx_bypass_rs2;
    logic wx_bypass_rs1, wx_bypass_rs2;
    logic wm_bypass;
    logic [DWIDTH-1:0] wb_data;
    logic [DWIDTH-1:0] x_m_wbval;

    // stall and flush logic instantiation
    stall_flush_logic stall_flush (
        .hazard_i(load_use || wb_d_stall),
        .br_jump_i(x_mispredict),
        .pc_en_o(pc_en),
        .stall_o(stall),
        .flush_o(flush)
    );

    // ---------- FETCH STAGE ----------- //
    // fetch signals
    logic [AWIDTH-1:0] pc;          // PC being fetched this cycle
    logic [AWIDTH-1:0] f_next_pc;   // fed to fetch1 (it adds +4 itself
                                    // when f_redirect is low)
    logic f_redirect;               // fetch1 loads f_next_pc as-is
    logic [DWIDTH-1:0] f_insn;
    bp_pred_t f_pred_raw;           // predictor output for pc (BTB/BHT/RAS)
    bp_pred_t f_pred;               // prediction fetch acts on (after pre-decode)
    logic [AWIDTH-1:0] x_target;    // resolved next PC, driven in execute

    // Branch predictor: looks up the PC being fetched. x_upd carries the
    // resolved outcome of the instruction in execute back to the tables.
    bp_update_t x_upd;

    branch_predictor bp1 (
        .clk      (clk),
        .rst      (reset),
        .f_pc_i   (pc),
        .f_pred_o (f_pred_raw),
        .x_upd_i  (x_upd)
    );

    // Pre-decode: the instruction memory read is combinational, so the
    // fetched instruction is known in the same cycle as the BTB lookup.
    // Only a branch, JAL or JALR may follow a prediction. Any other
    // instruction that hits the BTB (an alias) falls through to pc + 4
    // instead of jumping to another instruction's target. With
    // PREDECODE_EN = 0 fetch uses the predictor output unchanged.
    logic f_is_cf;
    assign f_is_cf = (f_insn[6:0] == `B_TYPE) ||
                     (f_insn[6:0] == `J_TYPE) ||
                     (f_insn[6:0] == `I_TYPE_JALR);

    always_comb begin : predecode
        f_pred = f_pred_raw;
        if (PREDECODE_EN && !f_is_cf) begin
            f_pred.taken = 1'b0;
            f_pred.hit   = 1'b0;
        end
    end

    // Next-PC select, in priority order:
    // 1) execute redirects (the instruction being fetched is on the wrong
    //    path, so its own prediction does not matter),
    // 2) fetch follows its own predicted-taken target,
    // 3) otherwise fall through to pc + 4 (fetch1 adds the 4).
    assign f_redirect = x_mispredict || f_pred.taken;
    assign f_next_pc  = x_mispredict  ? x_target :
                        f_pred.taken  ? f_pred.target : pc;

    // fetch instantiation
    fetch #(
        .AWIDTH(32),
        .DWIDTH(32),
        .BASEADDR(32'h01000000)
    ) fetch1 (
        .clk(clk),
        .rst(reset),
        .next_pc_i(f_next_pc),
        .pc_en_i(pc_en),
        .jump_branch_i(f_redirect),
        .pc_o(pc),
        .insn_o()
    );

    // ---------- F/D PIPELINE REGISTER ---------- //
    logic [AWIDTH-1:0] f_d_pc;
    logic [DWIDTH-1:0] f_d_insn;
    bp_pred_t f_d_pred;

    // On flush, squash the instruction fetched right after the
    // branch/jump into a bubble. While stalling, hold the current
    // instruction (and its prediction) so decode can be retried once the
    // hazard clears.
    always_ff @(posedge clk) begin : f_d_reg
        if (reset || flush) begin
            f_d_pc   <= '0;
            f_d_insn <= `NOP;
            f_d_pred <= '0;
        end
        else if (!stall) begin
            f_d_pc   <= pc;
            f_d_insn <= f_insn;
            f_d_pred <= f_pred;
        end
    end

    // ---------- DECODE STAGE ---------- //
    // decode signals
    logic [6:0] d_opcode;
    logic [4:0] d_rd;
    logic [4:0] d_rs1;
    logic [4:0] d_rs2;
    logic [6:0] d_funct7;
    logic [2:0] d_funct3;
    logic [DWIDTH-1:0] d_imm;
    logic [DWIDTH-1:0] d_insn;
    logic [AWIDTH-1:0] d_pc;

    assign d_insn = f_d_insn;
    assign d_pc = f_d_pc;

    // decode instantiation
    decode #(
        .AWIDTH(32),
        .DWIDTH(32)
    ) decode1 (
        .clk(clk),
        .rst(reset),
        .insn_i(d_insn),
        .pc_i(d_pc),
        .pc_o(),
        .insn_o(),
        .opcode_o(d_opcode),
        .rd_o(d_rd),
        .rs1_o(d_rs1),
        .rs2_o(d_rs2),
        .funct7_o(d_funct7),
        .funct3_o(d_funct3),
        .shamt_o(),
        .imm_o()
    );

    // immediate generator signals
    logic [DWIDTH - 1:0] igen_imm;
    assign d_imm = igen_imm;

    // immediate generator instantiation
    igen #(
        .DWIDTH(32)
    ) igen1 (
        .opcode_i(d_opcode),
        .insn_i(d_insn),
        .imm_o(igen_imm)
    );

    // ---------- CONTROL --------------- //
    // control signals
    wire c_pcsel;
    wire c_regwren;
    wire c_rs1sel;
    wire c_rs2sel;
    wire c_memren;
    wire c_memwren;
    wire [1:0] c_wbsel;
    wire [3:0] c_alusel;
    // control instantiation
    control #(
        .DWIDTH(32)
    ) control1 (
        .insn_i(d_insn),
        .opcode_i(d_opcode),
        .funct7_i(d_funct7),
        .funct3_i(d_funct3),
        .pcsel_o(c_pcsel),
        .immsel_o(),
        .regwren_o(c_regwren),
        .rs1sel_o(c_rs1sel),
        .rs2sel_o(c_rs2sel),
        .memren_o(c_memren),
        .memwren_o(c_memwren),
        .wbsel_o(c_wbsel),
        .alusel_o(c_alusel)
    );

    // register file read for this cycle's decode-stage instruction
    logic [DWIDTH - 1:0] r_rs1data, r_rs2data;

    // ---------- D/X PIPELINE REGISTER (data path) ---------- //
    logic [AWIDTH-1:0] d_x_pc;
    logic [DWIDTH-1:0] d_x_insn;
    logic [6:0] d_x_opcode;
    logic [4:0] d_x_rd, d_x_rs1, d_x_rs2;
    logic [6:0] d_x_funct7;
    logic [2:0] d_x_funct3;
    logic [DWIDTH-1:0] d_x_imm;
    logic [DWIDTH-1:0] d_x_rs1data, d_x_rs2data;
    bp_pred_t d_x_pred;

    // A load-use hazard stalls decode, and a flush
    // squashes the instruction decode just saw: either way, execute gets a
    // bubble next cycle instead of this cycle's decoded instruction.
    always_ff @(posedge clk) begin
        if (reset || flush || stall) begin
            d_x_pc      <= '0;
            d_x_insn    <= `NOP;
            d_x_opcode  <= '0;
            d_x_rd      <= '0;
            d_x_rs1     <= '0;
            d_x_rs2     <= '0;
            d_x_funct7  <= '0;
            d_x_funct3  <= '0;
            d_x_imm     <= '0;
            d_x_rs1data <= '0;
            d_x_rs2data <= '0;
            d_x_pred    <= '0;   // a bubble predicts nothing
        end
        else begin
            d_x_pc      <= d_pc;
            d_x_insn    <= d_insn;
            d_x_opcode  <= d_opcode;
            d_x_rd      <= d_rd;
            d_x_rs1     <= d_rs1;
            d_x_rs2     <= d_rs2;
            d_x_funct7  <= d_funct7;
            d_x_funct3  <= d_funct3;
            d_x_imm     <= d_imm;
            d_x_rs1data <= r_rs1data;
            d_x_rs2data <= r_rs2data;
            d_x_pred    <= f_d_pred;
        end
    end

    // ---------- D/X PIPELINE REGISTER (control path) ---------- //
    logic d_x_pcsel, d_x_rs1sel, d_x_rs2sel;
    logic d_x_regwren, d_x_memren, d_x_memwren;
    logic [1:0] d_x_wbsel;
    logic [3:0] d_x_alusel;

    always_ff @(posedge clk) begin
        if (reset || flush || stall) begin
            d_x_pcsel   <= 1'b0;
            d_x_rs1sel  <= 1'b0;
            d_x_rs2sel  <= 1'b0;
            d_x_regwren <= 1'b0;
            d_x_memren  <= 1'b0;
            d_x_memwren <= 1'b0;
            d_x_wbsel   <= '0;
            d_x_alusel  <= `ALU_NOP;
        end
        else begin
            d_x_pcsel   <= c_pcsel;
            d_x_rs1sel  <= c_rs1sel;
            d_x_rs2sel  <= c_rs2sel;
            d_x_regwren <= c_regwren;
            d_x_memren  <= c_memren;
            d_x_memwren <= c_memwren;
            d_x_wbsel   <= c_wbsel;
            d_x_alusel  <= c_alusel;
        end
    end

    // ---------- EXECUTE STAGE --------- //
    // execute signals
    logic [DWIDTH - 1:0] alu_A, alu_B, mux_B, e_res;
    logic e_brtaken;
    logic [DWIDTH-1:0] forwarded_rs1, forwarded_rs2;

    // Forward the freshest available copy of rs1/rs2: memory stage (most
    // recent) beats writeback beats the raw value read back in decode.
    // mx_bypass forwards x_m_wbval rather than the raw ALU result x_m_res:
    // for LUI/JAL/JALR the register actually gets the immediate/pc+4, not
    // res_o, so the forwarded copy has to agree with what writeback will
    // eventually commit.
    assign forwarded_rs1 = mx_bypass_rs1 ? x_m_wbval :
                            wx_bypass_rs1 ? wb_data : d_x_rs1data;
    assign forwarded_rs2 = mx_bypass_rs2 ? x_m_wbval :
                            wx_bypass_rs2 ? wb_data : d_x_rs2data;

    // rs1sel: 0 -> rs1 register data, 1 -> PC (JAL / AUIPC target math)
    assign alu_A = d_x_rs1sel ? d_x_pc : forwarded_rs1;
    // mux_B always carries the (forwarded) rs2 value: the ALU may or may
    // not use it (see rs2sel below), but the memory stage always needs it
    // as the store data for S-type instructions.
    assign mux_B = forwarded_rs2;
    // rs2sel: 0 -> rs2 register data, 1 -> immediate
    assign alu_B = d_x_rs2sel ? d_x_imm : mux_B;

    // Execute instantiation
    alu #(
      .DWIDTH(DWIDTH),
      .AWIDTH(AWIDTH)
    ) e_alu1 (
      .pc_i(d_x_pc),
      .rs1_i(alu_A),
      .rs2_i(alu_B),
      .funct3_i(d_x_funct3),
      .funct7_i(d_x_funct7),
      .opcode_i(d_x_opcode),
      .imm_i(d_x_imm),
      .alusel_i(d_x_alusel),
      .res_o(e_res),
      .brtaken_o(e_brtaken)
    );

    // ---------- BRANCH RESOLUTION / PREDICTION CHECK ---------- //
    // x_taken is asserted for unconditional jumps (JAL/JALR, via
    // d_x_pcsel) or a taken conditional branch (e_brtaken). When taken,
    // e_res (pc+imm for branches/JAL, rs1+imm for JALR) is the next PC.
    logic x_taken;
    assign x_taken = d_x_pcsel || e_brtaken;

    // Wrong direction, or right direction but wrong target. A bubble has
    // d_x_pred = '0 and x_taken = 0, so it can never mispredict. This also
    // catches a BTB alias that predicted taken on a non-branch.
    assign x_mispredict = (d_x_pred.taken != x_taken) ||
                          (x_taken && (d_x_pred.target != e_res));

    // Where fetch must go on a mispredict: the real target if taken, the
    // fall-through if fetch wrongly went to a predicted target.
    assign x_target = x_taken ? e_res : (d_x_pc + 32'd4);

    // Resolved outcome sent back to the predictor tables. Only real
    // control-flow instructions set valid: a bubble's opcode is 0, and
    // wrong-path instructions are flushed before they reach execute.
    always_comb begin : x_update
        x_upd        = '0;
        x_upd.pc     = d_x_pc;
        x_upd.taken  = x_taken;
        x_upd.target = e_res;
        unique case (d_x_opcode)
            `B_TYPE: begin
                x_upd.valid = 1'b1;
                x_upd.kind  = BR_COND;
            end
            `J_TYPE: begin
                x_upd.valid   = 1'b1;
                x_upd.kind    = BR_JAL;
                x_upd.is_call = is_link_reg(d_x_rd);
            end
            `I_TYPE_JALR: begin
                x_upd.valid   = 1'b1;
                // RISC-V return-address hint table (link = x1 or x5):
                //   rd link,     rs1 not link        -> push
                //   rd not link, rs1 link            -> pop
                //   rd link,     rs1 link, rd != rs1 -> pop, then push
                //   rd link,     rs1 link, rd == rs1 -> push
                //   neither link                     -> none
                // So it pops (BR_RET) whenever rs1 is a link register other
                // than rd, and pushes (is_call) whenever rd is a link register.
                x_upd.kind    = (is_link_reg(d_x_rs1) && (d_x_rd != d_x_rs1)) ?
                                BR_RET : BR_JALR;
                x_upd.is_call = is_link_reg(d_x_rd);
            end
            default: ;  // not a control-flow instruction: no update
        endcase
    end

`ifndef SYNTHESIS
    // With BP_EN = 0 the predictor must never predict taken, otherwise the
    // baseline comparison is not a baseline.
    always_ff @(posedge clk) begin : chk_bp_off_never_taken
        if (!reset && !BP_EN)
            assert (!f_pred.taken)
                else $error("rv_core: predicted taken with BP_EN = 0");
    end
`endif

    // Writeback-selected value, resolved one stage early so mx_bypass can
    // forward the value that will actually land in the register file for
    // wbsel choices other than WB_ALU (WB_MEM/load is never forwarded this
    // way: the load-use hazard always stalls that case instead).
    logic [DWIDTH-1:0] ex_wbval;
    assign ex_wbval = (d_x_wbsel == `WB_IMM) ? d_x_imm :
                       (d_x_wbsel == `WB_PC4) ? (d_x_pc + 32'd4) : e_res;

    // ---------- X/M PIPELINE REGISTER (data path) ---------- //
    logic [AWIDTH-1:0] x_m_pc;
    logic [DWIDTH-1:0] x_m_insn;
    logic [DWIDTH-1:0] x_m_res;
    logic [DWIDTH-1:0] x_m_rs2data;
    logic [4:0] x_m_rd, x_m_rs2;
    logic [2:0] x_m_funct3;
    logic [DWIDTH-1:0] x_m_imm;

    // A bubble in execute (regwren/memren/memwren all clear, rd/pc all
    // zero) flows straight through: nothing extra to squash here.
    always_ff @(posedge clk) begin
        if (reset) begin
            x_m_pc      <= '0;
            x_m_insn    <= `NOP;
            x_m_res     <= '0;
            x_m_wbval   <= '0;
            x_m_rs2data <= '0;
            x_m_rd      <= '0;
            x_m_rs2     <= '0;
            x_m_funct3  <= '0;
            x_m_imm     <= '0;
        end
        else begin
            x_m_pc      <= d_x_pc;
            x_m_insn    <= d_x_insn;
            x_m_res     <= e_res;
            x_m_wbval   <= ex_wbval;
            x_m_rs2data <= mux_B;
            x_m_rd      <= d_x_rd;
            x_m_rs2     <= d_x_rs2;
            x_m_funct3  <= d_x_funct3;
            x_m_imm     <= d_x_imm;
        end
    end

    // ---------- X/M PIPELINE REGISTER (control path) ---------- //
    logic x_m_regwren, x_m_memren, x_m_memwren;
    logic [1:0] x_m_wbsel;

    always_ff @(posedge clk) begin
        if (reset) begin
            x_m_regwren <= 1'b0;
            x_m_memren  <= 1'b0;
            x_m_memwren <= 1'b0;
            x_m_wbsel   <= '0;
        end
        else begin
            x_m_regwren <= d_x_regwren;
            x_m_memren  <= d_x_memren;
            x_m_memwren <= d_x_memwren;
            x_m_wbsel   <= d_x_wbsel;
        end
    end

    // ---------- MEMORY STAGE ---------- //
    logic [DWIDTH-1:0] m_data_o;
    logic [DWIDTH-1:0] mem_data;

    // Store data may still be stale if writeback is committing the same
    // register this very cycle (the producer was immediately ahead of the
    // store), so give writeback's value one last chance to override it.
    assign mem_data = wm_bypass ? wb_data : x_m_rs2data;

    // Memory instantiation. Also services this cycle's instruction fetch
    // (pc_i) alongside the memory stage's load/store (addr_i): the two
    // are independent read/write ports on the same backing array.
    memory #(
        .AWIDTH(32),
        .DWIDTH(32),
        .OWIDTH(2),
        .BASE_ADDR(32'h01000000)
        ) memory1 (
        .clk(clk),
        .rst(reset),
        .pc_i(pc),
        .addr_i(x_m_res),
        .data_i(mem_data),
        .funct3_i(x_m_funct3),
        .memren_i(x_m_memren),
        .memwren_i(x_m_memwren),
        .insnen_i(1'b1),
        .insn_o(f_insn),
        .data_o(m_data_o)
    );

    // ---------- M/W PIPELINE REGISTER (data path) ---------- //
    logic [AWIDTH-1:0] m_w_pc;
    logic [DWIDTH-1:0] m_w_insn;
    logic [DWIDTH-1:0] m_w_data;
    logic [DWIDTH-1:0] m_w_res;
    logic [4:0] m_w_rd;
    logic [DWIDTH-1:0] m_w_imm;

    always_ff @(posedge clk) begin
        if (reset) begin
            m_w_pc   <= '0;
            m_w_insn <= `NOP;
            m_w_data <= '0;
            m_w_res  <= '0;
            m_w_rd   <= '0;
            m_w_imm  <= '0;
        end
        else begin
            m_w_pc   <= x_m_pc;
            m_w_insn <= x_m_insn;
            m_w_data <= m_data_o;
            m_w_res  <= x_m_res;
            m_w_rd   <= x_m_rd;
            m_w_imm  <= x_m_imm;
        end
    end

    // ---------- M/W PIPELINE REGISTER (control path) ---------- //
    logic m_w_regwren;
    logic [1:0] m_w_wbsel;

    always_ff @(posedge clk) begin
        if (reset) begin
            m_w_regwren <= 1'b0;
            m_w_wbsel   <= '0;
        end
        else begin
            m_w_regwren <= x_m_regwren;
            m_w_wbsel   <= x_m_wbsel;
        end
    end

    // ---------- HAZARD DETECTION / FORWARDING ---------- //
    // Instantiated here (rather than up top, next to their declarations)
    // so that every pipeline-register signal they read is already declared.
    hazard_unit hazard1 (
        .d_rs1_i(d_rs1),
        .d_rs2_i(d_rs2),
        .d_x_rd_i(d_x_rd),
        .d_x_memren_i(d_x_memren),
        .load_use_o(load_use)
    );

    // W->D same-cycle hazard. With write-first (WF_EN = 1) the register file
    // already returns the value, so this only marks cycles where the bypass
    // fires (debug, kept for test_signals.gtkw). With WF_EN = 0 it stalls decode.
    logic wb_d_haz;
    assign wb_d_haz = m_w_regwren && (m_w_rd != 5'd0) &&
                      ((m_w_rd == d_rs1) || (m_w_rd == d_rs2));
    assign wb_d_stall = (`WF_EN == 0) && wb_d_haz;

    forwarding_unit forward1 (
        .d_x_rs1_i(d_x_rs1),
        .d_x_rs2_i(d_x_rs2),
        .x_m_rd_i(x_m_rd),
        .x_m_regwren_i(x_m_regwren),
        .m_w_rd_i(m_w_rd),
        .m_w_regwren_i(m_w_regwren),
        .x_m_rs2_i(x_m_rs2),
        .mx_bypass_rs1_o(mx_bypass_rs1),
        .mx_bypass_rs2_o(mx_bypass_rs2),
        .wx_bypass_rs1_o(wx_bypass_rs1),
        .wx_bypass_rs2_o(wx_bypass_rs2),
        .wm_bypass_o(wm_bypass)
    );

    // ---------- WRITEBACK STAGE ------- //
    // write back instantiation
    writeback #(
      .DWIDTH(DWIDTH),
      .AWIDTH(AWIDTH)
    ) wb_wb1 (
      .pc_i(m_w_pc),
      .alu_res_i(m_w_res),
      .memory_data_i(m_w_data),
      .wbsel_i(m_w_wbsel),
      .imm_i(m_w_imm),
      .writeback_data_o(wb_data)
    );

    // ---------- REGISTER FILE ------- //
    // Register file instantiation. Reads use this cycle's decode-stage
    // register indices; the write uses this cycle's writeback-stage
    // result; the register file is write-first, so a same-cycle write/read
    // of the same register already returns the value being written.
    register_file #(
      .DWIDTH(DWIDTH)
    ) register_file1 (
      .clk(clk),
      .rst(reset),
      .rs1_i(d_rs1),
      .rs2_i(d_rs2),
      .rd_i(m_w_rd),
      .datawb_i(wb_data),
      .regwren_i(m_w_regwren),
      .rs1data_o(r_rs1data),
      .rs2data_o(r_rs2data)
    );

`ifndef SYNTHESIS
    // ---------- PERFORMANCE COUNTERS (simulation only) ---------- //
    // Count per cycle after reset, so the numbers line up with the
    // testbench's Total Cycles. Control-flow counts come from x_upd, which is
    // only valid for a real branch/JAL/JALR in execute, never a bubble.
    int unsigned perf_branches;      // control-flow instructions resolved
    int unsigned perf_cond_branches; // of those, conditional branches
    int unsigned perf_taken;         // of those, actually taken
    int unsigned perf_btb_hits;      // of those, BTB hit at fetch
    int unsigned perf_mispredicts;   // redirects from execute
    int unsigned perf_false_hits;    // BTB hit at fetch on a non-branch
    int unsigned perf_false_redirects; // of those, predicted taken (mispredicts)
    int unsigned perf_flush_cycles;  // cycles with flush asserted
    int unsigned perf_stall_cycles;  // cycles with stall asserted

    always_ff @(posedge clk) begin : perf_counters
        if (reset) begin
            perf_branches      <= 0;
            perf_cond_branches <= 0;
            perf_taken         <= 0;
            perf_btb_hits      <= 0;
            perf_mispredicts   <= 0;
            perf_false_hits      <= 0;
            perf_false_redirects <= 0;
            perf_flush_cycles  <= 0;
            perf_stall_cycles  <= 0;
        end
        else begin
            if (x_upd.valid) begin
                perf_branches <= perf_branches + 1;
                if (x_upd.kind == BR_COND) perf_cond_branches <= perf_cond_branches + 1;
                if (x_upd.taken)           perf_taken         <= perf_taken + 1;
                if (d_x_pred.hit)          perf_btb_hits      <= perf_btb_hits + 1;
            end
            // A BTB alias can hit on an instruction that is not a branch or
            // jump. It is not in perf_branches, so it is counted on its own
            // and kept out of the mispredict rate. A bubble's d_x_pred is 0.
            if (!x_upd.valid && d_x_pred.hit) begin
                perf_false_hits <= perf_false_hits + 1;
                if (x_mispredict) perf_false_redirects <= perf_false_redirects + 1;
            end
            if (x_mispredict) perf_mispredicts  <= perf_mispredicts + 1;
            if (flush)        perf_flush_cycles <= perf_flush_cycles + 1;
            if (stall)        perf_stall_cycles <= perf_stall_cycles + 1;
        end
    end

    // Print the counters once, when the testbench calls $finish, so every
    // testbench gets them without being edited. Labels avoid the words the
    // Makefile already greps for (Total Cycles, Stalls, Squashes, Final CPI).
    final begin : perf_report
        $display("===========================================");
        $display("       BRANCH PREDICTOR COUNTERS           ");
        $display("===========================================");
        $display("BP enabled       : %0d", BP_EN);
        $display("Branches         : %0d", perf_branches);
        $display("Cond branches    : %0d", perf_cond_branches);
        $display("Taken            : %0d", perf_taken);
        $display("BTB hits         : %0d", perf_btb_hits);
        $display("Mispredicts      : %0d", perf_mispredicts);
        $display("False hits       : %0d (non-branch BTB hits, %0d redirected)",
                 perf_false_hits, perf_false_redirects);
        // Branch mispredicts only: false-hit redirects are not branches.
        if (perf_branches > 0)
            $display("Mispredict rate  : %0.2f%% (excluding false hits)",
                     100.0 * real'(perf_mispredicts - perf_false_redirects) /
                     real'(perf_branches));
        else
            $display("Mispredict rate  : N/A");
        $display("Flush cycles     : %0d", perf_flush_cycles);
        $display("Stall cycles     : %0d", perf_stall_cycles);
        $display("===========================================");
    end
`endif

    // This is to get yosys to synthesize the design
    assign busy = (c_regwren || c_memren || c_memwren);

endmodule : rv_core
