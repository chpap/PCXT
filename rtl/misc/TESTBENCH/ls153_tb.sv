//
// LS153 regression: all 4096 input combinations.
//
//   iverilog -g2012 -o /tmp/ls153_tb.vvp ls153_tb.sv ../ls153.sv && vvp /tmp/ls153_tb.vvp
//

`timescale 1ns/1ps

module ls153_tb;

    logic           a, b;
    logic   [1:0]   g_n;
    logic   [3:0]   c1, c2;
    wire    [1:0]   y;

    ls153 dut (.*);

    integer errors = 0;

    task automatic check(input logic [1:0] actual, input logic [1:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 4096; i++) begin
            {c2, c1, g_n, b, a} = i[11:0];
            #1;
            check(y[0], ~i[2] & ((c1 >> i[1:0]) & 4'd1) == 4'd1, $sformatf("half 1, inputs %b", i[11:0]));
            check(y[1], ~i[3] & ((c2 >> i[1:0]) & 4'd1) == 4'd1, $sformatf("half 2, inputs %b", i[11:0]));
        end

        if (errors == 0)
            $display("PASS: LS153 selects and gates all 4096 input combinations");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
