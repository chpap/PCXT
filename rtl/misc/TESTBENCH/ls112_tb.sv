//
// LS112 regression: the function table, and the edge that clocks it.
//
//   iverilog -g2012 -o /tmp/ls112_tb.vvp ls112_tb.sv ../ls112.sv && vvp /tmp/ls112_tb.vvp
//

`timescale 1ns/1ps

module ls112_tb;

    logic           clock = 1'b0;
    logic           pr_n = 1'b1;
    logic           clr_n = 1'b1;
    logic           clk = 1'b0;
    logic           j = 1'b0;
    logic           k = 1'b0;
    wire            q, q_n;

    always #5 clock = ~clock;

    ls112 dut (.*);

    integer errors = 0;

    task automatic check(input logic [1:0] actual, input logic [1:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    // One clk pulse with j and k changing on the very edge that lowers clk
    task automatic pulse(input logic new_j, input logic new_k);
        @(posedge clock);
        clk <= 1'b1;
        j   <= new_j;
        k   <= new_k;
        repeat (2) @(posedge clock);
        clk <= 1'b0;
        j   <= ~new_j;
        k   <= ~new_k;
        repeat (2) @(negedge clock);
    endtask

    logic           expected;
    logic   [1:0]   jk;

    initial begin
        repeat (3) @(negedge clock);
        check({q, q_n}, 'x, "clk low at power-up is not an edge");

        pulse(1'b1, 1'b0);
        check({q, q_n}, 2'b10, "J sets");
        expected = 1'b1;

        // Every j and k from both states
        for (int i = 0; i < 64; i++) begin
            jk = 2'(i ^ (i >> 2) ^ (i >> 4));
            case (jk)
                2'b10: expected = 1'b1;
                2'b01: expected = 1'b0;
                2'b11: expected = ~expected;
                default: ;
            endcase
            pulse(jk[1], jk[0]);
            check({q, q_n}, {expected, ~expected}, $sformatf("j k = %b", jk));
            {j, k} = 2'b11;
            clk = 1'b1;
            repeat (3) @(negedge clock);
            check({q, q_n}, {expected, ~expected}, "rising edge does nothing");
            {j, k} = 2'b00;
            @(negedge clock);
        end

        // Preset and clear need no clk edge, and win over one
        pr_n = 1'b0;
        @(negedge clock);
        check({q, q_n}, 2'b10, "preset");
        pulse(1'b0, 1'b1);
        check({q, q_n}, 2'b10, "preset wins over clk");
        pr_n = 1'b1;
        clr_n = 1'b0;
        @(negedge clock);
        check({q, q_n}, 2'b01, "clear");
        pulse(1'b1, 1'b0);
        check({q, q_n}, 2'b01, "clear wins over clk");
        pr_n = 1'b0;
        @(negedge clock);
        check({q, q_n}, 2'b11, "preset and clear together");
        clr_n = 1'b1;
        @(negedge clock);
        check({q, q_n}, 2'b10, "preset left on its own");
        pr_n = 1'b1;
        repeat (3) @(negedge clock);
        check({q, q_n}, 2'b10, "released");

        if (errors == 0)
            $display("PASS: LS112 follows its function table on falling edges");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
