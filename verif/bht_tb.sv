/*
 * Self-checking standalone BHT tests. Run: make tb-bht_tb -C verif/
 * Include the package before use; the existing runner supplies -I verif/.
 * Keep the relative include: tb-% does not supply -I code/.
 */
`timescale 1ns/1ps
`include "../code/bp_pkg.sv"

module bht_case #(
    parameter int unsigned ENTRIES = bp_pkg::BHT_ENTRIES
)(output logic done_o);
    logic clk = 0;
    logic rst = 0;
    logic [31:0] lookup_pc_i = 0, upd_pc_i = 0;
    logic upd_valid_i = 0, upd_taken_i = 0;
    logic pred_taken_o;
    // The reference model tracks integer counter states. The checks compare
    // only the prediction bit, which is taken for states 2 and 3.
    int model [ENTRIES];
    int checks = 0;
    // Template-style totals include prediction and edge-sampling checks.
    int pass_count = 0;
    int fail_count = 0;
    logic sampled_prediction;
    logic [31:0] random_state = 32'h4201_abcd;

    bht #(.ENTRIES(ENTRIES)) dut (.*);
    always #5 clk = ~clk;
    // Sample in the active region, before the DUT's nonblocking update.
    always @(posedge clk) sampled_prediction = pred_taken_o;

    // Word address modulo table size models both aliasing and the one-entry case.
    function automatic int index_of(input logic [31:0] pc);
        return int'((pc >> 2) % ENTRIES);
    endfunction

    function automatic logic [31:0] next_random();
        random_state = random_state ^ (random_state << 13);
        random_state = random_state ^ (random_state >> 17);
        random_state = random_state ^ (random_state << 5);
        return random_state;
    endfunction

    // Record every check without stopping early, so all test groups still run.
    // Case equality catches unknown observations against known expectations.
    task automatic check(input string name, input logic got, expected);
        if (got === expected) begin
            pass_count++;
            $display("PASS  %m BHT[%0d] %s pc=%h got=%b",
                     ENTRIES, name, lookup_pc_i, got);
        end else begin
            fail_count++;
            $display("FAIL  %m BHT[%0d] %s pc=%h got=%b expected=%b",
                     ENTRIES, name, lookup_pc_i, got, expected);
        end
    endtask

    task automatic check_prediction(input string label_text);
        checks++;
        check($sformatf("%s counter=%0d", label_text,
                        model[index_of(lookup_pc_i)]),
              pred_taken_o, (model[index_of(lookup_pc_i)] >= 2));
    endtask

    task automatic cycle(input logic reset_v, valid_v, taken_v,
                         input logic [31:0] update_pc, lookup_pc);
        logic old_prediction;
        int idx;
        @(negedge clk);
        rst = reset_v;
        upd_valid_i = valid_v;
        upd_taken_i = taken_v;
        upd_pc_i = update_pc;
        lookup_pc_i = lookup_pc;
        #1;
        check_prediction("before edge: no bypass or asynchronous reset");
        old_prediction = pred_taken_o;
        @(posedge clk);
        #1;
        check("edge samples old prediction", sampled_prediction, old_prediction);
        if (reset_v) begin
            for (int i = 0; i < ENTRIES; i++) model[i] = int'(bp_pkg::CTR_RESET);
        end else if (valid_v) begin
            idx = index_of(update_pc);
            if (taken_v && model[idx] < 3) model[idx]++;
            if (!taken_v && model[idx] > 0) model[idx]--;
        end
        check_prediction("after edge");
    endtask

    task automatic scan_table();
        // Finish before the next rising edge; disable any previous update.
        upd_valid_i = 0;
        rst = 0;
        for (int i = 0; i < ENTRIES; i++) begin
            lookup_pc_i = 32'(i * 4);
            #0.001;
            check_prediction("combinational table scan");
        end
    endtask

    initial begin
        done_o = 0;
        // Check every entry's reset direction. The subsequent taken stimulus
        // checks the weak state by expecting a change on the first update.
        rst = 1;
        @(posedge clk);
        #1;
        for (int i = 0; i < ENTRIES; i++) model[i] = int'(bp_pkg::CTR_RESET);
        scan_table();

        // Drive each entry up to 3 and down to 0, with extra updates at both
        // endpoints to catch wraparound. Lookup uses the update PC so the
        // threshold crossings also check the read-old timing.
        for (int i = 0; i < ENTRIES; i++) begin
            repeat (4) cycle(0, 1, 1, 32'(i * 4), 32'(i * 4));
            repeat (5) cycle(0, 1, 0, 32'(i * 4), 32'(i * 4));
            // A disabled taken update must leave the counter unchanged.
            cycle(0, 0, 1, 32'(i * 4), 32'(i * 4));
            scan_table();
        end

        // PC 0, PC ENTRIES*4, and 0x80000003 share index zero for the tested
        // power-of-two sizes. Read and train through those aliases.
        cycle(0, 1, 1, 0, 0);
        cycle(0, 1, 1, 32'(ENTRIES * 4), 0);
        cycle(0, 0, 0, 0, 32'h8000_0003);
        cycle(0, 1, 0, 32'h8000_0003, 0);
        cycle(0, 1, 0, 0, 0);
        // Reset wins over a valid update, but only at the rising edge.
        cycle(0, 1, 1, 0, 0);
        cycle(0, 1, 1, 0, 0);
        cycle(1, 1, 1, 0, 0);
        scan_table();

        // Reproducible mixed traffic, independent read and write addresses.
        repeat (500) begin
            logic [31:0] control_word, write_pc, read_pc;
            control_word = next_random();
            write_pc = next_random() & 32'hffff_fffc;
            read_pc = next_random() & 32'hffff_fffc;
            cycle(control_word[7:0] == 0, control_word[0],
                  control_word[1], write_pc, read_pc);
            scan_table();
        end
        $display("BHT[%0d] %m: %0d/%0d PASSED",
                 ENTRIES, pass_count, pass_count + fail_count);
        // Preserve the existing marker and prediction-only count for sweeps.
        if (fail_count == 0)
            $display("BHT[%0d]: PASS (%0d prediction checks)", ENTRIES, checks);
        else
            $display("BHT[%0d]: FAIL (%0d failing)", ENTRIES, fail_count);
        done_o = 1;
    end
endmodule : bht_case

module bht_tb;
    int pass_count = 0;
    int fail_count = 0;
    logic done_default, done_one, done_two, done_sixteen, done_sixtyfour;
    // The sweep changes the default-sized case. Fixed sizes run in every build.
    bht_case default_case (.done_o(done_default));
    bht_case #(.ENTRIES(1)) one_case (.done_o(done_one));
    bht_case #(.ENTRIES(2)) two_case (.done_o(done_two));
    bht_case #(.ENTRIES(16)) sixteen_case (.done_o(done_sixteen));
    bht_case #(.ENTRIES(64)) sixtyfour_case (.done_o(done_sixtyfour));
    initial begin
        wait (done_default && done_one && done_two && done_sixteen && done_sixtyfour);
        pass_count = default_case.pass_count + one_case.pass_count +
                     two_case.pass_count + sixteen_case.pass_count +
                     sixtyfour_case.pass_count;
        fail_count = default_case.fail_count + one_case.fail_count +
                     two_case.fail_count + sixteen_case.fail_count +
                     sixtyfour_case.fail_count;
        $display("=========================================");
        $display("bht_tb: %0d/%0d PASSED", pass_count, pass_count + fail_count);
        if (fail_count == 0) begin
            $display("OVERALL: PASS");
            $display("bht_tb: OVERALL PASS"); // Existing sweep helper marker.
            $display("=========================================");
            $finish;
        end else begin
            $display("OVERALL: FAIL (%0d failing)", fail_count);
            $display("=========================================");
            $fatal(1, "bht_tb: %0d check(s) failed", fail_count);
        end
    end
    initial begin
        #100000;
        $display("OVERALL: FAIL (watchdog timeout)");
        $fatal(1, "bht_tb timeout");
    end
endmodule : bht_tb
