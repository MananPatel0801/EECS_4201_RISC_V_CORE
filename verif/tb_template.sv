/*
 * Unit testbench TEMPLATE for Stage 4 modules (bht, btb, ras, ...).
 *
 * How to use it:
 *   1. Copy this file to verif/<module>_tb.sv (for example verif/bht_tb.sv).
 *   2. Rename the module to <module>_tb and the dump file to <module>_tb.vcd.
 *   3. Replace every block marked EXAMPLE with your own DUT and test cases.
 *   4. Run with: make tb-<module>_tb -C verif/
 *
 * Team rules (playbook, section 7):
 *   - Self-checking: every check prints PASS or FAIL, and the run ends with
 *     a one-line summary. Nobody should need a waveform to know the result.
 *   - Every test case starts with a comment saying what it proves.
 *   - Cover: reset values, normal operation, edge cases (saturation, full or
 *     empty, tag miss, aliasing) and the same-cycle read/write rule.
 *
 * Timing convention used by the helper tasks:
 *   - Inputs are changed on the falling edge, so they are stable before the
 *     next rising edge.
 *   - Combinational outputs (lookups) are checked after a #0 settle, in the
 *     same cycle the inputs changed.
 *   - Clocked updates are visible one rising edge after they are applied.
 */

// The tb-% Makefile target finds modules in code/ automatically, but not
// packages, so the package is included explicitly (it must come first).
`include "bp_pkg.sv"

`timescale 1ns/1ps

module tb_template;
  import bp_pkg::*;

  // ---------------- Clock and reset ----------------
  logic clk = 1'b0;
  logic rst = 1'b1;
  always #1 clk = ~clk;

  // ---------------- DUT signals (EXAMPLE: replace) ----------------
  // logic [31:0] lookup_pc;
  // logic        pred_taken;
  // logic        upd_valid;
  // logic [31:0] upd_pc;
  // logic        upd_taken;

  // ---------------- DUT instance (EXAMPLE: replace) ----------------
  // bht #(.ENTRIES(BHT_ENTRIES)) dut (
  //   .clk          (clk),
  //   .rst          (rst),
  //   .lookup_pc_i  (lookup_pc),
  //   .pred_taken_o (pred_taken),
  //   .upd_valid_i  (upd_valid),
  //   .upd_pc_i     (upd_pc),
  //   .upd_taken_i  (upd_taken)
  // );

  // ---------------- Result bookkeeping ----------------
  int pass_count = 0;
  int fail_count = 0;

  // Compare one value against its expected value and record the result.
  // Widths up to 32 bits; wider values can be checked in pieces.
  task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
    if (got === exp) begin
      pass_count++;
      $display("PASS  %-48s got=%h", name, got);
    end else begin
      fail_count++;
      $display("FAIL  %-48s got=%h expected=%h", name, got, exp);
    end
  endtask

  // Hold reset for two rising edges, then release it on a falling edge.
  task automatic reset_dut();
    rst = 1'b1;
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;
  endtask

  // Advance one full cycle: past the next rising edge, back to a falling edge.
  task automatic step();
    @(posedge clk);
    @(negedge clk);
  endtask

  // ---------------- Tests ----------------
  initial begin : test_main
    $dumpfile("tb_template.vcd");
    $dumpvars(0, tb_template);

    reset_dut();

    // ---- EXAMPLE test 1: x1 and x5 are link registers, others are not.
    // Proves the RAS push/pop decode will treat ra and t0 as the spec says.
    check("is_link_reg(x1) is 1", 32'(is_link_reg(5'd1)), 32'd1);
    check("is_link_reg(x5) is 1", 32'(is_link_reg(5'd5)), 32'd1);
    check("is_link_reg(x0) is 0", 32'(is_link_reg(5'd0)), 32'd0);
    check("is_link_reg(x2) is 0", 32'(is_link_reg(5'd2)), 32'd0);

    // ---- EXAMPLE test 2: package constants agree with each other.
    // Proves a cold counter predicts not taken and index widths match sizes.
    check("CTR_RESET is weakly not taken (01)", 32'(CTR_RESET), 32'd1);
    check("CTR_RESET predicts not taken (MSB 0)", 32'(CTR_RESET[CTR_W-1]), 32'd0);
    check("2^BHT_IDX_W equals BHT_ENTRIES", 32'(1 << BHT_IDX_W), 32'(BHT_ENTRIES));
    check("2^BTB_IDX_W equals BTB_ENTRIES", 32'(1 << BTB_IDX_W), 32'(BTB_ENTRIES));

    // ---- EXAMPLE pattern for a clocked update (uncomment once the DUT exists).
    // Proves one taken update moves a cold counter from 01 to 10 (now predicts taken).
    // lookup_pc = 32'h0100_0040; upd_valid = 1'b0; #0;
    // check("cold entry predicts not taken", 32'(pred_taken), 32'd0);
    // upd_valid = 1'b1; upd_pc = 32'h0100_0040; upd_taken = 1'b1;
    // #0 check("same-cycle read still sees old value", 32'(pred_taken), 32'd0);
    // step(); upd_valid = 1'b0; #0;
    // check("after one taken update predicts taken", 32'(pred_taken), 32'd1);

    // ---------------- Summary ----------------
    $display("=========================================");
    $display("tb_template: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) begin
      $display("OVERALL: PASS");
      $display("=========================================");
      $finish;
    end else begin
      $display("OVERALL: FAIL (%0d failing)", fail_count);
      $display("=========================================");
      $fatal(1, "tb_template: %0d check(s) failed", fail_count);
    end
  end

  // Stop a hung test instead of letting it run forever.
  initial begin : watchdog
    #100000;
    $fatal(1, "tb_template: timeout");
  end

endmodule : tb_template
