/*
 * Unit testbench: ras (code/ras.sv)
 *
 * Self-checking testbench for the return-address stack. Covers reset,
 * push/pop order, pop on empty, overflow (oldest entry dropped), push and
 * pop in the same cycle (empty and non-empty), the read-old-value rule for top
 * and valid, and reset in the middle of a run.
 * Written for any power-of-two DEPTH (default bp_pkg::RAS_DEPTH = 4).
 *
 * Owner: Manan Patel
 * Run with: make tb-ras_tb -C verif/
 */

// The tb-% target finds modules in code/ but not packages: include it first.
`include "bp_pkg.sv"

`timescale 1ns/1ps

module ras_tb;
  import bp_pkg::*;

  localparam int unsigned DEPTH = RAS_DEPTH;

  // ---------------- Clock and reset ----------------
  logic clk = 1'b0;
  logic rst = 1'b1;
  always #1 clk = ~clk;

  // ---------------- DUT signals ----------------
  logic        valid;
  logic [31:0] top;
  logic        push = 1'b0;
  logic [31:0] push_addr = '0;
  logic        pop = 1'b0;

  ras #(.DEPTH(DEPTH)) dut (
      .clk        (clk),
      .rst        (rst),
      .valid_o    (valid),
      .top_o      (top),
      .push_i     (push),
      .push_addr_i(push_addr),
      .pop_i      (pop)
  );

  // ---------------- Result bookkeeping ----------------
  int pass_count = 0;
  int fail_count = 0;

  task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
    if (got === exp) begin
      pass_count++;
      $display("PASS  %-52s got=%h", name, got);
    end else begin
      fail_count++;
      $display("FAIL  %-52s got=%h expected=%h", name, got, exp);
    end
  endtask

  task automatic reset_dut();
    rst = 1'b1;
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;
  endtask

  task automatic step();
    @(posedge clk);
    @(negedge clk);
  endtask

  // One-cycle operations, applied on a falling edge and cleared afterwards.
  task automatic do_push(input logic [31:0] addr);
    push = 1'b1; push_addr = addr; pop = 1'b0;
    step();
    push = 1'b0;
  endtask

  task automatic do_pop();
    pop = 1'b1; push = 1'b0;
    step();
    pop = 1'b0;
  endtask

  task automatic do_push_pop(input logic [31:0] addr);
    push = 1'b1; pop = 1'b1; push_addr = addr;
    step();
    push = 1'b0; pop = 1'b0;
  endtask

  // ---------------- Tests ----------------
  initial begin : test_main
    $dumpfile("ras_tb.vcd");
    $dumpvars(0, ras_tb);

    reset_dut();

    // ---- Test 1: reset leaves the stack empty.
    // Proves fetch will not use a stale return address right after reset.
    #0 check("reset: valid is 0", 32'(valid), 32'd0);

    // ---- Test 2: pushes stack up, pops come back in reverse order (LIFO).
    // Proves nested calls return to the right places: inner first, outer last.
    do_push(32'h0100_0010);
    check("push A: valid is 1", 32'(valid), 32'd1);
    check("push A: top is A", top, 32'h0100_0010);
    do_push(32'h0100_0020);
    check("push B: top is B", top, 32'h0100_0020);
    do_pop();
    check("pop: top is back to A", top, 32'h0100_0010);
    check("pop: still valid", 32'(valid), 32'd1);
    do_pop();
    check("pop again: stack is empty", 32'(valid), 32'd0);

    // ---- Test 3: popping an empty stack does nothing.
    // Proves a return with no matching call (for example main's final ret)
    // cannot underflow the count and leave garbage that looks valid.
    do_pop();
    do_pop();
    check("pop on empty: still empty", 32'(valid), 32'd0);
    do_push(32'h0100_0030);
    check("push after empty pops: top is C", top, 32'h0100_0030);
    do_pop();
    check("pop: empty again (count did not wrap)", 32'(valid), 32'd0);

    // ---- Test 4: pushing past DEPTH drops the oldest entry, keeps the newest.
    // Proves deep recursion still predicts the most recent DEPTH returns.
    for (int i = 0; i <= int'(DEPTH); i++) begin  // DEPTH + 1 pushes
      do_push(32'h0200_0000 + 32'(i * 4));
    end
    check("overflow: top is the newest push", top, 32'h0200_0000 + 32'(DEPTH * 4));
    for (int i = int'(DEPTH); i >= 1; i--) begin  // the newest DEPTH entries
      check($sformatf("overflow: pop order entry %0d", i), top, 32'h0200_0000 + 32'(i * 4));
      do_pop();
    end
    check("overflow: oldest push was dropped, stack empty", 32'(valid), 32'd0);

    // ---- Test 5: push and pop in the same cycle on a non-empty stack.
    // Proves the top is replaced and the depth is unchanged.
    do_push(32'h0300_0010);  // X
    do_push(32'h0300_0020);  // Y
    do_push_pop(32'h0300_0030);  // Z replaces Y
    check("push+pop: top is Z", top, 32'h0300_0030);
    do_pop();
    check("push+pop: entry below is still X", top, 32'h0300_0010);
    do_pop();
    check("push+pop: depth unchanged, now empty", 32'(valid), 32'd0);

    // ---- Test 6: push and pop in the same cycle on an empty stack.
    // Proves it behaves as a plain push instead of losing the address.
    do_push_pop(32'h0400_0010);
    check("push+pop on empty: valid is 1", 32'(valid), 32'd1);
    check("push+pop on empty: top is the pushed address", top, 32'h0400_0010);
    do_pop();
    check("push+pop on empty: one entry, now empty", 32'(valid), 32'd0);

    // ---- Test 7: read-old-value rule.
    // Proves fetch sees the stack as it was at the start of the cycle while a
    // push or pop is being applied, and the change only after the clock edge.
    do_push(32'h0500_0010);
    push = 1'b1; push_addr = 32'h0500_0020;
    #0 check("during push: top still shows old value", top, 32'h0500_0010);
    step(); push = 1'b0;
    check("after the edge: top shows new value", top, 32'h0500_0020);
    pop = 1'b1;
    #0 check("during pop: top still shows old value", top, 32'h0500_0020);
    step(); pop = 1'b0;
    check("after the edge: top shows entry below", top, 32'h0500_0010);

    // ---- Test 8: reset in the middle of a run empties the stack.
    // Proves a reset while entries are held clears the count, so fetch cannot
    // use return addresses left over from before the reset.
    do_push(32'h0600_0010);
    do_push(32'h0600_0020);
    do_push(32'h0600_0030);
    check("before mid-run reset: valid is 1", 32'(valid), 32'd1);
    rst = 1'b1;
    step();
    rst = 1'b0;
    check("after mid-run reset: valid is 0", 32'(valid), 32'd0);
    do_pop();
    check("pop after mid-run reset: ignored, still empty", 32'(valid), 32'd0);
    do_push(32'h0600_0040);
    check("push after mid-run reset: top is the pushed address", top, 32'h0600_0040);
    check("push after mid-run reset: valid is 1", 32'(valid), 32'd1);

    // ---- Test 9: valid follows the read-old-value rule.
    // Proves fetch sees valid as it was at the start of the cycle: a push on
    // an empty stack or a pop of the last entry only changes valid after the
    // clock edge, never during the cycle it is applied.
    do_pop();
    check("before push on empty: stack is empty", 32'(valid), 32'd0);
    push = 1'b1; push_addr = 32'h0700_0010;
    #0 check("during push on empty: valid still 0", 32'(valid), 32'd0);
    step(); push = 1'b0;
    check("after the edge: valid is 1", 32'(valid), 32'd1);
    check("after the edge: top is the pushed address", top, 32'h0700_0010);
    pop = 1'b1;
    #0 check("during pop of last entry: valid still 1", 32'(valid), 32'd1);
    step(); pop = 1'b0;
    check("after the edge: valid is 0", 32'(valid), 32'd0);

    // ---------------- Summary ----------------
    $display("=========================================");
    $display("ras_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) begin
      $display("OVERALL: PASS");
      $display("=========================================");
      $finish;
    end else begin
      $display("OVERALL: FAIL (%0d failing)", fail_count);
      $display("=========================================");
      $fatal(1, "ras_tb: %0d check(s) failed", fail_count);
    end
  end

  initial begin : watchdog
    #100000;
    $fatal(1, "ras_tb: timeout");
  end

endmodule : ras_tb
