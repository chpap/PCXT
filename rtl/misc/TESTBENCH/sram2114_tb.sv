//
// SRAM2114 regression: writes and reads back every word, and checks that cs_n
// and we_n gate writes and outputs.
//
//   iverilog -g2012 -o /tmp/sram2114_tb.vvp sram2114_tb.sv ../sram2114.sv && vvp /tmp/sram2114_tb.vvp
//

`timescale 1ns/1ps

module sram2114_tb;

    logic           clock = 1'b0;
    logic           cs_n = 1'b1;
    logic           we_n = 1'b1;
    logic   [9:0]   a = 10'd0;
    logic   [3:0]   io_in = 4'h0;
    wire    [3:0]   io_out;
    wire            io_oe;

    always #5 clock = ~clock;

    sram2114 dut (.*);

    // What the RAM puts on a bus, floating when it is off
    wire    [3:0]   bus = io_oe ? io_out : 4'hz;

    integer errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    function automatic logic [3:0] pattern(input logic [9:0] address);
        return address[3:0] ^ address[7:4] ^ {2'b01, address[9:8]};
    endfunction

    task automatic cycle(input logic select_n, input logic write_n,
                         input logic [9:0] address, input logic [3:0] data);
        @(negedge clock);
        {cs_n, we_n, a, io_in} = {select_n, write_n, address, data};
        @(negedge clock);
    endtask

    initial begin
        for (int i = 0; i < 1024; i++) begin
            cycle(1'b0, 1'b0, i[9:0], pattern(i[9:0]));
            check(bus, 'z, "off while writing");
        end

        // Neither of these may write
        for (int i = 0; i < 1024; i++) begin
            cycle(1'b1, 1'b0, i[9:0], ~pattern(i[9:0]));
            check(bus, 'z, "off while not selected");
            cycle(1'b0, 1'b1, i[9:0], ~pattern(i[9:0]));
        end

        for (int i = 0; i < 1024; i++) begin
            cycle(1'b0, 1'b1, i[9:0], 4'h0);
            check(bus, pattern(i[9:0]), $sformatf("word %0d", i));
        end

        if (errors == 0)
            $display("PASS: SRAM2114 keeps 1024 words, and cs_n and we_n gate it");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
