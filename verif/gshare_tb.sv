/*
 * Self-checking standalone gshare tests. Run: make tb-gshare_tb -C verif/
 *
 * Each gshare_case drives one gshare instance and compares every output
 * against a reference model kept in the testbench (counters + history,
 * computed with plain arithmetic rather than the DUT's bit slices).
 * gshare_tb runs the case at several table sizes and history lengths,
 * including HIST = 0, where gshare must behave exactly like a plain BHT.
 *
 * Timing convention (same as tb_template): inputs change on the falling edge,
 * combinational outputs are checked before the rising edge, and clocked
 * updates are checked just after it.
 *
 * Keep the relative include: tb-% does not supply -I code/.
 */
`timescale 1ns/1ps
`include "../code/bp_pkg.sv"

module gshare_case #(
    parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES,
    parameter int unsigned HIST    = bp_pkg::GHR_BITS
)(output logic done_o);
    import bp_pkg::*;

    localparam int unsigned HW = (HIST > 0) ? HIST : 1;

    // ---------------- DUT ----------------
    logic clk = 1'b0;
    logic rst = 1'b0;
    logic [31:0]   lookup_pc_i = '0, upd_pc_i = '0;
    logic          upd_valid_i = 1'b0, upd_taken_i = 1'b0;
    logic [HW-1:0] upd_ghr_i = '0;
    logic          pred_taken_o;
    logic [HW-1:0] ghr_o;

    gshare #(.ENTRIES(ENTRIES), .HIST(HIST)) dut (.*);
    always #5 clk = ~clk;

    // ---------------- Reference model ----------------
    int          m_ctr [ENTRIES];   // 0..3
    int unsigned m_ghr;             // HIST bits, bit 0 = most recent

    function automatic int unsigned index_of(input logic [31:0] pc, input int unsigned hist);
        return ((pc >> 2) % ENTRIES) ^ (hist % ENTRIES);
    endfunction

    // ---------------- Result bookkeeping ----------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
        if (got === exp) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("FAIL  gshare[%0d,h%0d] %-40s pc=%h got=%h expected=%h",
                     ENTRIES, HIST, name, lookup_pc_i, got, exp);
        end
    endtask

    // The lookup must use the CURRENT history, and report it on ghr_o.
    task automatic check_lookup(input string name);
        check({name, ": pred"}, 32'(pred_taken_o),
              32'(m_ctr[index_of(lookup_pc_i, m_ghr)] >= 2));
        check({name, ": ghr_o"}, 32'(ghr_o), 32'(m_ghr));
    endtask

    // One clock cycle: inputs at the falling edge, lookup checked before the
    // rising edge (old values), model updated at the edge, checked after.
    task automatic cycle(input logic reset_v, input logic valid_v, input logic taken_v,
                         input logic [31:0] upd_pc, input int unsigned upd_hist,
                         input logic [31:0] lookup_pc);
        int idx;
        @(negedge clk);
        rst         = reset_v;
        upd_valid_i = valid_v;
        upd_taken_i = taken_v;
        upd_pc_i    = upd_pc;
        upd_ghr_i   = HW'(upd_hist);
        lookup_pc_i = lookup_pc;
        #1 check_lookup("before edge (read-old-value)");
        @(posedge clk);
        if (reset_v) begin
            for (int i = 0; i < ENTRIES; i++) m_ctr[i] = 1;
            m_ghr = 0;
        end else if (valid_v) begin
            // Train the counter selected by the CARRIED history, not m_ghr.
            idx = index_of(upd_pc, (HIST > 0) ? (upd_hist % (1 << HIST)) : 0);
            if (taken_v && m_ctr[idx] < 3) m_ctr[idx]++;
            if (!taken_v && m_ctr[idx] > 0) m_ctr[idx]--;
            if (HIST > 0) m_ghr = ((m_ghr << 1) | 32'(taken_v)) % (1 << HIST);
        end
        #1 check_lookup("after edge");
    endtask

    task automatic scan_table();
        upd_valid_i = 1'b0;
        rst = 1'b0;
        for (int i = 0; i < ENTRIES; i++) begin
            lookup_pc_i = 32'(i * 4);
            #0.001 check_lookup("table scan");
        end
    endtask

    logic [31:0] random_state = 32'h4201_6a5e;
    function automatic logic [31:0] next_random();
        random_state = random_state ^ (random_state << 13);
        random_state = random_state ^ (random_state >> 17);
        random_state = random_state ^ (random_state << 5);
        return random_state;
    endfunction

    initial begin : test_main
        int unsigned h;
        int correct;
        logic pred;
        done_o = 1'b0;

        // ---- Reset: every counter weakly not taken, history all zeros.
        cycle(1, 0, 0, 0, 0, 0);
        scan_table();

        // ---- History: each resolved branch shifts its outcome into bit 0,
        // the oldest bit falls off, and a disabled update does not shift.
        cycle(0, 1, 1, 32'h40, 0, 32'h40);
        cycle(0, 1, 0, 32'h40, 0, 32'h40);
        cycle(0, 1, 1, 32'h40, 0, 32'h40);
        cycle(0, 0, 1, 32'h40, 0, 32'h40);
        repeat (HIST + 1) cycle(0, 1, 1, 32'h44, 0, 32'h44);

        // ---- The update trains the counter chosen by the CARRIED history:
        // same PC, two different carried histories, two different counters.
        cycle(1, 0, 0, 0, 0, 0);
        repeat (2) cycle(0, 1, 1, 32'h80, 0, 32'h80);
        if (HIST > 0) repeat (2) cycle(0, 1, 0, 32'h80, 1, 32'h80);
        scan_table();

        // ---- Pattern learning: one branch that alternates T, N, T, N ...
        // Used the way the pipeline uses it: look up, carry ghr_o, then
        // update with it. With history it must end up predicting every
        // outcome correctly; a plain BHT (HIST = 0) cannot.
        cycle(1, 0, 0, 0, 0, 0);
        correct = 0;
        for (int i = 0; i < 64; i++) begin
            cycle(0, 0, 0, 0, 0, 32'h100);          // lookup only
            h    = 32'(ghr_o);
            pred = pred_taken_o;
            if (i >= 32 && pred == logic'(i % 2 == 0)) correct++;
            cycle(0, 1, logic'(i % 2 == 0), 32'h100, h, 32'h100);
        end
        if (HIST > 0)
            check("alternating branch learned (last 32 correct)", 32'(correct), 32'd32);

        // ---- Reset wins over a valid update at the same edge.
        cycle(0, 1, 1, 0, 0, 0);
        cycle(1, 1, 1, 0, 0, 0);
        scan_table();

        // ---- Random traffic against the model: independent read/write PCs
        // and a carried history that is sometimes the current one, sometimes
        // not, so a DUT that uses the current GHR for updates is caught.
        repeat (1000) begin
            logic [31:0] ctl, wpc, rpc;
            ctl = next_random();
            wpc = next_random() & 32'h0000_0FFC;
            rpc = (ctl[3]) ? wpc : (next_random() & 32'h0000_0FFC);
            h   = ctl[4] ? m_ghr : next_random();
            cycle(ctl[15:8] == 0, ctl[0], ctl[1], wpc, h, rpc);
        end
        scan_table();

        $display("gshare[%0d,h%0d]: %0d/%0d PASSED", ENTRIES, HIST,
                 pass_count, pass_count + fail_count);
        done_o = 1'b1;
    end
endmodule : gshare_case

module gshare_tb;
    int pass_count = 0;
    int fail_count = 0;
    logic done_default, done_bimodal, done_two, done_sixteen, done_sixtyfour;

    // Default from bp_pkg, HIST = 0 (must equal a plain BHT), and edge sizes.
    gshare_case                             default_case   (.done_o(done_default));
    gshare_case #(.ENTRIES(32), .HIST(0))   bimodal_case   (.done_o(done_bimodal));
    gshare_case #(.ENTRIES(2),  .HIST(1))   two_case       (.done_o(done_two));
    gshare_case #(.ENTRIES(16), .HIST(2))   sixteen_case   (.done_o(done_sixteen));
    gshare_case #(.ENTRIES(64), .HIST(6))   sixtyfour_case (.done_o(done_sixtyfour));

    initial begin
        $dumpfile("gshare_tb.vcd");
        $dumpvars(0, gshare_tb);
        wait (done_default && done_bimodal && done_two && done_sixteen && done_sixtyfour);
        pass_count = default_case.pass_count + bimodal_case.pass_count +
                     two_case.pass_count + sixteen_case.pass_count +
                     sixtyfour_case.pass_count;
        fail_count = default_case.fail_count + bimodal_case.fail_count +
                     two_case.fail_count + sixteen_case.fail_count +
                     sixtyfour_case.fail_count;
        $display("=========================================");
        $display("gshare_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
        if (fail_count == 0) begin
            $display("OVERALL: PASS");
            $display("=========================================");
            $finish;
        end else begin
            $display("OVERALL: FAIL (%0d failing)", fail_count);
            $display("=========================================");
            $fatal(1, "gshare_tb: %0d check(s) failed", fail_count);
        end
    end

    // Stop a hung test instead of letting it run forever.
    initial begin : watchdog
        #1000000;
        $display("OVERALL: FAIL (watchdog timeout)");
        $fatal(1, "gshare_tb: timeout");
    end
endmodule : gshare_tb
