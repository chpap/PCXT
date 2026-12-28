//
// LS273 regression: clocking, hold, clear, chained stages.
//
//   iverilog -g2012 -o /tmp/ls273_tb.vvp ls273_tb.sv ../ls273.sv && vvp /tmp/ls273_tb.vvp
//

`timescale 1ns/1ps

module ls273_tb;

    logic           clock = 1'b0;
    logic           clr_n = 1'b1;
    logic           clk = 1'b1;
    logic   [7:0]   d = 8'h00;
    wire    [7:0]   q;
    wire    [7:0]   chained_q;

    always #5 clock = ~clock;

    ls273 dut (.*);
    ls273 chained (.clock(clock), .clr_n(clr_n), .clk(clk), .d(q), .q(chained_q));

    integer errors = 0;

    task automatic check(input logic [7:0] actual, input logic [7:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    // One clk pulse with d changing on the very edge that raises clk
    task automatic pulse(input logic [7:0] value);
        @(posedge clock);
        clk <= 1'b0;
        d   <= value;
        repeat (2) @(posedge clock);
        clk <= 1'b1;
        d   <= ~value;
        repeat (2) @(negedge clock);
    endtask

    initial begin
        repeat (3) @(negedge clock);
        check(q, 'x, "clk high at power-up is not an edge");

        for (int i = 0; i < 256; i++) begin
            pulse(i[7:0]);
            check(q, i[7:0], "takes d from before the edge");
            if (i > 0)
                check(chained_q, i[7:0] - 8'd1, "a chained stage is one edge behind");
            repeat (3) @(negedge clock);
            check(q, i[7:0], "holds while clk stays high");
            clk = 1'b0;
            repeat (3) @(negedge clock);
            check(q, i[7:0], "falling edge does nothing");
        end

        clr_n = 1'b0;
        @(negedge clock);
        check(q, 8'h00, "clear without a clk edge");
        pulse(8'hFF);
        check(q, 8'h00, "clear wins over clk");
        clr_n = 1'b1;
        repeat (3) @(negedge clock);
        check(q, 8'h00, "releasing clear with clk high is not an edge");

        if (errors == 0)
            $display("PASS: LS273 clocks, holds, clears and chains");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
