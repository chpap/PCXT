//
// LS280 regression: every input combination.
//
//   iverilog -g2012 -o /tmp/ls280_tb.vvp ls280_tb.sv ../ls280.sv && vvp /tmp/ls280_tb.vvp
//

`timescale 1ns/1ps

module ls280_tb;

    logic   [8:0]   d;
    wire            even, odd;

    ls280 dut (.*);

    integer         ones;
    integer         errors = 0;

    initial begin
        for (int i = 0; i < 512; i++) begin
            d = i[8:0];
            ones = 0;
            for (int j = 0; j < 9; j++)
                if (d[j]) ones = ones + 1;
            #1 if (even !== (ones % 2 == 0) || odd !== (ones % 2 == 1)) begin
                $display("FAIL: d %b - got even %b odd %b", d, even, odd);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("PASS: LS280 parity of all 512 inputs");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
