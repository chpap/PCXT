//
// LS155 regression: all 64 input combinations.
//
//   iverilog -g2012 -o /tmp/ls155_tb.vvp ls155_tb.sv ../ls155.sv && vvp /tmp/ls155_tb.vvp
//

`timescale 1ns/1ps

module ls155_tb;

    logic           a, b, g1_n, c1, g2_n, c2_n;
    wire    [3:0]   y1_n, y2_n;

    ls155 dut (.*);

    // The datasheet's function table, for the enabled rows
    function automatic logic [3:0] table_y_n(input logic [1:0] select);
        case (select)
            2'd0: return 4'b1110;
            2'd1: return 4'b1101;
            2'd2: return 4'b1011;
            2'd3: return 4'b0111;
        endcase
    endfunction

    integer errors = 0;

    task automatic check(input logic [3:0] actual, input logic [3:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 64; i++) begin
            {c2_n, g2_n, c1, g1_n, b, a} = i[5:0];
            #1;
            check(y1_n, (i[3:2] == 2'b10) ? table_y_n(i[1:0]) : 4'b1111, $sformatf("half 1, inputs %b", i[5:0]));
            check(y2_n, (i[5:4] == 2'b00) ? table_y_n(i[1:0]) : 4'b1111, $sformatf("half 2, inputs %b", i[5:0]));
        end

        if (errors == 0)
            $display("PASS: LS155 decodes and gates all 64 input combinations");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
