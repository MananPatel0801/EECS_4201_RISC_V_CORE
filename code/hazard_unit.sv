/*
 * Module: hazard_unit
 *
 * Description: Detects the one data hazard that cannot be resolved by
 * forwarding alone and therefore requires a one-cycle stall of
 * fetch/decode: the load-use hazard. The instruction in execute is a load,
 * and decode needs its destination register this cycle. The loaded value
 * does not exist yet (it only appears at the end of the memory stage), so
 * no forwarding path can supply it in time for decode's consumer to enter
 * execute next cycle.
 *
 * A writeback/decode same-cycle read needs no stall: the register file is
 * write-first, so decode already sees the value writeback is committing.
 *
 * Inputs:
 * 1) 5-bit decode stage source register 1 d_rs1_i
 * 2) 5-bit decode stage source register 2 d_rs2_i
 * 3) 5-bit execute stage destination register d_x_rd_i
 * 4) execute stage instruction is a load d_x_memren_i
 *
 * Outputs:
 * 1) load-use hazard detected load_use_o
 */
`include "constants.svh"

module hazard_unit (
    input logic [4:0] d_rs1_i,
    input logic [4:0] d_rs2_i,
    input logic [4:0] d_x_rd_i,
    input logic d_x_memren_i,
    output logic load_use_o
);

    // A destination of x0 is never actually written, so it can never hazard.
    assign load_use_o = d_x_memren_i && (d_x_rd_i != 5'd0) &&
                         ((d_x_rd_i == d_rs1_i) || (d_x_rd_i == d_rs2_i));

endmodule : hazard_unit
