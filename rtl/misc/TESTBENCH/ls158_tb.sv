//
// LS158 regression: every input combination.
//
//   iverilog -g2012 -o /tmp/ls158_tb.vvp ls158_tb.sv ../ls158.sv && vvp /tmp/ls158_tb.vvp
//

`timescale 1ns/1ps

module ls158_tb;

    logic           g_n, s;
    logic   [3:0]   a, b;
    wire    [3:0]   y_n;

    ls158 dut (.*);

    logic   [3:0]   expected;
    integer         errors = 0;

    initial begin
        for (int i = 0; i < 1024; i++) begin
            {g_n, s, a, b} = i[9:0];
            for (int j = 0; j < 4; j++)
                expected[j] = g_n | ~(s ? b[j] : a[j]);
            #1 if (y_n !== expected) begin
                $display("FAIL: g_n %b s %b a %h b %h - expected %h, got %h", g_n, s, a, b, expected, y_n);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("PASS: LS158 selects, inverts and disables");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
