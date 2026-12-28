//
// LS139 regression: all 8 input combinations.
//
//   iverilog -g2012 -o /tmp/ls139_tb.vvp ls139_tb.sv ../ls139.sv && vvp /tmp/ls139_tb.vvp
//

`timescale 1ns/1ps

module ls139_tb;

    logic           g_n, a, b;
    wire    [3:0]   y_n;

    ls139 dut (.*);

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
        for (int i = 0; i < 8; i++) begin
            {g_n, b, a} = i[2:0];
            #1;
            check(y_n, i[2] ? 4'b1111 : table_y_n(i[1:0]), $sformatf("g_n b a = %b", i[2:0]));
        end

        if (errors == 0)
            $display("PASS: LS139 decodes and gates all 8 input combinations");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
