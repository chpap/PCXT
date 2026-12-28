//
// DRAM16KX1 regression: every address, early and late writes, refresh, and the
// output enable.
//
//   iverilog -g2012 -o /tmp/dram16kx1_tb.vvp dram16kx1_tb.sv ../dram16kx1.sv && vvp /tmp/dram16kx1_tb.vvp
//

`timescale 1ns/1ps

module dram16kx1_tb;

    logic           clock = 1'b0;
    logic           ras_n = 1'b1;
    logic           cas_n = 1'b1;
    logic           we_n = 1'b1;
    logic   [6:0]   a = 7'h00;
    logic           din = 1'b0;
    wire            dout, dout_oe;

    always #5 clock = ~clock;

    dram16kx1 dut (.*);

    logic           model [0:16383];
    integer         errors = 0;

    task automatic check(input logic actual, input logic expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    // Inputs change just after a clock edge, as they do on the board
    task automatic step; @(posedge clock); #1; endtask

    // The address moves away as soon as it has been taken
    task automatic open(input logic [13:0] address);
        a = address[13:7]; ras_n = 1'b0;
        step; a = ~address[13:7];
        step; a = address[6:0];
    endtask

    task automatic close;
        ras_n = 1'b1;
        step; check(dout_oe, ~we_n ? 1'b0 : 1'b1, "output after RAS rises, until CAS does");
        cas_n = 1'b1;
        #1 check(dout_oe, 1'b0, "output off with CAS high");
        we_n = 1'b1;
        step;
    endtask

    task automatic write(input logic [13:0] address, input logic value);
        we_n = 1'b0;
        open(address);
        din = value; cas_n = 1'b0;
        step; a = ~address[6:0]; din = ~value;
        check(dout_oe, 1'b0, "output off in an early write");
        step; close;
        model[address] = value;
    endtask

    task automatic read(input logic [13:0] address, input string what);
        open(address);
        cas_n = 1'b0;
        #1 check(dout_oe, 1'b0, "output off until the data is there");
        step; a = ~address[6:0];
        check(dout_oe, 1'b1, "output on in a read");
        check(dout, model[address], what);
        step; check(dout, model[address], "read data held");
        close;
    endtask

    task automatic late_write(input logic [13:0] address, input logic value);
        open(address);
        cas_n = 1'b0;
        step; a = ~address[6:0];
        check(dout, model[address], "read before a late write");
        step; we_n = 1'b0; din = value;
        step; din = ~value;
        check(dout, model[address], "late write leaves the output");
        step; ras_n = 1'b1; cas_n = 1'b1;
        step; we_n = 1'b1;
        step;
        model[address] = value;
    endtask

    logic   [13:0]  address;

    initial begin
        step;
        for (int i = 0; i < 16384; i++) write(i[13:0], ^(i * 37 >> 3));
        for (int i = 0; i < 16384; i++) read(i[13:0], "every address");

        for (int i = 0; i < 3000; i++) begin
            address = $urandom;
            case ($urandom % 3)
                0: write(address, $urandom);
                1: late_write(address, $urandom);
                2: read(address, "random access");
            endcase
        end

        // Refresh every row, and pulse CAS with RAS high and WE low
        for (int i = 0; i < 128; i++) begin
            a = i[6:0]; ras_n = 1'b0;
            repeat (3) step;
            check(dout_oe, 1'b0, "output off in a refresh");
            ras_n = 1'b1;
            step;
            we_n = 1'b0; cas_n = 1'b0; din = ~din;
            repeat (2) step;
            cas_n = 1'b1; we_n = 1'b1;
            step;
        end
        for (int i = 0; i < 16384; i++) read(i[13:0], "after refresh and CAS alone");

        if (errors == 0)
            $display("PASS: DRAM16KX1 reads, writes and refreshes");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
