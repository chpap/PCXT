//
// LS138 regression: all 64 input combinations.
//
//   iverilog -g2012 -o /tmp/ls138_tb.vvp ls138_tb.sv ../ls138.sv && vvp /tmp/ls138_tb.vvp
//

`timescale 1ns/1ps

module ls138_tb;

    logic           a, b, c, g1, g2a_n, g2b_n;
    wire    [7:0]   y_n;

    ls138 dut (.*);

    // The datasheet's function table, for the enabled rows
    function automatic logic [7:0] table_y_n(input logic [2:0] select);
        case (select)
            3'd0: return 8'b11111110;
            3'd1: return 8'b11111101;
            3'd2: return 8'b11111011;
            3'd3: return 8'b11110111;
            3'd4: return 8'b11101111;
            3'd5: return 8'b11011111;
            3'd6: return 8'b10111111;
            3'd7: return 8'b01111111;
        endcase
    endfunction

    logic   [7:0]   expected;
    integer         errors = 0;

    initial begin
        for (int i = 0; i < 64; i++) begin
            {g1, g2a_n, g2b_n, c, b, a} = i[5:0];
            expected = (i[5:3] == 3'b100) ? table_y_n(i[2:0]) : 8'hff;
            #1;
            if (y_n !== expected) begin
                $display("FAIL: g1=%b g2a_n=%b g2b_n=%b cba=%b%b%b - expected %b, got %b",
                         g1, g2a_n, g2b_n, c, b, a, expected, y_n);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("PASS: LS138 decodes and gates all 64 input combinations");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
