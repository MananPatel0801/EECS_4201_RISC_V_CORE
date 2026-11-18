/*
 * Unit testbench: decode
 *
 * Self-checking: compares rd_o/rs1_o/rs2_o/funct3_o/funct7_o/opcode_o/pc_o/
 * insn_o against an independent reference model (golden_decode).
 *
 * Note: decode.sv declares shamt_o and imm_o output ports but never
 * assigns them in its always_comb block -- the real immediate value comes
 * from the separate igen module, wired directly at the rv_core top level
 * (see code/rv_core.sv, `assign d_imm = igen_imm;`). Those two ports are
 * dead/unused by design, so this testbench doesn't check them; igen_tb.sv
 * covers immediate generation instead.
 *
 * Run with: make tb-decode_tb -C verif/
 */
`include "constants.svh"
`include "decode.sv"

`timescale 1ns/1ps

module decode_tb;

  localparam int DWIDTH = 32;
  localparam int AWIDTH = 32;

  logic clk = 0;
  logic rst = 0;
  logic [DWIDTH-1:0] insn;
  logic [AWIDTH-1:0] pc;

  logic [AWIDTH-1:0] pc_o;
  logic [DWIDTH-1:0] insn_o;
  logic [6:0] opcode_o;
  logic [4:0] rd_o, rs1_o, rs2_o;
  logic [6:0] funct7_o;
  logic [2:0] funct3_o;
  logic [4:0] shamt_o;
  logic [DWIDTH-1:0] imm_o;

  decode #(
      .DWIDTH(DWIDTH),
      .AWIDTH(AWIDTH)
  ) hut (
      .clk(clk),
      .rst(rst),
      .insn_i(insn),
      .pc_i(pc),
      .pc_o(pc_o),
      .insn_o(insn_o),
      .opcode_o(opcode_o),
      .rd_o(rd_o),
      .rs1_o(rs1_o),
      .rs2_o(rs2_o),
      .funct7_o(funct7_o),
      .funct3_o(funct3_o),
      .shamt_o(shamt_o),
      .imm_o(imm_o)
  );

  // 9 valid opcodes + 1 invalid opcode.
  localparam logic [6:0] OPCODE_POOL[10] = '{
      `R_TYPE, `I_TYPE, `I_TYPE_L, `I_TYPE_JALR, `S_TYPE,
      `B_TYPE, `J_TYPE, `U_TYPE_LUI, `U_TYPE_AUIPC, 7'b1111111
  };

  function automatic void golden_decode(
      input logic [6:0] op, input logic [31:0] ins,
      output logic [4:0] rd, output logic [4:0] rs1, output logic [4:0] rs2,
      output logic [6:0] f7, output logic [2:0] f3
  );
    rd  = (op != `S_TYPE && op != `B_TYPE) ? ins[11:7] : 5'd0;
    rs1 = (op == `R_TYPE || op == `I_TYPE || op == `I_TYPE_L || op == `I_TYPE_JALR ||
           op == `S_TYPE || op == `B_TYPE) ? ins[19:15] : 5'd0;
    rs2 = (op == `R_TYPE || op == `S_TYPE || op == `B_TYPE) ? ins[24:20] : 5'd0;
    f7  = ins[31:25];
    f3  = ins[14:12];
  endfunction

  int pass_count = 0;
  int fail_count = 0;

  task automatic check(string label, logic [6:0] op, logic [31:0] ins, logic [31:0] pc_val);
    logic [4:0] exp_rd, exp_rs1, exp_rs2;
    logic [6:0] exp_f7;
    logic [2:0] exp_f3;
    bit ok;

    insn = ins;
    pc = pc_val;
    #1;
    golden_decode(op, ins, exp_rd, exp_rs1, exp_rs2, exp_f7, exp_f3);
    ok = 1;

    if (pc_o !== pc_val)      begin fail_count++; $display("FAIL [%0s]: pc_o=%h expected=%h", label, pc_o, pc_val); ok = 0; end
    if (insn_o !== ins)       begin fail_count++; $display("FAIL [%0s]: insn_o=%h expected=%h", label, insn_o, ins); ok = 0; end
    if (opcode_o !== ins[6:0])begin fail_count++; $display("FAIL [%0s]: opcode_o=%b expected=%b", label, opcode_o, ins[6:0]); ok = 0; end
    if (rd_o !== exp_rd)      begin fail_count++; $display("FAIL [%0s]: rd_o=%b expected=%b", label, rd_o, exp_rd); ok = 0; end
    if (rs1_o !== exp_rs1)    begin fail_count++; $display("FAIL [%0s]: rs1_o=%b expected=%b", label, rs1_o, exp_rs1); ok = 0; end
    if (rs2_o !== exp_rs2)    begin fail_count++; $display("FAIL [%0s]: rs2_o=%b expected=%b", label, rs2_o, exp_rs2); ok = 0; end
    if (funct7_o !== exp_f7)  begin fail_count++; $display("FAIL [%0s]: funct7_o=%b expected=%b", label, funct7_o, exp_f7); ok = 0; end
    if (funct3_o !== exp_f3)  begin fail_count++; $display("FAIL [%0s]: funct3_o=%b expected=%b", label, funct3_o, exp_f3); ok = 0; end

    if (ok) pass_count++;
  endtask

  initial begin
    $dumpfile("decode_tb.vcd");
    $dumpvars(0, decode_tb);

    // --- Directed edge cases ---
    // R-type: rs1/rs2/rd all populated, rs2 used.
    check("R_TYPE", `R_TYPE, {7'h00, 5'd7, 5'd6, 3'b000, 5'd5, `R_TYPE}, 32'h1000_0000);
    // I-type: rs1 populated, rs2 forced to 0 (no rs2 field).
    check("I_TYPE", `I_TYPE, {12'hFFF, 5'd6, 3'b000, 5'd5, `I_TYPE}, 32'h1000_0004);
    // S-type: rs1/rs2 populated, rd forced to 0 (stores don't write a register).
    check("S_TYPE", `S_TYPE, {7'h00, 5'd7, 5'd6, 3'b010, 5'h00, `S_TYPE}, 32'h1000_0008);
    // B-type: rs1/rs2 populated, rd forced to 0 (branches don't write a register).
    check("B_TYPE", `B_TYPE, {7'h00, 5'd7, 5'd6, 3'b000, 5'h00, `B_TYPE}, 32'h1000_000C);
    // U-type: only rd populated, rs1/rs2 forced to 0.
    check("U_TYPE_LUI", `U_TYPE_LUI, {20'hABCDE, 5'd5, `U_TYPE_LUI}, 32'h1000_0010);
    // J-type: only rd populated, rs1/rs2 forced to 0.
    check("J_TYPE", `J_TYPE, {20'h00001, 5'd5, `J_TYPE}, 32'h1000_0014);
    // Invalid opcode: falls through the "not S/B" ternary, so rd_o still
    // decodes insn[11:7] (matches the DUT's actual ternary-based behavior).
    check("invalid opcode", 7'b1111111, 32'hFFFFFFFF, 32'h1000_0018);

    // --- Randomized cross-coverage across every opcode ---
    for (int i = 0; i < 200; i++) begin
      logic [6:0]  op;
      logic [31:0] ins;
      logic [31:0] pcv;
      op = OPCODE_POOL[$urandom_range(9, 0)];
      ins = $urandom();
      ins[6:0] = op;
      pcv = $urandom();
      check($sformatf("random[%0d]", i), op, ins, pcv);
    end

    $display("=========================================");
    $display("decode_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) $display("OVERALL: PASS");
    else $display("OVERALL: FAIL (%0d failing)", fail_count);
    $display("=========================================");
    if (fail_count != 0) $fatal(1, "decode_tb: %0d checks failed", fail_count);
    $finish;
  end

endmodule : decode_tb
