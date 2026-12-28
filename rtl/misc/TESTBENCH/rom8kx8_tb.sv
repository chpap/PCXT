//
// ROM8KX8 regression: every address, the enable, and an empty socket.
//
//   awk 'BEGIN { for (i = 0; i < 8192; i++) printf "%02x\n", (i * 7 + int(i / 256) * 29) % 256 }' > rom8kx8_tb.mem
//   iverilog -g2012 -o /tmp/rom8kx8_tb.vvp rom8kx8_tb.sv ../rom8kx8.sv && vvp /tmp/rom8kx8_tb.vvp
//

`timescale 1ns/1ps

module rom8kx8_tb;

    logic           clock = 1'b0;
    logic           cs_n = 1'b1;
    logic   [12:0]  a = '0;
    wire    [7:0]   d, empty_d;
    wire            d_oe, empty_oe;

    rom8kx8 #(.MEM_FILE("rom8kx8_tb.mem")) dut (.*);
    rom8kx8 u_empty (.clock(clock), .cs_n(cs_n), .a(a), .d(empty_d), .d_oe(empty_oe));

    always #10 clock = ~clock;

    integer errors = 0;

    // What the awk line above puts in the file
    function automatic logic [7:0] pattern(input int i);
        return 8'(i * 7 + (i >> 8) * 29);
    endfunction

    task automatic check(input logic ok, input string what);
        if (!ok) begin
            $display("FAIL: %s, cs_n=%b a=%h d=%h", what, cs_n, a, d);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 8192; i++) begin
            @(negedge clock);
            a    = 13'(i);
            cs_n = i[0];
            #1 check(d_oe === ~cs_n, "enable is not immediate");
            check(empty_oe === 1'b0, "empty socket drives");
            @(posedge clock);
            #1 check(d === pattern(i), "data after one clock");
        end

        if (errors == 0)
            $display("PASS: ROM8KX8 data, enable and empty socket");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
