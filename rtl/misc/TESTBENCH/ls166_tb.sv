//
// LS166 regression: load, shift, serial input, inhibit and clear.
//
//   iverilog -g2012 -o /tmp/ls166_tb.vvp ls166_tb.sv ../ls166.sv && vvp /tmp/ls166_tb.vvp
//

`timescale 1ns/1ps

module ls166_tb;

    logic           clock = 1'b0;
    logic           clr_n = 1'b1;
    logic           clk = 1'b1;
    logic           clk_inh = 1'b0;
    logic           sh_ld_n = 1'b1;
    logic           ser = 1'b0;
    logic   [7:0]   d = 8'h00;
    wire            qh;

    always #5 clock = ~clock;

    ls166 dut (.*);

    integer errors = 0;

    task automatic check(input logic [0:0] actual, input logic [0:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    // One clk pulse, with the inputs changing on the very edge that raises clk
    task automatic pulse(input logic shift, input logic serial, input logic [7:0] data);
        @(posedge clock);
        clk     <= 1'b0;
        sh_ld_n <= shift;
        ser     <= serial;
        d       <= data;
        repeat (2) @(posedge clock);
        clk     <= 1'b1;
        sh_ld_n <= ~shift;
        ser     <= ~serial;
        d       <= ~data;
        repeat (2) @(negedge clock);
    endtask

    logic   [7:0]   serial;

    initial begin
        for (int i = 0; i < 256; i++) begin
            serial = 8'(i * 37 + 11);
            pulse(1'b0, 1'b0, i[7:0]);
            check(qh, i[7], "input H comes out on loading");
            for (int n = 6; n >= 0; n--) begin
                pulse(1'b1, serial[n + 1], 8'h00);
                check(qh, i[n], "shifts from A towards H");
            end
            for (int n = 7; n > 0; n--) begin
                pulse(1'b1, 1'b0, 8'h00);
                check(qh, serial[n], "serial input comes out 8 shifts later");
            end
        end

        // Inhibited: qh would fall with the first shift
        pulse(1'b0, 1'b0, 8'h80);
        clk_inh = 1'b1;
        repeat (3) pulse(1'b1, 1'b0, 8'h00);
        check(qh, 1'b1, "clk_inh stops the clock");
        clk_inh = 1'b0;
        pulse(1'b1, 1'b0, 8'h00);
        check(qh, 1'b0, "clock runs again");

        pulse(1'b0, 1'b0, 8'hFF);
        clr_n = 1'b0;
        @(negedge clock);
        check(qh, 1'b0, "clear without a clk edge");
        pulse(1'b0, 1'b0, 8'hFF);
        check(qh, 1'b0, "clear wins over loading");
        clr_n = 1'b1;
        repeat (8) begin
            pulse(1'b1, 1'b0, 8'h00);
            check(qh, 1'b0, "clear empties every stage");
        end

        if (errors == 0)
            $display("PASS: LS166 loads, shifts, inhibits and clears");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
