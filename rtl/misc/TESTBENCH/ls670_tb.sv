//
// LS670 regression: addressing, hold, simultaneous read and write, outputs.
//
//   iverilog -g2012 -o /tmp/ls670_tb.vvp ls670_tb.sv ../ls670.sv && vvp /tmp/ls670_tb.vvp
//

`timescale 1ns/1ps

module ls670_tb;

    logic           clock = 1'b0;
    logic           gw_n = 1'b1;
    logic           wa = 1'b0;
    logic           wb = 1'b0;
    logic   [3:0]   d = 4'h0;
    logic           gr_n = 1'b0;
    logic           ra = 1'b0;
    logic           rb = 1'b0;
    wire    [3:0]   q;
    wire            q_oe;

    always #5 clock = ~clock;

    ls670 dut (.*);

    logic   [3:0]   model [0:3];
    integer         errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s, write %b%b read %b%b - expected %h, got %h",
                     what, wb, wa, rb, ra, expected, actual);
            errors = errors + 1;
        end
    endtask

    // Read all four words, with no clock edge between them
    task automatic check_all(input string what);
        @(negedge clock);
        for (int i = 0; i < 4; i++) begin
            {rb, ra} = i[1:0];
            #0.5 check(q, model[i], what);
        end
    endtask

    // d and the write address move away on the very edge that raises gw_n
    task automatic write(input logic [1:0] address, input logic [3:0] value);
        @(posedge clock);
        gw_n     <= 1'b0;
        {wb, wa} <= address;
        d        <= value;
        repeat (2) @(posedge clock);
        gw_n     <= 1'b1;
        {wb, wa} <= ~address;
        d        <= ~value;
        model[address] = value;
        @(negedge clock);
    endtask

    initial begin
        for (int i = 0; i < 4; i++)
            model[i] = 4'hx;
        check_all("unknown before the first write");

        for (int i = 0; i < 4; i++) begin
            write(i[1:0], 4'h9 ^ {2'b00, i[1:0]});
            check_all("a write reaches its own word only");
        end

        for (int value = 0; value < 16; value++)
            for (int i = 0; i < 4; i++) begin
                write(i[1:0], value[3:0] + {i[1:0], i[1:0]});
                check_all("every value in every word");
            end

        // Read one word while writing another, and the one being written
        for (int w = 0; w < 4; w++)
            for (int r = 0; r < 4; r++) begin
                @(negedge clock);
                {wb, wa} = w[1:0];
                {rb, ra} = r[1:0];
                d        = ~model[w];
                gw_n     = 1'b0;
                #0.5 check(q, (r == w) ? ~model[w] : model[r], "read during a write");
                @(negedge clock);
                gw_n     = 1'b1;
                model[w] = ~model[w];
                #0.5 check(q, model[r], "read after a write");
            end

        // d moving with gw_n high does nothing
        for (int i = 0; i < 4; i++) begin
            @(negedge clock);
            {wb, wa} = i[1:0];
            d = ~model[i];
        end
        check_all("held while gw_n is high");

        // Output control, and a write with the outputs off
        check({3'b000, q_oe}, 4'h1, "outputs on");
        gr_n = 1'b1;
        #0.5 check({3'b000, q_oe}, 4'h0, "outputs off");
        write(2'd2, ~model[2]);
        gr_n = 1'b0;
        check_all("written with the outputs off");

        if (errors == 0)
            $display("PASS: LS670 addresses, holds, and reads while writing");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
