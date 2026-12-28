//
// LS374 regression: clocking, hold, and loading while the outputs are off.
//
//   iverilog -g2012 -o /tmp/ls374_tb.vvp ls374_tb.sv ../ls374.sv && vvp /tmp/ls374_tb.vvp
//

`timescale 1ns/1ps

module ls374_tb;

    logic           clock = 1'b0;
    logic           oc_n = 1'b0;
    logic           clk = 1'b1;
    logic   [7:0]   d = 8'h00;
    wire    [7:0]   q;
    wire            q_oe;

    always #5 clock = ~clock;

    ls374 dut (.*);

    // What the outputs put on a bus, floating when they are off
    wire    [7:0]   bus = q_oe ? q : 8'hzz;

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
        check(bus, 'x, "clk high at power-up is not an edge");

        for (int i = 0; i < 256; i++) begin
            pulse(i[7:0]);
            check(bus, i[7:0], "takes d from before the edge");
            repeat (3) @(negedge clock);
            check(bus, i[7:0], "holds while clk stays high");
            clk = 1'b0;
            repeat (3) @(negedge clock);
            check(bus, i[7:0], "falling edge does nothing");
        end

        oc_n = 1'b1;
        #1 check(bus, 'z, "outputs off");
        pulse(8'h5A);
        check(bus, 'z, "outputs stay off while loading");
        oc_n = 1'b0;
        #1 check(bus, 8'h5A, "loaded while the outputs were off");

        if (errors == 0)
            $display("PASS: LS374 clocks, holds, and loads with its outputs off");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
