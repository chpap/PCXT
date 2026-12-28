//
// nexys_a7_top
// TOP LEVEL FOR THE DIGILENT NEXYS A7 (ARTIX-7, FORMERLY NEXYS 4 DDR)
//
// This file holds what the FPGA board has to provide in place of the PC's
// power supply. The system board sheets (boards/sb*.sv) are to be instantiated
// here. The 14.31818 MHz crystal is part of sheet 3, so it is not made here.
//
//   clock      50 MHz, for all the board logic
//   core_clock 100 MHz, edge-aligned with clock, for the 8088 core
//   reset      active high, FPGA housekeeping: high until the MMCM locks. The
//              PC's own RESET comes from the 8284A, not from this
//   pwr_good   POWER GOOD from the power supply; pressing CPU RESET drops it,
//              like switching the PC off and on again
//
// Pins are in nexys_a7.xdc. Bench: boards/TESTBENCH/nexys_a7_top_tb.sv
//

module nexys_a7_top #(
    // POWER GOOD delay is 2^PWR_GOOD_BITS clocks: 168 ms, which also debounces
    // the button. The bench shortens it.
    parameter   PWR_GOOD_BITS   = 23
) (
    input   logic           CLK100MHZ,
    input   logic           CPU_RESETN,     // red button, low when pressed
    output  logic   [2:0]   LED
);

    //
    // 100 MHz -> 50 MHz and 100 MHz, from one MMCM so that their edges line up
    //
    wire    clkfb_out;
    wire    clkfb;
    wire    clock_mmcm;
    wire    core_clock_mmcm;
    wire    clock;
    wire    core_clock;
    wire    locked;

    MMCME2_BASE #(
        .CLKIN1_PERIOD      (10.0),
        .DIVCLK_DIVIDE      (1),
        .CLKFBOUT_MULT_F    (10.0),         // VCO at 1000 MHz
        .CLKOUT0_DIVIDE_F   (20.0),
        .CLKOUT1_DIVIDE     (10)
    ) u_mmcm (
        .CLKIN1     (CLK100MHZ),
        .CLKFBIN    (clkfb),
        .CLKFBOUT   (clkfb_out),
        .CLKFBOUTB  (),
        .CLKOUT0    (clock_mmcm),
        .CLKOUT0B   (),
        .CLKOUT1    (core_clock_mmcm),
        .CLKOUT1B   (),
        .CLKOUT2    (),
        .CLKOUT2B   (),
        .CLKOUT3    (),
        .CLKOUT3B   (),
        .CLKOUT4    (),
        .CLKOUT5    (),
        .CLKOUT6    (),
        .LOCKED     (locked),
        .PWRDWN     (1'b0),
        .RST        (1'b0)
    );

    BUFG u_bufg_fb          (.I(clkfb_out),       .O(clkfb));
    BUFG u_bufg_clock       (.I(clock_mmcm),      .O(clock));
    BUFG u_bufg_core_clock  (.I(core_clock_mmcm), .O(core_clock));


    //
    // Reset: asserted at once when lock is lost, released on clock
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]   reset_sync = 2'b11;

    always_ff @(posedge clock or negedge locked) begin
        if (~locked)
            reset_sync <= 2'b11;
        else
            reset_sync <= {reset_sync[0], 1'b0};
    end

    wire    reset = reset_sync[1];


    //
    // POWER GOOD: goes high once the button has been up for the whole delay
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]                   button_n_sync = 2'b00;
    logic   [PWR_GOOD_BITS-1:0]     pwr_good_count = '0;
    logic                           pwr_good = 1'b0;

    always_ff @(posedge clock)
        button_n_sync <= {button_n_sync[0], CPU_RESETN};

    always_ff @(posedge clock) begin
        if (reset | ~button_n_sync[1]) begin
            pwr_good_count <= '0;
            pwr_good       <= 1'b0;
        end
        else if (&pwr_good_count)
            pwr_good       <= 1'b1;
        else
            pwr_good_count <= pwr_good_count + 1'b1;
    end


    //
    // System board
    //
    // TODO: instantiate sb3 (CPU, 8284A, 8288, bus latches) here once it is on
    // main. It takes clock, core_clock and pwr_good. Inputs from sheets that do not
    // exist yet are tied to their inactive levels.
    //


    //
    // LEDs
    //
    //   0   clock is running and out of reset
    //   1   POWER GOOD
    //   2   blinks at about 0.75 Hz, counted from clock
    //
    logic   [25:0]  blink_count = 26'd0;

    always_ff @(posedge clock)
        blink_count <= blink_count + 1'b1;

    assign  LED = {blink_count[25], pwr_good, ~reset};

endmodule
