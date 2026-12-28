//
// LS240 regression: every input value under every enable combination.
//
//   iverilog -g2012 -o /tmp/ls240_tb.vvp ls240_tb.sv ../ls240.sv && vvp /tmp/ls240_tb.vvp
//

`timescale 1ns/1ps

module ls240_tb;

    logic           g1_n, g2_n;
    logic   [7:0]   a;
    wire    [7:0]   y_n;
    wire    [1:0]   y_oe;

    ls240 dut (.*);

    // What the outputs put on a bus, floating when they are off
    wire    [3:0]   group_1 = y_oe[0] ? y_n[3:0] : 4'hz;
    wire    [3:0]   group_2 = y_oe[1] ? y_n[7:4] : 4'hz;

    integer errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 1024; i++) begin
            {g2_n, g1_n, a} = i[9:0];
            #1;
            check(group_1, i[8] ? 4'hz : 4'd15 - i[3:0], $sformatf("group 1, inputs %b", i[9:0]));
            check(group_2, i[9] ? 4'hz : 4'd15 - i[7:4], $sformatf("group 2, inputs %b", i[9:0]));
        end

        if (errors == 0)
            $display("PASS: LS240 inverts, and each enable gates its own group");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
