/*
 * Unit testbench: igen
 *
 * Self-checking: compares igen's imm_o against an independent reference
 * model (golden_imm) of the RV32I immediate formats, rather than just
 * checking that the simulation completes without crashing.
 *
 * Run with: make tb-igen_tb -C verif/
 */
`include "constants.svh"
`include "igen.sv"

`timescale 1ns/1ps

module igen_tb;

  localparam int DWIDTH = 32;

  logic [6:0]  opcode;
  logic [31:0] insn;
  logic [31:0] imm;

  igen #(
      .DWIDTH(DWIDTH)
  ) hut (
      .opcode_i(opcode),
      .insn_i(insn),
      .imm_o(imm)
  );

  int pass_count = 0;
  int fail_count = 0;

  // Opcodes that actually carry an immediate, plus one invalid opcode.
  localparam logic [6:0] OPCODE_POOL[8] = '{
      `I_TYPE_L, `I_TYPE_JALR, `I_TYPE, `S_TYPE,
      `B_TYPE, `U_TYPE_LUI, `U_TYPE_AUIPC, `J_TYPE
  };

  function automatic logic [31:0] golden_imm(logic [6:0] op, logic [31:0] ins);
    case (op)
      `I_TYPE_L, `I_TYPE_JALR, `I_TYPE:
        golden_imm = {{20{ins[31]}}, ins[31:20]};
      `S_TYPE:
        golden_imm = {{20{ins[31]}}, ins[31:25], ins[11:7]};
      `B_TYPE:
        golden_imm = {{19{ins[31]}}, ins[31], ins[7], ins[30:25], ins[11:8], 1'b0};
      `U_TYPE_LUI, `U_TYPE_AUIPC:
        golden_imm = {ins[31:12], 12'b0};
      `J_TYPE:
        golden_imm = {{11{ins[31]}}, ins[31], ins[19:12], ins[20], ins[30:21], 1'b0};
      default:
        golden_imm = 32'b0;
    endcase
  endfunction

  task automatic check(string label, logic [6:0] op, logic [31:0] ins);
    logic [31:0] expected;
    opcode = op;
    insn = ins;
    #1;
    expected = golden_imm(op, ins);
    if (imm === expected) begin
      pass_count++;
    end else begin
      fail_count++;
      $display("FAIL [%0s]: opcode=%b insn=%h  imm_o=%h  expected=%h",
                label, op, ins, imm, expected);
    end
  endtask

  initial begin
    $dumpfile("igen_tb.vcd");
    $dumpvars(0, igen_tb);

    // --- Directed edge cases, one per immediate format ---
    check("I_TYPE_L imm=0",       `I_TYPE_L,     {12'h000, 5'd2, 3'b010, 5'd1, `I_TYPE_L});
    check("I_TYPE_L imm=max+",    `I_TYPE_L,     {12'h7FF, 5'd2, 3'b010, 5'd1, `I_TYPE_L});
    check("I_TYPE_L imm=-1",      `I_TYPE_L,     {12'hFFF, 5'd2, 3'b010, 5'd1, `I_TYPE_L});
    check("I_TYPE_JALR imm=-2048",`I_TYPE_JALR,  {12'h800, 5'd2, 3'b000, 5'd1, `I_TYPE_JALR});
    check("I_TYPE imm=0x123",     `I_TYPE,       {12'h123, 5'd3, 3'b000, 5'd1, `I_TYPE});
    check("S_TYPE imm=-1",        `S_TYPE,       {7'h7F, 5'd2, 5'd1, 3'b010, 5'h1F, `S_TYPE});
    check("S_TYPE imm=0x123",     `S_TYPE,       {7'h09, 5'd2, 5'd1, 3'b010, 5'h03, `S_TYPE});
    check("B_TYPE imm=-4",        `B_TYPE,       {1'b1, 6'h3F, 5'd2, 5'd1, 3'b000, 4'hF, 1'b1, `B_TYPE});
    check("B_TYPE imm=+8",        `B_TYPE,       {1'b0, 6'h00, 5'd2, 5'd1, 3'b000, 4'h4, 1'b0, `B_TYPE});
    check("U_TYPE_LUI",           `U_TYPE_LUI,   {20'hABCDE, 5'd1, `U_TYPE_LUI});
    check("U_TYPE_AUIPC",         `U_TYPE_AUIPC, {20'h00001, 5'd1, `U_TYPE_AUIPC});
    check("J_TYPE imm=-4",        `J_TYPE,       {1'b1, 10'h3FF, 1'b1, 8'hFF, 5'd1, `J_TYPE});
    check("invalid opcode -> 0",  7'b1111111,    32'hFFFFFFFF);

    // --- Randomized cross-coverage across every immediate format ---
    for (int i = 0; i < 200; i++) begin
      logic [6:0]  op;
      logic [31:0] ins;
      op = OPCODE_POOL[$urandom_range(7, 0)];
      ins = $urandom();
      ins[6:0] = op;
      check($sformatf("random[%0d]", i), op, ins);
    end

    $display("=========================================");
    $display("igen_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) $display("OVERALL: PASS");
    else $display("OVERALL: FAIL (%0d failing)", fail_count);
    $display("=========================================");
    if (fail_count != 0) $fatal(1, "igen_tb: %0d checks failed", fail_count);
    $finish;
  end

endmodule : igen_tb
