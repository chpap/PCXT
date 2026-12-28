//
// LS157 regression: all 1024 input combinations.
//
//   iverilog -g2012 -o /tmp/ls157_tb.vvp ls157_tb.sv ../ls157.sv && vvp /tmp/ls157_tb.vvp
//

`timescale 1ns/1ps

module ls157_tb;

    logic           sel, g_n;
    logic   [3:0]   a, b;
    wire    [3:0]   y;

    ls157 dut (.*);

    integer errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 1024; i++) begin
            {g_n, sel, b, a} = i[9:0];
            #1;
            check(y, i[9] ? 4'h0 : i[8] ? i[7:4] : i[3:0], $sformatf("g_n sel b a = %b", i[9:0]));
        end

        if (errors == 0)
            $display("PASS: LS157 selects and gates all 1024 input combinations");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
