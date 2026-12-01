/*
 * Unit testbench: register_file
 *
 * Self-checking, directed: verifies the write-first read bypass and that it
 * only fires under the same enable as the array write (not in reset,
 * regwren set, rd not x0). A read of the register being written in the same
 * cycle must return the new data; a bubble (regwren low, stale rd) or a
 * write to x0 must never forward. Stored values are read back through the
 * read ports with regwren low, so no bypass can mask the array contents.
 *
 * With -DWF_EN=0 the bypass is off: the same reads must return the old array
 * value instead, and every no-bypass check is unchanged.
 *
 * Run with: make tb-register_file_tb -C verif/
 */
`include "register_file.sv"

`timescale 1ns/1ps

module register_file_tb;

  localparam int DWIDTH = 32;
  localparam logic [DWIDTH-1:0] SP_RESET = 32'h01100000;

  logic clk = 0;
  logic rst = 0;
  logic [4:0] rs1, rs2, rd;
  logic [DWIDTH-1:0] datawb;
  logic regwren;
  logic [DWIDTH-1:0] rs1data, rs2data;

  register_file #(
      .DWIDTH(DWIDTH)
  ) hut (
      .clk(clk),
      .rst(rst),
      .rs1_i(rs1),
      .rs2_i(rs2),
      .rd_i(rd),
      .datawb_i(datawb),
      .regwren_i(regwren),
      .rs1data_o(rs1data),
      .rs2data_o(rs2data)
  );

  localparam bit WF = (`WF_EN != 0);

  // Expected same-cycle read of the register being written: the new data with
  // write-first, the old array value without it.
  function automatic logic [DWIDTH-1:0] wf(logic [DWIDTH-1:0] new_v, logic [DWIDTH-1:0] old_v);
    return WF ? new_v : old_v;
  endfunction

  int pass_count = 0;
  int fail_count = 0;

  task automatic expect_eq(string label, logic [DWIDTH-1:0] got, logic [DWIDTH-1:0] exp);
    if (got === exp) begin
      pass_count++;
      $display("PASS [%0s]: %h", label, got);
    end else begin
      fail_count++;
      $display("FAIL [%0s]: got=%h expected=%h", label, got, exp);
    end
  endtask

  // Drive this cycle's inputs while clk is low and let the read ports settle.
  task automatic drive(logic r, logic we, logic [4:0] d, logic [DWIDTH-1:0] data,
                       logic [4:0] s1, logic [4:0] s2);
    rst = r;
    regwren = we;
    rd = d;
    datawb = data;
    rs1 = s1;
    rs2 = s2;
    #1;
  endtask

  task automatic tick();
    clk = 1;
    #1;
    clk = 0;
    #1;
  endtask

  // Read a stored register through rs1 with no write in flight.
  task automatic stored(string label, logic [4:0] r, logic [DWIDTH-1:0] exp);
    drive(1'b0, 1'b0, 5'd0, '0, r, 5'd0);
    expect_eq(label, rs1data, exp);
  endtask

  initial begin
    $dumpfile("register_file_tb.vcd");
    $dumpvars(0, register_file_tb);

    // Reset, then preload x5/x6/x7 with known values.
    drive(1'b1, 1'b0, 5'd0, '0, 5'd0, 5'd0);
    tick();
    drive(1'b0, 1'b1, 5'd5, 32'h0000_0005, 5'd0, 5'd0); tick();
    drive(1'b0, 1'b1, 5'd6, 32'h0000_0006, 5'd0, 5'd0); tick();
    drive(1'b0, 1'b1, 5'd7, 32'h0000_0007, 5'd0, 5'd0); tick();

    // 1) rs1 == rd with regwren: bypass returns datawb this cycle, array holds it after the edge.
    drive(1'b0, 1'b1, 5'd5, 32'hA1A1_A1A1, 5'd5, 5'd6);
    expect_eq("1 rs1 bypass", rs1data, wf(32'hA1A1_A1A1, 32'h0000_0005));
    expect_eq("1 rs2 unaffected (x6)", rs2data, 32'h0000_0006);
    tick();
    stored("1 x5 written", 5'd5, 32'hA1A1_A1A1);

    // 2a) rs2 == rd with regwren.
    drive(1'b0, 1'b1, 5'd5, 32'hB2B2_B2B2, 5'd6, 5'd5);
    expect_eq("2a rs2 bypass", rs2data, wf(32'hB2B2_B2B2, 32'hA1A1_A1A1));
    expect_eq("2a rs1 unaffected (x6)", rs1data, 32'h0000_0006);
    tick();
    stored("2a x5 written", 5'd5, 32'hB2B2_B2B2);

    // 2b) rs1 == rs2 == rd with regwren.
    drive(1'b0, 1'b1, 5'd5, 32'hC3C3_C3C3, 5'd5, 5'd5);
    expect_eq("2b rs1 bypass", rs1data, wf(32'hC3C3_C3C3, 32'hB2B2_B2B2));
    expect_eq("2b rs2 bypass", rs2data, wf(32'hC3C3_C3C3, 32'hB2B2_B2B2));
    tick();
    stored("2b x5 written", 5'd5, 32'hC3C3_C3C3);

    // 3) Bubble in W with a stale rd: regwren low must neither forward nor write.
    drive(1'b0, 1'b0, 5'd5, 32'hDEAD_BEEF, 5'd5, 5'd5);
    expect_eq("3 rs1 old x5 (no bypass)", rs1data, 32'hC3C3_C3C3);
    expect_eq("3 rs2 old x5 (no bypass)", rs2data, 32'hC3C3_C3C3);
    tick();
    stored("3 x5 unchanged", 5'd5, 32'hC3C3_C3C3);

    // 4) Write to x0: never forwards, x0 stays zero.
    drive(1'b0, 1'b1, 5'd0, 32'hFFFF_FFFF, 5'd0, 5'd0);
    expect_eq("4 rs1 x0 reads 0", rs1data, 32'h0000_0000);
    expect_eq("4 rs2 x0 reads 0", rs2data, 32'h0000_0000);
    tick();
    stored("4 x0 still 0", 5'd0, 32'h0000_0000);

    // 5) Write to x5 while reading x6/x7: no forwarding to non-matching ports.
    drive(1'b0, 1'b1, 5'd5, 32'hE4E4_E4E4, 5'd6, 5'd7);
    expect_eq("5 rs1 x6", rs1data, 32'h0000_0006);
    expect_eq("5 rs2 x7", rs2data, 32'h0000_0007);
    tick();
    stored("5 x5 written", 5'd5, 32'hE4E4_E4E4);

    // 6) Reset with a write pending: no bypass, then every register is
    //    cleared except sp (x2), which takes its reset value.
    drive(1'b1, 1'b1, 5'd5, 32'hF5F5_F5F5, 5'd5, 5'd5);
    expect_eq("6 rs1 no bypass in reset", rs1data, 32'hE4E4_E4E4);
    expect_eq("6 rs2 no bypass in reset", rs2data, 32'hE4E4_E4E4);
    tick();
    for (int i = 0; i < 32; i++) begin
      stored($sformatf("6 x%0d after reset", i), 5'(i), (i == 2) ? SP_RESET : '0);
    end

    // 7) Back-to-back writes to x5: each cycle's read sees that cycle's datawb.
    drive(1'b0, 1'b1, 5'd5, 32'h1111_1111, 5'd5, 5'd5);
    expect_eq("7 cycle 1 rs1", rs1data, wf(32'h1111_1111, 32'h0000_0000));
    expect_eq("7 cycle 1 rs2", rs2data, wf(32'h1111_1111, 32'h0000_0000));
    tick();
    drive(1'b0, 1'b1, 5'd5, 32'h2222_2222, 5'd5, 5'd5);
    expect_eq("7 cycle 2 rs1", rs1data, wf(32'h2222_2222, 32'h1111_1111));
    expect_eq("7 cycle 2 rs2", rs2data, wf(32'h2222_2222, 32'h1111_1111));
    tick();
    drive(1'b0, 1'b1, 5'd5, 32'h3333_3333, 5'd5, 5'd5);
    expect_eq("7 cycle 3 rs1", rs1data, wf(32'h3333_3333, 32'h2222_2222));
    expect_eq("7 cycle 3 rs2", rs2data, wf(32'h3333_3333, 32'h2222_2222));
    tick();
    stored("7 x5 holds last write", 5'd5, 32'h3333_3333);

    $display("=========================================");
    $display("register_file_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
    if (fail_count == 0) $display("OVERALL: PASS");
    else $display("OVERALL: FAIL (%0d failing)", fail_count);
    $display("=========================================");
    if (fail_count != 0) $fatal(1, "register_file_tb: %0d checks failed", fail_count);
    $finish;
  end

endmodule : register_file_tb
