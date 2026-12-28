//
// Nexys A7 top level: clocks, reset, POWER GOOD, and the 8088 fetching from ROM and yielding to DMA.
//
//   ./run_nexys_a7_top_tb.sh
//

`timescale 1ns/1ps

// Stand-ins for the Xilinx primitives, only as good as this bench needs. The
// output frequencies follow the parameters the top file sets.
module MMCME2_BASE #(
    parameter real  CLKIN1_PERIOD       = 0.0,
    parameter       DIVCLK_DIVIDE       = 1,
    parameter real  CLKFBOUT_MULT_F     = 5.0,
    parameter real  CLKOUT0_DIVIDE_F    = 1.0,
    parameter       CLKOUT1_DIVIDE      = 1
) (
    input   CLKIN1, CLKFBIN, PWRDWN, RST,
    output  CLKFBOUT, CLKFBOUTB,
    output  CLKOUT0, CLKOUT0B, CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B,
    output  CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6,
    output  LOCKED
);
    reg     out0 = 1'b0;
    reg     out1 = 1'b0;
    reg     lock = 1'b0;

    always #(CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2.0) out0 = ~out0;
    always #(CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT1_DIVIDE / CLKFBOUT_MULT_F / 2.0) out1 = ~out1;
    initial #500 lock = 1'b1;

    assign  CLKOUT0  = out0;
    assign  CLKOUT1  = out1;
    assign  CLKFBOUT = CLKIN1;
    assign  LOCKED   = lock;
endmodule

module BUFG (input I, output O);
    assign O = I;
endmodule


module nexys_a7_top_tb;

    localparam  BITS = 6;

    logic       clk100 = 1'b0;
    logic       button_n = 1'b1;
    wire [3:0]  led;
    integer     errors = 0;

    nexys_a7_top #(.PWR_GOOD_BITS(BITS)) dut (
        .CLK100MHZ  (clk100),
        .CPU_RESETN (button_n),
        .LED        (led)
    );

    always #5 clk100 = ~clk100;

    task check(input integer got, input integer want, input string what);
        if (got !== want) begin
            errors = errors + 1;
            $display("FAIL: %s: got %0d, expected %0d", what, got, want);
        end
    endtask

    realtime t0;
    integer  bus_cycles = 0;

    always @(posedge dut.ale) bus_cycles = bus_cycles + 1;

    // The address and ROM select of the first memory read after power-up
    integer     first_a = -1;
    integer     first_cs_n = -1;

    always @(negedge dut.clock)
        if (first_a < 0 && !dut.xmemr_n && dut.pwr_good) begin
            first_a    = dut.a;
            first_cs_n = dut.u_sb5.cs_n;
        end

    initial begin
        #400;
        check(dut.reset, 1, "reset before lock");
        check(dut.pwr_good, 0, "POWER GOOD before lock");

        wait (dut.locked);
        repeat (3) @(negedge dut.clock);
        check(led[0], 1, "out of reset after lock");

        @(posedge dut.clock) t0 = $realtime;
        @(posedge dut.clock) check($rtoi($realtime - t0 + 0.5), 20, "clock period in ns");
        @(posedge dut.core_clock) t0 = $realtime;
        @(posedge dut.core_clock) check($rtoi($realtime - t0 + 0.5), 10, "core_clock period in ns");

        repeat ((1 << BITS) - 8) @(negedge dut.clock);
        check(led[1], 0, "POWER GOOD waits for the delay");
        repeat (16) @(negedge dut.clock);
        check(led[1], 1, "POWER GOOD after the delay");

        // The 8088 comes out of reset and starts fetching
        repeat (2000) @(negedge dut.clock);
        check(bus_cycles > 10, 1, "8088 runs bus cycles");
        check(first_a, 20'hFFFF0, "first fetch address");
        check(first_cs_n, 8'h7F, "sheet 5 selects the last ROM for the first fetch");

        // A hold request makes the 8088 give up the bus, and it carries on after.
        // This goes through sheets 6, 4 and 3, so it checks the wiring between them.
        force dut.u_sb6.hrq = 1'b1;
        repeat (200) @(negedge dut.clock);
        check(dut.u_sb3.a_oe, 0, "sheet 3 releases the address bus for DMA");
        check(dut.sb6_a_oe, 1, "sheet 6 drives the address bus");
        bus_cycles = 0;
        repeat (500) @(negedge dut.clock);
        check(bus_cycles <= 1, 1, "8088 waits while DMA has the bus");
        release dut.u_sb6.hrq;
        repeat (200) @(negedge dut.clock);
        check(dut.u_sb3.a_oe, 1, "sheet 3 takes the address bus back");
        check(dut.sb6_a_oe, 0, "sheet 6 releases the address bus");
        bus_cycles = 0;
        repeat (500) @(negedge dut.clock);
        check(bus_cycles > 2, 1, "8088 carries on after DMA");

        // Button, with a bounce on release
        @(negedge dut.clock) button_n = 1'b0;
        repeat (4) @(negedge dut.clock);
        check(led[1], 0, "button drops POWER GOOD");
        check(led[0], 1, "button leaves the FPGA reset alone");
        button_n = 1'b1;
        repeat (40) @(negedge dut.clock);
        button_n = 1'b0;
        repeat (3) @(negedge dut.clock);
        button_n = 1'b1;
        repeat (40) @(negedge dut.clock);
        check(led[1], 0, "a bounce restarts the delay");
        repeat (40) @(negedge dut.clock);
        check(led[1], 1, "POWER GOOD returns");

        if (errors == 0)
            $display("PASS: Nexys A7 clocks, reset, POWER GOOD, 8088 start and DMA hold");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("FAIL: TIMEOUT");
        $finish;
    end

endmodule
