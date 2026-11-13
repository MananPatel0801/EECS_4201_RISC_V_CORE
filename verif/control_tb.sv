/*
 * Unit testbench: control
 *
 * Self-checking: compares every control-path output against an independent
 * reference model (golden_control) of the expected control bits per opcode/
 * funct3/funct7, not just "did it run to completion."
 *
 * Run with: make tb-control_tb -C verif/
 */
`include "constants.svh"
`include "control.sv"

`timescale 1ns/1ps

module control_tb;

  localparam int DWIDTH = 32;

  logic [DWIDTH-1:0] insn;
  logic [6:0] opcode;
  logic [6:0] funct7;
  logic [2:0] funct3;

  logic pcsel, immsel, regwren, rs1sel, rs2sel, memren, memwren;
  logic [1:0] wbsel;
  logic [3:0] alusel;

  control #(
      .DWIDTH(DWIDTH)
  ) hut (
      .insn_i(insn),
      .opcode_i(opcode),
      .funct7_i(funct7),
      .funct3_i(funct3),
      .pcsel_o(pcsel),
      .immsel_o(immsel),
      .regwren_o(regwren),
      .rs1sel_o(rs1sel),
      .rs2sel_o(rs2sel),
      .memren_o(memren),
      .memwren_o(memwren),
      .wbsel_o(wbsel),
      .alusel_o(alusel)
  );

  typedef struct packed {
    logic pcsel;
    logic immsel;
    logic regwren;
    logic rs1sel;
    logic rs2sel;
    logic memren;
    logic memwren;
    logic [1:0] wbsel;
    logic [3:0] alusel;
  } ctrl_bits_t;

  // 9 valid opcodes + 1 invalid opcode, to also check the invalid-opcode
  // default case.
  localparam logic [6:0] OPCODE_POOL[10] = '{
      `R_TYPE, `I_TYPE, `I_TYPE_L, `I_TYPE_JALR, `S_TYPE,
      `B_TYPE, `J_TYPE, `U_TYPE_LUI, `U_TYPE_AUIPC, 7'b1111111
  };

  function automatic ctrl_bits_t golden_control(logic [6:0] op, logic [2:0] f3, logic [6:0] f7);
    ctrl_bits_t c;
    c.memren  = (op == `I_TYPE_L);
    c.memwren = (op == `S_TYPE);
    c.immsel  = (op != `R_TYPE);
    c.pcsel   = (op == `J_TYPE) || (op == `I_TYPE_JALR);
    c.rs1sel  = (op == `J_TYPE) || (op == `U_TYPE_AUIPC);
    c.rs2sel  = !(op == `R_TYPE) && !(op == `B_TYPE);
    c.regwren = !(op == `S_TYPE) && !(op == `B_TYPE);

    case (op)
      `R_TYPE: begin
        c.wbsel = `WB_ALU;
        case (f3)
          `F3_ADD:    c.alusel = (f7 == `F7_SUB) ? `ALU_SUB : `ALU_ADD;
          `F3_SLEFT:  c.alusel = `ALU_SLL;
          `F3_SRIGHT: c.alusel = (f7 == `F7_SRA) ? `ALU_SRA : `ALU_SRL;
          `F3_SLT:    c.alusel = `ALU_SLT;
          `F3_SLTU:   c.alusel = `ALU_SLTU;
          `F3_XOR:    c.alusel = `ALU_XOR;
          `F3_OR:     c.alusel = `ALU_OR;
          `F3_AND:    c.alusel = `ALU_AND;
          default:    c.alusel = `ALU_NOP;
        endcase
      end
      `I_TYPE: begin
        c.wbsel = `WB_ALU;
        case (f3)
          `F3_ADD:    c.alusel = `ALU_ADD;
          `F3_SLEFT:  c.alusel = `ALU_SLL;
          `F3_SRIGHT: c.alusel = (f7 == `F7_SRA) ? `ALU_SRA : `ALU_SRL;
          `F3_SLT:    c.alusel = `ALU_SLT;
          `F3_SLTU:   c.alusel = `ALU_SLTU;
          `F3_XOR:    c.alusel = `ALU_XOR;
          `F3_OR:     c.alusel = `ALU_OR;
          `F3_AND:    c.alusel = `ALU_AND;
          default:    c.alusel = `ALU_NOP;
        endcase
      end
      `I_TYPE_L:     begin c.wbsel = `WB_MEM; c.alusel = `ALU_ADD; end
      `I_TYPE_JALR:  begin c.wbsel = `WB_PC4; c.alusel = `ALU_ADD; end
      `S_TYPE:       begin c.wbsel = `WB_ALU; c.alusel = `ALU_ADD; end
      `B_TYPE:       begin c.wbsel = `WB_ALU; c.alusel = `ALU_ADD; end
      `J_TYPE:       begin c.wbsel = `WB_PC4; c.alusel = `ALU_ADD; end
      `U_TYPE_LUI:   begin c.wbsel = `WB_IMM; c.alusel = `ALU_NOP; end
      `U_TYPE_AUIPC: begin c.wbsel = `WB_ALU; c.alusel = `ALU_ADD; end
      default:       begin c.wbsel = `WB_ALU; c.alusel = `ALU_NOP; end
    endcase

    golden_control = c;
  endfunction

  int pass_count = 0;
  int fail_count = 0;

  task automatic check(logic [6:0] op, logic [2:0] f3, logic [6:0] f7);
    ctrl_bits_t expected;
    opcode = op;
    funct3 = f3;
    funct7 = f7;
    insn   = 32'b0;
    #1;
    expected = golden_control(op, f3, f7);

    if (pcsel   !== expected.pcsel)   begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: pcsel=%b expected=%b",   op, f3, f7, pcsel,   expected.pcsel);   return; end
    if (immsel  !== expected.immsel)  begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: immsel=%b expected=%b",  op, f3, f7, immsel,  expected.immsel);  return; end
    if (regwren !== expected.regwren) begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: regwren=%b expected=%b", op, f3, f7, regwren, expected.regwren); return; end
    if (rs1sel  !== expected.rs1sel)  begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: rs1sel=%b expected=%b",  op, f3, f7, rs1sel,  expected.rs1sel);  return; end
    if (rs2sel  !== expected.rs2sel)  begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: rs2sel=%b expected=%b",  op, f3, f7, rs2sel,  expected.rs2sel);  return; end
    if (memren  !== expected.memren)  begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: memren=%b expected=%b",  op, f3, f7, memren,  expected.memren);  return; end
    if (memwren !== expected.memwren) begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: memwren=%b expected=%b", op, f3, f7, memwren, expected.memwren); return; end
    if (wbsel   !== expected.wbsel)   begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: wbsel=%b expected=%b",   op, f3, f7, wbsel,   expected.wbsel);   return; end
    if (alusel  !== expected.alusel)  begin fail_count++; $display("FAIL op=%b f3=%b f7=%b: alusel=%b expected=%b",  op, f3, f7, alusel,  expected.alusel);  return; end

    pass_count++;
  endtask

  initial begin
    $dumpfile("control_tb.vcd");
    $dumpvars(0, control_tb);

    // Exhaustive cross-product: every opcode x every funct3 x the two
    // meaningful funct7 values (F7_ADD/F7_SRL == 0x00, F7_SUB/F7_SRA ==
    // 0x20 -- those are the only two funct7 values RV32I ever encodes).
    for (int oi = 0; oi < 10; oi++) begin
      for (int f3i = 0; f3i < 8; f3i++) begin
        for (int f7i = 0; f7i < 2; f7i++) begin
          logic [6:0] op;
          logic [2:0] f3;
          logic [6:0] f7;
          op = OPCODE_POOL[oi];
          f3 = f3i[2:0];
          f7 = (f7i != 0) ? `F7_SUB : `F7_ADD;
          check(op, f3, f7);
        end
      end
    end

    $display("=========================================");
    $display("control_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) $display("OVERALL: PASS");
    else $display("OVERALL: FAIL (%0d failing)", fail_count);
    $display("=========================================");
    if (fail_count != 0) $fatal(1, "control_tb: %0d checks failed", fail_count);
    $finish;
  end

endmodule : control_tb
