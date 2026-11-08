/*
 * Self-checking standalone BHT tests. Run: make tb-bht_tb -C verif/
 * Include the package before use; the existing runner supplies -I verif/.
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
    int model [ENTRIES];
    int checks = 0;
    logic sampled_prediction;
    logic [31:0] random_state = 32'h4201_abcd;

    bht #(.ENTRIES(ENTRIES)) dut (.*);
    always #5 clk = ~clk;
    // Sample in the active region, before the DUT's nonblocking update.
    always @(posedge clk) sampled_prediction = pred_taken_o;

    function automatic int index_of(input logic [31:0] pc);
        return int'((pc >> 2) % ENTRIES);
    endfunction

    function automatic logic [31:0] next_random();
        random_state = random_state ^ (random_state << 13);
        random_state = random_state ^ (random_state >> 17);
        random_state = random_state ^ (random_state << 5);
        return random_state;
    endfunction

    task automatic check_prediction(input string label_text);
        checks++;
        if (pred_taken_o !== (model[index_of(lookup_pc_i)] >= 2))
            $fatal(1, "BHT[%0d] %s pc=%h prediction=%b counter=%0d",
                   ENTRIES, label_text, lookup_pc_i, pred_taken_o,
                   model[index_of(lookup_pc_i)]);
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
        if (sampled_prediction !== old_prediction)
            $fatal(1, "BHT[%0d] edge did not sample old prediction", ENTRIES);
        if (reset_v) begin
            for (int i = 0; i < ENTRIES; i++) model[i] = 1;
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
        rst = 1;
        @(posedge clk);
        #1;
        for (int i = 0; i < ENTRIES; i++) model[i] = 1;
        scan_table();

        // Exercise every state transition, both saturation limits, and every
        // entry. Lookup/update collision crosses the prediction threshold.
        for (int i = 0; i < ENTRIES; i++) begin
            repeat (4) cycle(0, 1, 1, 32'(i * 4), 32'(i * 4));
            repeat (5) cycle(0, 1, 0, 32'(i * 4), 32'(i * 4));
            cycle(0, 0, 1, 32'(i * 4), 32'(i * 4));
            scan_table();
        end

        // Higher address bits alias; both lookup and update ignore PC[1:0].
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
        $display("BHT[%0d]: PASS (%0d prediction checks)", ENTRIES, checks);
        done_o = 1;
    end
endmodule : bht_case

module bht_tb;
    logic done_default, done_one, done_two, done_sixteen, done_sixtyfour;
    bht_case default_case (.done_o(done_default));
    bht_case #(.ENTRIES(1)) one_case (.done_o(done_one));
    bht_case #(.ENTRIES(2)) two_case (.done_o(done_two));
    bht_case #(.ENTRIES(16)) sixteen_case (.done_o(done_sixteen));
    bht_case #(.ENTRIES(64)) sixtyfour_case (.done_o(done_sixtyfour));
    initial begin
        wait (done_default && done_one && done_two && done_sixteen && done_sixtyfour);
        $display("bht_tb: OVERALL PASS");
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "bht_tb timeout");
    end
endmodule : bht_tb
