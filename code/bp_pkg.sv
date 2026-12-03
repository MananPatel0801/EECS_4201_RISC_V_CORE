`ifndef BP_PKG_SV
`define BP_PKG_SV

/*
 * Package: bp_pkg
 *
 * Description: Shared interface contract for the Stage 4 branch predictor.
 * Every predictor module (bht, btb, ras, branch_predictor) and rv_core
 * imports this package, so all three tables agree on sizes, types and
 * port names before any of them is written.
 *
 * Owners: BHT - Kevin Wang, BTB - Kevin Garg, RAS - Manan Patel,
 *         branch_predictor top + pipeline integration - Kevin Garg.
 *
 * Changing anything in this file changes everyone's module: do it in a
 * reviewed PR and tell the team the same day.
 *
 * ------------------------------------------------------------------------
 * Conventions every module follows
 * ------------------------------------------------------------------------
 * - Clock and reset are named clk and rst (active-high, synchronous),
 *   matching the existing Stage 2 modules.
 * - Modules take full 32-bit PCs and compute their own index/tag. Since
 *   RV32I instructions are 4-byte aligned, PC[1:0] is always 0, so:
 *     index = pc[IDX_W+1 : 2]
 *     tag   = pc[IDX_W+TAG_W+1 : IDX_W+2]          (BTB only)
 *   where IDX_W = $clog2(ENTRIES).
 * - Lookups are combinational (same cycle as fetch). Updates happen on the
 *   rising clock edge. A lookup and an update to the same entry in the
 *   same cycle returns the OLD value (read-old-value rule).
 * - Only a real, resolved instruction in EX may update a table. Bubbles and
 *   squashed instructions must arrive with their valid/enable inputs low.
 *
 * ------------------------------------------------------------------------
 * Agreed module ports (implement exactly these names)
 * ------------------------------------------------------------------------
 * bht #(parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES)
 *   input  logic        clk, rst,
 *   input  logic [31:0] lookup_pc_i,   // IF: PC being fetched
 *   output logic        pred_taken_o,  // IF: MSB of the 2-bit counter
 *   input  logic        upd_valid_i,   // EX: a real conditional branch resolved
 *   input  logic [31:0] upd_pc_i,      // EX: PC of that branch
 *   input  logic        upd_taken_i    // EX: actual outcome (1 = taken)
 *   Reset: every counter = CTR_RESET (weakly not taken).
 *
 * btb #(parameter int unsigned ENTRIES = bp_pkg::BTB_ENTRIES,
 *       parameter int unsigned TAG_W   = bp_pkg::BTB_TAG_BITS)
 *   input  logic        clk, rst,
 *   input  logic [31:0] lookup_pc_i,   // IF
 *   output logic        hit_o,         // IF: valid entry with matching tag
 *   output logic [31:0] target_o,      // IF: stored target
 *   output br_kind_e    kind_o,        // IF: stored kind
 *   input  logic        upd_valid_i,   // EX: a real branch/jump was TAKEN
 *   input  logic [31:0] upd_pc_i,      // EX
 *   input  logic [31:0] upd_target_i,  // EX: actual target
 *   input  br_kind_e    upd_kind_i     // EX
 *   Reset: every valid bit = 0. Direct-mapped: a new entry overwrites the old.
 *
 * ras #(parameter int unsigned DEPTH = bp_pkg::RAS_DEPTH)
 *   input  logic        clk, rst,
 *   output logic        valid_o,       // IF: stack not empty
 *   output logic [31:0] top_o,         // IF: predicted return address
 *   input  logic        push_i,        // EX: a call resolved
 *   input  logic [31:0] push_addr_i,   // EX: return address (call PC + 4)
 *   input  logic        pop_i          // EX: a return resolved
 *   Reset: empty. Pop on empty does nothing. Push on full drops the oldest.
 *   Push and pop in the same cycle: pop, then push (top is replaced).
 *
 * gshare #(parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES,
 *          parameter int unsigned HIST    = bp_pkg::GHR_BITS)
 *   input  logic        clk, rst,
 *   input  logic [31:0] lookup_pc_i,   // IF: PC being fetched
 *   output logic        pred_taken_o,  // IF: MSB of counter[index ^ history]
 *   output ghr_t        ghr_o,         // IF: history used for this lookup
 *   input  logic        upd_valid_i,   // EX: a real conditional branch resolved
 *   input  logic [31:0] upd_pc_i,      // EX: PC of that branch
 *   input  logic        upd_taken_i,   // EX: actual outcome (1 = taken)
 *   input  ghr_t        upd_ghr_i      // EX: the ghr_o it was looked up with
 *   The global history register (GHR) shifts in each resolved outcome in EX
 *   (non-speculative), so wrong-path branches never touch it. The lookup
 *   history travels with the instruction (bp_pred_t.ghr -> bp_update_t.ghr)
 *   so the update trains the same counter the lookup read.
 *   Reset: every counter = CTR_RESET, history = 0. HIST = 0 is a plain BHT.
 *
 * branch_predictor (top, owned by Kevin Garg; instantiates the tables above)
 *   input  logic        clk, rst,
 *   input  logic [31:0] f_pc_i,        // IF: PC being fetched
 *   output bp_pred_t    f_pred_o,      // IF: prediction for f_pc_i
 *   input  bp_update_t  x_upd_i        // EX: resolved outcome
 *   Prediction rule:
 *     BTB hit and kind == BR_RET and RAS valid -> taken, target = RAS top
 *     BTB hit and kind == BR_JAL or BR_JALR    -> taken, target = BTB target
 *     BTB hit and kind == BR_COND              -> taken = BHT pred (or gshare pred
 *                                                 when USE_GSHARE = 1), target = BTB target
 *     BTB miss                                 -> not taken (fetch PC + 4)
 *   With BP_EN = 0 the top always predicts not taken, which must reproduce
 *   the Stage 2 baseline exactly.
 */

// Sizes can be changed per run for the design-progression sweep, e.g.
// make sim ... EXTRA_FLAGS="-DBP_BHT_ENTRIES=16". Defaults below.
`ifndef BP_BHT_ENTRIES
  `define BP_BHT_ENTRIES 32
`endif
`ifndef BP_BTB_ENTRIES
  `define BP_BTB_ENTRIES 32
`endif
`ifndef BP_BTB_TAG_BITS
  `define BP_BTB_TAG_BITS 8
`endif
`ifndef BP_RAS_DEPTH
  `define BP_RAS_DEPTH 4
`endif
`ifndef BP_ENABLE
  `define BP_ENABLE 1
`endif
`ifndef BP_RAS_ENABLE
  `define BP_RAS_ENABLE 1
`endif
`ifndef BP_GHR_BITS
  `define BP_GHR_BITS 2
`endif
`ifndef BP_USE_GSHARE
  `define BP_USE_GSHARE 0
`endif

package bp_pkg;

  // ---------------- Sizes ----------------
  parameter int unsigned BHT_ENTRIES  = `BP_BHT_ENTRIES;   // power of two
  parameter int unsigned BTB_ENTRIES  = `BP_BTB_ENTRIES;   // power of two
  parameter int unsigned BTB_TAG_BITS = `BP_BTB_TAG_BITS;  // partial tag width
  parameter int unsigned RAS_DEPTH    = `BP_RAS_DEPTH;     // power of two, at least 2
  parameter bit          BP_EN        = `BP_ENABLE;        // 0 = Stage 2 behaviour
  parameter bit          RAS_EN       = `BP_RAS_ENABLE;    // 0 = returns predicted from the BTB only
  parameter int unsigned GHR_BITS     = `BP_GHR_BITS;      // gshare history length, <= BHT_IDX_W when USE_GSHARE = 1
  parameter bit          USE_GSHARE   = `BP_USE_GSHARE;    // direction: 0 = BHT, 1 = gshare

  // ---------------- Derived widths ----------------
  localparam int unsigned BHT_IDX_W = $clog2(BHT_ENTRIES);
  localparam int unsigned BTB_IDX_W = $clog2(BTB_ENTRIES);
  localparam int unsigned RAS_PTR_W = (RAS_DEPTH > 1) ? $clog2(RAS_DEPTH) : 1;
  localparam int unsigned GHR_W     = (GHR_BITS > 0) ? GHR_BITS : 1;  // never 0 wide

  // Global branch history (gshare): bit 0 is the most recent outcome.
  typedef logic [GHR_W-1:0] ghr_t;

  // ---------------- 2-bit saturating counter ----------------
  // 00 strongly not taken, 01 weakly not taken,
  // 10 weakly taken,       11 strongly taken. Predict taken = MSB.
  localparam int unsigned CTR_W = 2;
  typedef logic [CTR_W-1:0] ctr_t;
  localparam ctr_t CTR_RESET = 2'b01;  // a cold table behaves like Stage 2
  localparam ctr_t CTR_MAX   = 2'b11;
  localparam ctr_t CTR_MIN   = 2'b00;

  // ---------------- Kind of control-flow instruction ----------------
  // Stored in the BTB so fetch knows how to use the entry.
  // BR_RET = JALR with rs1 = x1/x5 and rd != rs1 (RISC-V return hint). If rd
  // is the other link register it is also a call (pop then push).
  typedef enum logic [1:0] {
    BR_COND = 2'd0,  // BEQ/BNE/BLT/BGE/BLTU/BGEU
    BR_JAL  = 2'd1,  // JAL (always taken)
    BR_JALR = 2'd2,  // JALR that is not a return
    BR_RET  = 2'd3   // return: target comes from the RAS
  } br_kind_e;

  // ---------------- Prediction made in IF ----------------
  // Travels with the instruction through IF/ID and ID/EX so EX can check it.
  typedef struct packed {
    logic        taken;   // fetch went to target instead of PC + 4
    logic [31:0] target;  // predicted next PC when taken
    logic        hit;     // BTB hit (for statistics)
    ghr_t        ghr;     // gshare history this lookup used
  } bp_pred_t;

  // ---------------- Resolved outcome sent back from EX ----------------
  typedef struct packed {
    logic        valid;    // real control-flow instruction in EX (never a bubble)
    logic [31:0] pc;       // its PC
    br_kind_e    kind;     // what kind of instruction it is
    logic        taken;    // actual direction
    logic [31:0] target;   // actual target (meaningful when taken)
    logic        is_call;  // JAL/JALR with rd = x1 or x5 -> RAS push
    ghr_t        ghr;      // copied from bp_pred_t.ghr: gshare trains this index
  } bp_update_t;

  // Helper: is this register a link register (x1 = ra, x5 = t0)?
  function automatic logic is_link_reg(input logic [4:0] r);
    return (r == 5'd1) || (r == 5'd5);
  endfunction

endpackage : bp_pkg

`endif
