/*
 * Unit testbench: alu (code/execute.sv)
 *
 * Self-checking: compares res_o and brtaken_o against independent
 * reference models (golden_alu_res / golden_brtaken) covering every ALU
 * op and every branch condition, including signed-vs-unsigned edge cases
 * (SLT/SLTU, BLT/BLTU, BGE/BGEU) and shift-amount masking.
 *
 * Run with: make tb-alu_tb -C verif/
 */
`include "constants.svh"
`include "execute.sv"

`timescale 1ns/1ps

module alu_tb;

  localparam int DWIDTH = 32;
  localparam int AWIDTH = 32;

  logic [AWIDTH-1:0] pc;
  logic [DWIDTH-1:0] rs1, rs2, imm;
  logic [2:0] funct3;
  logic [6:0] funct7;
  logic [6:0] opcode;
  logic [3:0] alusel;
  logic [DWIDTH-1:0] res;
  logic brtaken;

  alu #(
      .DWIDTH(DWIDTH),
      .AWIDTH(AWIDTH)
  ) hut (
      .pc_i(pc),
      .rs1_i(rs1),
      .rs2_i(rs2),
      .funct3_i(funct3),
      .funct7_i(funct7),
      .opcode_i(opcode),
      .imm_i(imm),
      .alusel_i(alusel),
      .res_o(res),
      .brtaken_o(brtaken)
  );

  localparam logic [3:0] ALUSEL_POOL[10] = '{
      `ALU_ADD, `ALU_SUB, `ALU_AND, `ALU_OR, `ALU_XOR,
      `ALU_SLL, `ALU_SRL, `ALU_SRA, `ALU_SLT, `ALU_SLTU
  };
  localparam logic [2:0] BRANCH_F3_POOL[6] = '{
      `F3_BEQ, `F3_BNE, `F3_BLT, `F3_BGE, `F3_BLTU, `F3_BGEU
  };

  function automatic logic [31:0] golden_alu_res(
      logic [6:0] op, logic [3:0] sel,
      logic [31:0] pc_v, logic [31:0] a, logic [31:0] b, logic [31:0] imm_v
  );
    case (sel)
      `ALU_ADD:  golden_alu_res = (op == `B_TYPE) ? (pc_v + imm_v) : (a + b);
      `ALU_SUB:  golden_alu_res = a - b;
      `ALU_AND:  golden_alu_res = a & b;
      `ALU_OR:   golden_alu_res = a | b;
      `ALU_XOR:  golden_alu_res = a ^ b;
      `ALU_SLL:  golden_alu_res = a << b[4:0];
      `ALU_SRL:  golden_alu_res = a >> b[4:0];
      `ALU_SRA:  golden_alu_res = $signed(a) >>> b[4:0];
      `ALU_SLT:  golden_alu_res = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
      `ALU_SLTU: golden_alu_res = (a < b) ? 32'd1 : 32'd0;
      default:   golden_alu_res = 32'd0;
    endcase
  endfunction

  function automatic logic golden_brtaken(logic [6:0] op, logic [2:0] f3, logic [31:0] a, logic [31:0] b);
    logic breq, brlt_signed, brlt_unsigned;
    if (op != `B_TYPE) begin
      golden_brtaken = 1'b0;
    end else begin
      breq = (a == b);
      brlt_signed = ($signed(a) < $signed(b));
      brlt_unsigned = (a < b);
      case (f3)
        `F3_BEQ:  golden_brtaken = breq;
        `F3_BNE:  golden_brtaken = !breq;
        `F3_BLT:  golden_brtaken = brlt_signed;
        `F3_BGE:  golden_brtaken = !brlt_signed;
        `F3_BLTU: golden_brtaken = brlt_unsigned;
        `F3_BGEU: golden_brtaken = !brlt_unsigned;
        default:  golden_brtaken = 1'b0;
      endcase
    end
  endfunction

  int pass_count = 0;
  int fail_count = 0;

  task automatic check_alu(string label, logic [3:0] sel, logic [31:0] pc_v,
                            logic [31:0] a, logic [31:0] b, logic [31:0] imm_v);
    logic [31:0] expected;
    opcode = `R_TYPE; // non-branch opcode: exercises the rs1_i+rs2_i ADD path
    alusel = sel;
    pc = pc_v;
    rs1 = a;
    rs2 = b;
    imm = imm_v;
    funct3 = 3'b0;
    funct7 = 7'b0;
    #1;
    expected = golden_alu_res(opcode, sel, pc_v, a, b, imm_v);
    if (res === expected) begin
      pass_count++;
    end else begin
      fail_count++;
      $display("FAIL [%0s]: alusel=%b a=%h b=%h  res_o=%h expected=%h", label, sel, a, b, res, expected);
    end
  endtask

  task automatic check_branch_target(string label, logic [31:0] pc_v, logic [31:0] imm_v);
    logic [31:0] expected;
    opcode = `B_TYPE;
    alusel = `ALU_ADD;
    pc = pc_v;
    imm = imm_v;
    rs1 = 32'hDEAD_BEEF; // must be ignored for the branch-target ADD path
    rs2 = 32'hDEAD_BEEF;
    funct3 = `F3_BEQ;
    funct7 = 7'b0;
    #1;
    expected = pc_v + imm_v;
    if (res === expected) begin
      pass_count++;
    end else begin
      fail_count++;
      $display("FAIL [%0s]: pc=%h imm=%h  res_o=%h expected=%h (branch target = pc+imm)", label, pc_v, imm_v, res, expected);
    end
  endtask

  task automatic check_branch(string label, logic [2:0] f3, logic [31:0] a, logic [31:0] b);
    logic expected;
    opcode = `B_TYPE;
    funct3 = f3;
    rs1 = a;
    rs2 = b;
    alusel = `ALU_ADD;
    pc = 32'h0;
    imm = 32'h0;
    funct7 = 7'b0;
    #1;
    expected = golden_brtaken(opcode, f3, a, b);
    if (brtaken === expected) begin
      pass_count++;
    end else begin
      fail_count++;
      $display("FAIL [%0s]: f3=%b a=%h b=%h  brtaken_o=%b expected=%b", label, f3, a, b, brtaken, expected);
    end
  endtask

  initial begin
    $dumpfile("alu_tb.vcd");
    $dumpvars(0, alu_tb);

    // --- Directed ALU edge cases ---
    check_alu("ADD zero",        `ALU_ADD, 0, 32'h0000_0000, 32'h0000_0000, 0);
    check_alu("ADD overflow",    `ALU_ADD, 0, 32'hFFFF_FFFF, 32'h0000_0001, 0); // wraps to 0
    check_alu("SUB negative",    `ALU_SUB, 0, 32'h0000_0000, 32'h0000_0001, 0); // wraps to -1
    check_alu("AND all-ones",    `ALU_AND, 0, 32'hFFFF_FFFF, 32'hA5A5_A5A5, 0);
    check_alu("OR all-zeros",    `ALU_OR,  0, 32'h0000_0000, 32'h0000_0000, 0);
    check_alu("XOR self",        `ALU_XOR, 0, 32'hDEAD_BEEF, 32'hDEAD_BEEF, 0); // == 0
    check_alu("SLL shamt=31",    `ALU_SLL, 0, 32'h0000_0001, 32'd31, 0);
    check_alu("SLL shamt masked",`ALU_SLL, 0, 32'h0000_0001, 32'd32, 0);        // shamt masked to [4:0]=0 -> no shift
    check_alu("SRL sign-ignore", `ALU_SRL, 0, 32'h8000_0000, 32'd4, 0);          // logical: zero-fill -> 0x08000000
    check_alu("SRA sign-extend", `ALU_SRA, 0, 32'h8000_0000, 32'd4, 0);          // arithmetic: sign-fill -> 0xF8000000
    check_alu("SLT signed",      `ALU_SLT,  0, 32'h8000_0000, 32'h0000_0001, 0); // INT_MIN < 1 (signed) -> 1
    check_alu("SLTU unsigned",   `ALU_SLTU, 0, 32'h8000_0000, 32'h0000_0001, 0); // huge < 1 (unsigned) -> 0
    check_alu("SLT equal",       `ALU_SLT,  0, 32'h0000_0005, 32'h0000_0005, 0); // equal -> 0
    check_alu("unmapped alusel", 4'b1010,   0, 32'hFFFF_FFFF, 32'hFFFF_FFFF, 0); // default case -> 0

    // Branch target address computation (pc + imm, ignoring rs1/rs2).
    check_branch_target("branch target +8",  32'h0000_1000, 32'd8);
    check_branch_target("branch target -4",  32'h0000_1000, -32'd4);

    // --- Directed branch condition edge cases ---
    check_branch("BEQ equal",        `F3_BEQ,  32'd5, 32'd5);
    check_branch("BEQ not-equal",    `F3_BEQ,  32'd5, 32'd6);
    check_branch("BNE not-equal",    `F3_BNE,  32'd5, 32'd6);
    check_branch("BNE equal",        `F3_BNE,  32'd5, 32'd5);
    check_branch("BLT signed neg",   `F3_BLT,  32'hFFFF_FFFF, 32'd1); // -1 < 1 -> taken
    check_branch("BLTU unsigned",    `F3_BLTU, 32'hFFFF_FFFF, 32'd1); // 0xFFFFFFFF < 1 (unsigned) -> not taken
    check_branch("BGE signed neg",   `F3_BGE,  32'hFFFF_FFFF, 32'd1); // -1 >= 1 -> not taken
    check_branch("BGEU unsigned",    `F3_BGEU, 32'hFFFF_FFFF, 32'd1); // 0xFFFFFFFF >= 1 (unsigned) -> taken
    check_branch("BLT equal",        `F3_BLT,  32'd7, 32'd7);         // equal -> not taken
    check_branch("BGE equal",        `F3_BGE,  32'd7, 32'd7);         // equal -> taken

    // --- Randomized cross-coverage ---
    for (int i = 0; i < 200; i++) begin
      logic [3:0]  sel;
      logic [31:0] a, b, pc_v, imm_v;
      sel = ALUSEL_POOL[$urandom_range(9, 0)];
      a = $urandom();
      b = $urandom();
      pc_v = $urandom();
      imm_v = $urandom();
      check_alu($sformatf("random_alu[%0d]", i), sel, pc_v, a, b, imm_v);
    end

    for (int i = 0; i < 200; i++) begin
      logic [2:0]  f3;
      logic [31:0] a, b;
      f3 = BRANCH_F3_POOL[$urandom_range(5, 0)];
      a = $urandom();
      b = $urandom();
      check_branch($sformatf("random_branch[%0d]", i), f3, a, b);
    end

    $display("=========================================");
    $display("alu_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) $display("OVERALL: PASS");
    else $display("OVERALL: FAIL (%0d failing)", fail_count);
    $display("=========================================");
    if (fail_count != 0) $fatal(1, "alu_tb: %0d checks failed", fail_count);
    $finish;
  end

endmodule : alu_tb
