//
// LS322 regression: every function in the table, with random inputs, and the
// output enable.
//
//   iverilog -g2012 -o /tmp/ls322_tb.vvp ls322_tb.sv ../ls322.sv && vvp /tmp/ls322_tb.vvp
//

`timescale 1ns/1ps

module ls322_tb;

    logic           clock = 1'b0;
    logic           clr_n = 1'b1;
    logic           clk = 1'b1;
    logic           g_n = 1'b0;
    logic           s_p_n = 1'b1;
    logic           se_n = 1'b1;
    logic           ds = 1'b0;
    logic           d0 = 1'b0;
    logic           d1 = 1'b0;
    logic           oe_n = 1'b0;
    logic   [7:0]   d = 8'h00;
    wire    [7:0]   q;
    wire            q_oe;
    wire            qh;

    always #5 clock = ~clock;

    ls322 dut (.*);

    integer         errors = 0;
    logic   [7:0]   want;

    task automatic check(input logic [7:0] actual, input logic [7:0] expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %b, got %b", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    task automatic randomize_inputs();
        {g_n, s_p_n, se_n, ds, d0, d1, oe_n} <= 7'($random);
        d <= 8'($random);
    endtask

    initial begin
        repeat (3) @(negedge clock);
        check(q, 8'hxx, "unknown at power-up, and clk high is not an edge");

        // Clear needs no clk edge, and works with the register disabled
        g_n = 1'b1;
        clr_n = 1'b0;
        @(negedge clock);
        check(q, 8'h00, "clear");
        g_n = 1'b0;
        d1 = 1'b1;
        ds = 1'b1;
        clk = 1'b0;
        repeat (2) @(negedge clock);
        clk = 1'b1;
        repeat (2) @(negedge clock);
        check(q, 8'h00, "clear wins over clk");
        clr_n = 1'b1;
        repeat (2) @(negedge clock);
        check(q, 8'h00, "releasing clear with clk high is not an edge");
        want = 8'h00;

        for (int i = 0; i < 2000; i++) begin
            @(posedge clock);
            clk <= 1'b0;
            randomize_inputs();
            repeat (2) @(posedge clock);
            #1;
            check(q, want, "falling edge does nothing");
            check(8'(q_oe), 8'(!oe_n && !(!g_n && !s_p_n)), "output enable");
            if (!g_n)
                want = !s_p_n ? d : {!se_n ? want[7] : ds ? d1 : d0, want[7:1]};

            // The inputs change on the very edge that raises clk
            @(posedge clock);
            clk <= 1'b1;
            randomize_inputs();
            repeat (3) @(negedge clock);
            check(q, want, "rising edge");
            check(8'(qh), 8'(want[0]), "QH'");
        end

        if (errors == 0)
            $display("PASS: LS322 clears, shifts, extends the sign, loads and holds");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
