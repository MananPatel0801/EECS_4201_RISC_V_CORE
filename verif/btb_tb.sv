/*
 * Self-checking standalone BTB tests. Run: make tb-btb_tb -C verif/
 *
 * Each btb_case drives one BTB instance and compares every output against a
 * small reference model kept in the testbench (valid/tag/target/kind per
 * entry, computed with plain arithmetic rather than the DUT's bit slices).
 * btb_tb runs the case at several table sizes and tag widths.
 *
 * Timing convention (same as tb_template): inputs change on the falling edge,
 * combinational outputs are checked before the rising edge, and clocked
 * updates are checked just after it.
 *
 * Keep the relative include: tb-% does not supply -I code/.
 */
`timescale 1ns/1ps
`include "../code/bp_pkg.sv"

module btb_case #(
    parameter int unsigned ENTRIES = bp_pkg::BTB_ENTRIES,
    parameter int unsigned TAG_W   = bp_pkg::BTB_TAG_BITS
)(output logic done_o);
    import bp_pkg::*;

    localparam int unsigned IDX_W = (ENTRIES > 1) ? $clog2(ENTRIES) : 0;

    // ---------------- DUT ----------------
    logic clk = 1'b0;
    logic rst = 1'b0;
    logic [31:0] lookup_pc_i = '0, upd_pc_i = '0, upd_target_i = '0;
    logic        upd_valid_i = 1'b0;
    br_kind_e    upd_kind_i  = BR_COND;
    logic        hit_o;
    logic [31:0] target_o;
    br_kind_e    kind_o;

    btb #(.ENTRIES(ENTRIES), .TAG_W(TAG_W)) dut (.*);
    always #5 clk = ~clk;

    // ---------------- Reference model ----------------
    bit          m_valid  [ENTRIES];
    int unsigned m_tag    [ENTRIES];
    logic [31:0] m_target [ENTRIES];
    br_kind_e    m_kind   [ENTRIES];

    function automatic int unsigned index_of(input logic [31:0] pc);
        return (pc >> 2) % ENTRIES;
    endfunction

    function automatic int unsigned tag_of(input logic [31:0] pc);
        return (pc >> (2 + IDX_W)) % (1 << TAG_W);
    endfunction

    function automatic bit model_hit(input logic [31:0] pc);
        return m_valid[index_of(pc)] && (m_tag[index_of(pc)] == tag_of(pc));
    endfunction

    // ---------------- Result bookkeeping ----------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
        if (got === exp) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("FAIL  BTB[%0d,tag%0d] %-44s pc=%h got=%h expected=%h",
                     ENTRIES, TAG_W, name, lookup_pc_i, got, exp);
        end
    endtask

    // Check hit for the current lookup PC, and target/kind when it hits.
    task automatic check_lookup(input string name);
        bit exp_hit;
        exp_hit = model_hit(lookup_pc_i);
        check({name, ": hit"}, 32'(hit_o), 32'(exp_hit));
        if (exp_hit) begin
            check({name, ": target"}, target_o, m_target[index_of(lookup_pc_i)]);
            check({name, ": kind"},   32'(kind_o), 32'(m_kind[index_of(lookup_pc_i)]));
        end
    endtask

    // One clock cycle: apply inputs at the falling edge, check the lookup
    // before the rising edge (must still show the OLD entry), update the
    // model at the edge, then check the lookup again after it.
    task automatic cycle(input logic reset_v, input logic valid_v,
                         input logic [31:0] upd_pc, input logic [31:0] upd_target,
                         input br_kind_e upd_kind, input logic [31:0] lookup_pc);
        @(negedge clk);
        rst          = reset_v;
        upd_valid_i  = valid_v;
        upd_pc_i     = upd_pc;
        upd_target_i = upd_target;
        upd_kind_i   = upd_kind;
        lookup_pc_i  = lookup_pc;
        #1 check_lookup("before edge (read-old-value)");
        @(posedge clk);
        if (reset_v) begin
            for (int i = 0; i < ENTRIES; i++) m_valid[i] = 0;
        end else if (valid_v) begin
            m_valid[index_of(upd_pc)]  = 1;
            m_tag[index_of(upd_pc)]    = tag_of(upd_pc);
            m_target[index_of(upd_pc)] = {upd_target[31:2], 2'b00};
            m_kind[index_of(upd_pc)]   = upd_kind;
        end
        #1 check_lookup("after edge");
    endtask

    // Look up one PC per index (with the given tag bits), one per cycle with
    // the same timing as cycle(): set the PC at the falling edge, check
    // before the rising edge. Update and reset are off, so the edges in
    // between leave the table unchanged.
    task automatic scan_table(input logic [31:0] high_bits);
        upd_valid_i = 1'b0;
        rst = 1'b0;
        for (int i = 0; i < ENTRIES; i++) begin
            @(negedge clk);
            lookup_pc_i = high_bits | 32'(i * 4);
            #1 check_lookup("table scan");
        end
    endtask

    // A PC with the given index and tag (address bits above the tag are 0).
    function automatic logic [31:0] pc_at(input int unsigned idx, input int unsigned tag);
        return (32'(tag) << (2 + IDX_W)) | 32'(idx * 4);
    endfunction

    logic [31:0] random_state = 32'h4201_b7b0;
    function automatic logic [31:0] next_random();
        random_state = random_state ^ (random_state << 13);
        random_state = random_state ^ (random_state >> 17);
        random_state = random_state ^ (random_state << 5);
        return random_state;
    endfunction

    initial begin : test_main
        logic [31:0] a, b;
        done_o = 1'b0;

        // ---- Reset: every entry is invalid, so every lookup misses.
        cycle(1, 0, 0, 0, BR_COND, 0);
        scan_table(32'h0000_0000);
        scan_table(32'h0100_0000);

        // ---- Fill every entry: a taken update makes that PC hit with the
        // stored target and kind, and the same-cycle lookup still misses.
        for (int i = 0; i < int'(ENTRIES); i++) begin
            a = pc_at(i, 1);
            cycle(0, 1, a, a + 32'h100 + 32'(i * 8), br_kind_e'(i % 4), a);
        end
        scan_table(pc_at(0, 1));

        // ---- A disabled update (upd_valid_i = 0) changes nothing.
        a = pc_at(0, 1);
        cycle(0, 0, a, 32'hDEAD_BEE0, BR_RET, a);

        // ---- Tag mismatch: same index, different tag misses (no false hit).
        b = pc_at(0, 2);
        cycle(0, 0, 0, 0, BR_COND, b);

        // ---- Direct-mapped replacement: writing the second PC evicts the
        // first, so the old PC now misses and the new one hits.
        cycle(0, 1, b, 32'h0200_0040, BR_JAL, b);
        cycle(0, 0, 0, 0, BR_COND, a);
        cycle(0, 0, 0, 0, BR_COND, b);

        // ---- Overwrite with the same PC updates target and kind in place.
        cycle(0, 1, b, 32'h0300_0080, BR_JALR, b);

        // ---- Lookup ignores PC[1:0]; stored targets drop bits [1:0].
        cycle(0, 1, a, 32'h0400_00C3, BR_COND, a | 32'h3);
        cycle(0, 0, 0, 0, BR_COND, a | 32'h2);

        // ---- Aliasing: PCs that differ only above the tag share an entry.
        cycle(0, 0, 0, 0, BR_COND, a | (32'h1 << (2 + IDX_W + TAG_W)));

        // ---- Reset wins over a valid update at the same edge, and clears all.
        cycle(1, 1, a, 32'h0500_0000, BR_JAL, a);
        scan_table(pc_at(0, 1));

        // ---- Random traffic against the model: independent read and write
        // addresses, a narrow address range so hits and evictions are common.
        repeat (1000) begin
            logic [31:0] ctl, wpc, rpc, tgt;
            ctl = next_random();
            wpc = next_random() & 32'h0000_3FFC;
            rpc = (ctl[3]) ? wpc : (next_random() & 32'h0000_3FFC);
            tgt = next_random();
            cycle(ctl[15:8] == 0, ctl[0], wpc, tgt, br_kind_e'(ctl[5:4]), rpc);
        end
        scan_table(32'h0000_0000);

        $display("BTB[%0d,tag%0d]: %0d/%0d PASSED", ENTRIES, TAG_W,
                 pass_count, pass_count + fail_count);
        done_o = 1'b1;
    end
endmodule : btb_case

module btb_tb;
    int pass_count = 0;
    int fail_count = 0;
    logic done_default, done_two, done_sixteen, done_sixtyfour;

    // Default size from bp_pkg, plus the edge sizes the sweep may use.
    // 2 is the smallest table btb.sv allows.
    btb_case                              default_case   (.done_o(done_default));
    btb_case #(.ENTRIES(2),  .TAG_W(4))   two_case       (.done_o(done_two));
    btb_case #(.ENTRIES(16), .TAG_W(4))   sixteen_case   (.done_o(done_sixteen));
    btb_case #(.ENTRIES(64), .TAG_W(12))  sixtyfour_case (.done_o(done_sixtyfour));

    initial begin
        $dumpfile("btb_tb.vcd");
        $dumpvars(0, btb_tb);
        wait (done_default && done_two && done_sixteen && done_sixtyfour);
        pass_count = default_case.pass_count +
                     two_case.pass_count + sixteen_case.pass_count +
                     sixtyfour_case.pass_count;
        fail_count = default_case.fail_count +
                     two_case.fail_count + sixteen_case.fail_count +
                     sixtyfour_case.fail_count;
        $display("=========================================");
        $display("btb_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
        if (fail_count == 0) begin
            $display("OVERALL: PASS");
            $display("=========================================");
            $finish;
        end else begin
            $display("OVERALL: FAIL (%0d failing)", fail_count);
            $display("=========================================");
            $fatal(1, "btb_tb: %0d check(s) failed", fail_count);
        end
    end

    // Stop a hung test instead of letting it run forever.
    initial begin : watchdog
        #1000000;
        $display("OVERALL: FAIL (watchdog timeout)");
        $fatal(1, "btb_tb: timeout");
    end
endmodule : btb_tb
