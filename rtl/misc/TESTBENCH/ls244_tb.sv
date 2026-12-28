//
// LS244 regression: every input value under every enable combination.
//
//   iverilog -g2012 -o /tmp/ls244_tb.vvp ls244_tb.sv ../ls244.sv && vvp /tmp/ls244_tb.vvp
//

`timescale 1ns/1ps

module ls244_tb;

    logic           g1_n, g2_n;
    logic   [7:0]   a;
    wire    [7:0]   y;
    wire    [1:0]   y_oe;

    ls244 dut (.*);

    // What the outputs put on a bus, floating when they are off
    wire    [3:0]   group_1 = y_oe[0] ? y[3:0] : 4'hz;
    wire    [3:0]   group_2 = y_oe[1] ? y[7:4] : 4'hz;

    integer errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s, g1_n=%b g2_n=%b a=%h - expected %b, got %b",
                     what, g1_n, g2_n, a, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 1024; i++) begin
            {g2_n, g1_n, a} = i[9:0];
            #1;
            check(group_1, i[8] ? 4'hz : i[3:0], "group 1");
            check(group_2, i[9] ? 4'hz : i[7:4], "group 2");
        end

        if (errors == 0)
            $display("PASS: LS244 buffers and gates each group on its own");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
