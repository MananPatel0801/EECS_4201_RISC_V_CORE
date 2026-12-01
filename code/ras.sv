/*
 * Module: ras
 *
 * Description: Return-address stack for the Stage 4 branch predictor.
 * When a call (JAL/JALR with rd = x1 or x5) resolves in EX, its return
 * address (call PC + 4) is pushed. When a return resolves in EX, the top
 * entry is popped. Fetch reads the top entry to predict where a return
 * instruction will jump, because a return's target depends on which call
 * site it came from, which a BTB cannot remember.
 *
 * Owner: Manan Patel
 *
 * Behaviour (agreed in bp_pkg.sv):
 *   - Reset: empty (valid_o = 0).
 *   - Push: the new address becomes the top.
 *   - Pop:  the entry below becomes the top. Pop on empty does nothing.
 *   - Push on full: the oldest entry is overwritten (the stack is a circular
 *     buffer, so the deepest call is forgotten, not the most recent one).
 *   - Push and pop in the same cycle: pop then push, so the top entry is
 *     replaced and the depth does not change. On an empty stack this acts
 *     as a plain push.
 *   - top_o / valid_o are combinational reads of the current state, so a
 *     push or pop applied this cycle is only visible after the next rising
 *     edge (read-old-value rule).
 *   - Updates come from EX only, so wrong-path instructions that get flushed
 *     before EX can never corrupt the stack.
 *
 * Inputs:
 * 1) clk
 * 2) rst            active-high synchronous reset
 * 3) push_i         a call resolved in EX
 * 4) push_addr_i    return address to save (call PC + 4)
 * 5) pop_i          a return resolved in EX
 * Outputs:
 * 1) valid_o        stack is not empty
 * 2) top_o          predicted return address (top entry)
 */
`include "bp_pkg.sv"

module ras
  import bp_pkg::*;
#(
    parameter int unsigned DEPTH = bp_pkg::RAS_DEPTH  // power of two, at least 2
) (
    input  logic        clk,
    input  logic        rst,
    output logic        valid_o,
    output logic [31:0] top_o,
    input  logic        push_i,
    input  logic [31:0] push_addr_i,
    input  logic        pop_i
);

  // DEPTH must be a power of two and at least 2: the pointer wrap-around
  // below relies on a power of two, and a 1-entry stack has no room for the
  // pointer to move. Stop at elaboration instead of misbehaving silently.
  if (DEPTH < 2 || (DEPTH & (DEPTH - 1)) != 0) begin : g_depth_check
    $error("ras: DEPTH (%0d) must be a power of two and at least 2", DEPTH);
  end

  // Pointer width: enough bits to index DEPTH entries. Because DEPTH is a
  // power of two, adding or subtracting 1 wraps around for free.
  localparam int unsigned PTR_W = $clog2(DEPTH);
  // Count goes from 0 to DEPTH inclusive, so it needs one more value.
  localparam int unsigned CNT_W = $clog2(DEPTH + 1);
  localparam logic [CNT_W-1:0] DEPTH_CNT = CNT_W'(DEPTH);

  logic [31:0]      stack_q [DEPTH];  // the entries
  logic [PTR_W-1:0] top_q;            // index of the current top entry
  logic [CNT_W-1:0] count_q;          // number of valid entries (0..DEPTH)

  // ---------------- Read side (used by fetch, combinational) ----------------
  assign valid_o = (count_q != '0);
  assign top_o   = stack_q[top_q];

  // ---------------- Update side (driven from EX, on the clock edge) ----------------
  always_ff @(posedge clk) begin : ras_update
    if (rst) begin
      // Start with top one slot "below" entry 0, so the first push lands in
      // entry 0. Clearing the entries is not needed for correctness (count
      // says they are invalid), but it keeps X's out of the waveform.
      top_q   <= '1;
      count_q <= '0;
      for (int i = 0; i < int'(DEPTH); i++) begin
        stack_q[i] <= '0;
      end
    end else if (push_i && pop_i && (count_q != '0)) begin
      // Pop then push on a non-empty stack: replace the top, depth unchanged.
      stack_q[top_q] <= push_addr_i;
    end else if (push_i) begin
      // Plain push (also covers push+pop on an empty stack). Moving the
      // pointer up and writing there overwrites the oldest entry when full.
      top_q                   <= top_q + 1'b1;
      stack_q[top_q + 1'b1]   <= push_addr_i;
      if (count_q != DEPTH_CNT) begin
        count_q <= count_q + 1'b1;
      end
    end else if (pop_i && (count_q != '0)) begin
      // Plain pop: the entry below becomes the top. Ignored when empty so a
      // stray return can never make count wrap around.
      top_q   <= top_q - 1'b1;
      count_q <= count_q - 1'b1;
    end
  end

`ifndef SYNTHESIS
  // Simulation-only check: the depth can never exceed the stack size.
  always_ff @(posedge clk) begin : chk_count_range
    if (!rst) begin
      assert (count_q <= DEPTH_CNT)
      else $error("ras: count %0d exceeds DEPTH %0d", count_q, DEPTH);
    end
  end
`endif

endmodule : ras
