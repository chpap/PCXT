//
// sb10
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 10 OF 12: SPEAKER, CASSETTE, TIMER/COUNTER
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-9. Comments name the parts by their reference designators on that sheet.
//
//   U34  8253-5   timer/counter                       KF8253
//   U26  LS175    divides PCLK by two (one quarter)   ls175
//   U67  LS74     refresh request (one half)          ls74
//   U63  LS38     speaker, cassette and relay gates   gates, in this file
//   U95  75475    speaker and relay driver            gates, in this file
//   K1   relay    cassette motor and input            in this file
//   U1   MC1741   cassette input amplifier            see below
//
// What it does
//   The 8253 is at ports 40h to 43h. Its three counters run at 1.19318 MHz:
//
//     0  time of day       OUT 0 is IRQ0
//     1  memory refresh    each rise of OUT 1 requests one DMA cycle on channel 0
//     2  tones             to the speaker and the cassette, and readable on sheet 11
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix. J6 is the cassette
//   connector and P3 the speaker connector.
//
//   There are no internal tri-states. The data bus is split into _in, _out and
//   _oe: when _oe is 0, another sheet drives the bus.
//
// Clocks
//   clock runs everything, and all inputs must be synchronous to it, except
//   cassette_data_in. PCLK is an ordinary signal that changes on clock.
//
// Differences from the drawing
//   - The analog parts become logic levels. The jumper P4, which picks the level of
//     the cassette output, has no equivalent. U1 squares up the cassette signal
//     without inverting it, and here it passes the level through. The real one is
//     AC-coupled, so its output means nothing while there is no signal.
//   - K1 switches at once. A real relay takes on the order of a millisecond.
//   - The 8253 has no reset pin, but its core needs one. It uses RESET DRV.
//

`default_nettype none

module sb10 (
    input   wire            clock,

    // Clock and reset
    input   wire            pclk,               // (3)      2.38636 MHz
    input   wire            reset_drv_n,        // (4)

    // 8253 register access
    input   wire            tc_cs_n,            // (5)      T/C CS
    input   wire            xior_n,             // (7)
    input   wire            xiow_n,             // (7)
    input   wire    [1:0]   xa,                 // (7)
    input   wire    [7:0]   xd_in,              // (7)
    output  logic   [7:0]   xd_out,             // (7)
    output  logic           xd_oe,

    // Timer outputs
    output  logic           irq0,               // (3)      Timer interrupt
    output  logic           t_c_2_out,          // (11)

    // Refresh request
    input   wire            dack0_brd_n,        // (6)
    output  logic           drq0,               // (6)

    // Speaker and cassette control
    input   wire            tim_2_gate_spk,     // (11)     1 = counter 2 runs
    input   wire            spkr_data,          // (11)     1 = counter 2 to the speaker
    input   wire            motor_off,          // (11)
    output  logic           cass_data_in,       // (11)

    // Speaker, P3. 0 = U95 pulls current through the speaker, 1 = it does not
    output  logic           speaker,

    // Cassette, J6
    input   wire            cassette_data_in,
    output  logic           cassette_data_out,
    output  logic           cassette_motor_on   // Relay contact: 1 = closed
);

    //
    // U26: 1.19318 MHz timer clock
    //
    logic   [3:0]   u26_q;
    logic   [3:0]   u26_q_n;

    ls175 u26_ls175 (
        .clock  (clock),
        .clr_n  (reset_drv_n),
        .clk    (pclk),
        .d      ({3'b000, u26_q_n[0]}),
        .q      (u26_q),
        .q_n    (u26_q_n)
    );


    //
    // U34: 8253-5 timer/counter
    //
    logic           out1;

    KF8253 u34_8253 (
        .clock              (clock),
        .reset              (~reset_drv_n),
        .chip_select_n      (tc_cs_n),
        .read_enable_n      (xior_n),
        .write_enable_n     (xiow_n),
        .address            (xa),
        .data_bus_in        (xd_in),
        .data_bus_out       (xd_out),

        .counter_0_clock    (u26_q[0]),
        .counter_0_gate     (1'b1),
        .counter_0_out      (irq0),

        .counter_1_clock    (u26_q[0]),
        .counter_1_gate     (1'b1),
        .counter_1_out      (out1),

        .counter_2_clock    (u26_q[0]),
        .counter_2_gate     (tim_2_gate_spk),
        .counter_2_out      (t_c_2_out)
    );

    // The mode register cannot be read: at port 43h the 8253 leaves the bus alone
    assign  xd_oe = ~tc_cs_n & ~xior_n & (xa != 2'b11);


    //
    // U67: refresh request, held until the DMA controller acknowledges it
    //
    ls74 u67_ls74 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (dack0_brd_n),
        .clk    (out1),
        .d      (1'b1),
        .q      (drq0),
        .q_n    ()
    );


    //
    // U63 and U95: speaker
    //
    // U63 is open-collector, with pull-ups on its outputs. Both halves of U95 have
    // their other inputs at +5 V, so they only invert.
    //
    logic           u63_11;
    logic           u63_6;

    assign  u63_11            = ~(spkr_data & t_c_2_out);
    assign  speaker           = ~u63_11;


    //
    // U63, U95, K1 and U1: cassette
    //
    // With the motor off, K1 connects the input to this sheet's own output. The
    // power-on self-test uses that to check the cassette circuits.
    //
    assign  u63_6             = ~motor_off;
    assign  cassette_motor_on = u63_6;
    assign  cassette_data_out = ~t_c_2_out;
    assign  cass_data_in      = cassette_motor_on ? cassette_data_in : cassette_data_out;

endmodule

`default_nettype wire
