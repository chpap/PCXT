//
// LS393 regression: counting, wrap-around, clear, and two halves in series.
//
//   iverilog -g2012 -o /tmp/ls393_tb.vvp ls393_tb.sv ../ls393.sv && vvp /tmp/ls393_tb.vvp
//

`timescale 1ns/1ps

module ls393_tb;

    logic           clock = 1'b0;
    logic           clr = 1'b0;
    logic           a = 1'b0;
    wire    [3:0]   q;
    wire    [3:0]   high_q;

    always #5 clock = ~clock;

    ls393 dut (.*);
    ls393 high (.clock(clock), .clr(clr), .a(q[3]), .q(high_q));

    integer errors = 0;

    task automatic check(input logic [7:0] actual, input logic [7:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        repeat (3) @(negedge clock);
        check({q, q}, 'x, "unknown before the first clear");
        clr = 1'b1;
        repeat (2) @(negedge clock);
        check({high_q, q}, 8'd0, "cleared");
        clr = 1'b0;

        for (int i = 1; i <= 300; i++) begin
            a = 1'b1;
            repeat (3) @(negedge clock);
            check({high_q, q}, 8'(i - 1), "rising edge does nothing");
            a = 1'b0;
            repeat (3) @(negedge clock);
            check({high_q, q}, 8'(i), "falling edge counts");
        end

        // Clear needs no edge, and wins over one
        a = 1'b1;
        repeat (2) @(negedge clock);
        clr = 1'b1;
        @(negedge clock);
        check(q, 8'd0, "clear without an edge");
        a = 1'b0;
        repeat (3) @(negedge clock);
        check(q, 8'd0, "clear wins over counting");

        if (errors == 0)
            $display("PASS: LS393 counts on falling edges, wraps, clears and chains");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
