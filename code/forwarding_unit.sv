/*
 * Module: forwarding_unit
 *
 * Description: Resolves RAW hazards without stalling by forwarding a result
 * that is already computed further down the pipeline back to where it is
 * needed:
 *   - mx_bypass_*: the memory stage (the instruction that was in execute
 *     last cycle) forwards its ALU result into this cycle's execute stage.
 *   - wx_bypass_*: the writeback stage forwards its committed value into
 *     this cycle's execute stage, for producers that are two instructions
 *     back.
 *   - wm_bypass: the writeback stage forwards its committed value into the
 *     memory stage's store-data input, for a store whose data register was
 *     written by the instruction immediately ahead of it (so the writeback
 *     and the store's memory access land in the very same cycle).
 *
 * Inputs:
 * 1) 5-bit execute stage source register 1 d_x_rs1_i
 * 2) 5-bit execute stage source register 2 d_x_rs2_i
 * 3) 5-bit memory stage destination register x_m_rd_i
 * 4) memory stage writes the register file x_m_regwren_i
 * 5) 5-bit writeback stage destination register m_w_rd_i
 * 6) writeback stage writes the register file m_w_regwren_i
 * 7) 5-bit memory stage's own source register 2 (store data) x_m_rs2_i
 *
 * Outputs:
 * 1) forward memory stage result into execute rs1 mx_bypass_rs1_o
 * 2) forward memory stage result into execute rs2 mx_bypass_rs2_o
 * 3) forward writeback stage result into execute rs1 wx_bypass_rs1_o
 * 4) forward writeback stage result into execute rs2 wx_bypass_rs2_o
 * 5) forward writeback stage result into memory store data wm_bypass_o
 */
`include "constants.svh"

module forwarding_unit (
    input logic [4:0] d_x_rs1_i,
    input logic [4:0] d_x_rs2_i,
    input logic [4:0] x_m_rd_i,
    input logic x_m_regwren_i,
    input logic [4:0] m_w_rd_i,
    input logic m_w_regwren_i,
    input logic [4:0] x_m_rs2_i,
    output logic mx_bypass_rs1_o,
    output logic mx_bypass_rs2_o,
    output logic wx_bypass_rs1_o,
    output logic wx_bypass_rs2_o,
    output logic wm_bypass_o
);

    // Memory stage holds the most recently produced result, so it takes
    // priority over the older value sitting in writeback.
    assign mx_bypass_rs1_o = x_m_regwren_i && (x_m_rd_i != 5'd0) && (x_m_rd_i == d_x_rs1_i);
    assign mx_bypass_rs2_o = x_m_regwren_i && (x_m_rd_i != 5'd0) && (x_m_rd_i == d_x_rs2_i);

    assign wx_bypass_rs1_o = !mx_bypass_rs1_o && m_w_regwren_i && (m_w_rd_i != 5'd0) && (m_w_rd_i == d_x_rs1_i);
    assign wx_bypass_rs2_o = !mx_bypass_rs2_o && m_w_regwren_i && (m_w_rd_i != 5'd0) && (m_w_rd_i == d_x_rs2_i);

    assign wm_bypass_o = m_w_regwren_i && (m_w_rd_i != 5'd0) && (m_w_rd_i == x_m_rs2_i);

endmodule : forwarding_unit
