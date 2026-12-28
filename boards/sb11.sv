//
// sb11
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 11 OF 12: KEYBOARD, SENSE, CONTROL
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-10. Comments name the parts by their reference designators on that sheet.
//
//   U36  8255A-5  peripheral interface (PPI)          KF8255
//   U23  LS244    switch block 1 onto port A          ls244
//   U24  LS322    keyboard shift register             ls322
//   U82  S74      keyboard interrupt (one half)       ls74
//   U26  LS175    keyboard clock (two quarters)       ls175
//   U49  LS04     PB7 inverter                        gate, in this file
//   U63  LS38     selects switches 1 to 4 of block 2  gate, in this file
//   U80  LS125    selects switch 5, and pulls the     gates, in this file
//                 keyboard lines low (three quarters)
//   SW1, SW2      DIP switch blocks, with pull-ups    ports
//
// What it does
//   The 8255 is at ports 60h to 63h. The BIOS writes 99h to 63h: A and C are
//   inputs, B is an output.
//
//     60h  A  PB7 = 0  the last scan code
//             PB7 = 1  switch block 1: switch 1 is bit 0, a switch that is ON reads 0
//     61h  B  0 TIM 2 GATE SPK        4 -ENB RAM PCK
//             1 SPKR DATA             5 -ENABLE I/O CK
//             2 switch block 2 select 6 0 holds the keyboard clock low
//             3 MOTOR OFF             7 1 clears the keyboard, selects switch block 1
//     62h  C  3:0  PB2 = 1  switches 4 to 1 of block 2
//                  PB2 = 0  bit 0 is switch 5 of block 2
//             4 CASS DATA IN          6 I/O CH CK
//             5 T/C 2 OUT             7 PCK
//
//   The keyboard sends a start bit (1) and eight data bits, lowest first, each valid
//   when KBD CLK falls. U26 brings KBD CLK over to PCLK and inverts it. The ninth
//   edge moves the start bit out of U24 into U82, which raises IRQ1, stops U24 and
//   holds KBD DATA low until the program pulses PB7.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix. J7 is the keyboard
//   connector.
//
//   There are no internal tri-states. The data bus is split into _in, _out and
//   _oe: when _oe is 0, another sheet drives the bus. The two keyboard lines are
//   open-collector: _in is the level that the keyboard gives the line (1 when it
//   lets go), and _low is 1 while this sheet pulls it to 0.
//
// Clocks
//   clock runs everything, and all inputs must be synchronous to it. PCLK is an
//   ordinary signal that changes on clock.
//
// Differences from the drawing
//   - After reset, port B is an input until the BIOS programs the 8255, so its lines
//     float. They read 1 here: PB3 to PB5 have pull-ups, and TTL inputs left open
//     read 1. PB0 goes to a MOS input, where the real level is undefined.
//   - If a program makes port A or C an output, the 8255 fights the other drivers on
//     a real board. Here its outputs on those ports go nowhere.
//

`default_nettype none

module sb11 (
    input   wire            clock,

    // Clock and reset
    input   wire            pclk,               // (3)      2.38636 MHz
    input   wire            reset,              // (3)
    input   wire            reset_drv_n,        // (4)

    // 8255 register access
    input   wire            ppi_cs_n,           // (5)
    input   wire            xior_n,             // (7)
    input   wire            xiow_n,             // (7)
    input   wire    [1:0]   xa,                 // (7)
    input   wire    [7:0]   xd_in,              // (7)
    output  logic   [7:0]   xd_out,             // (7)
    output  logic           xd_oe,

    // Status, read at port 62h
    input   wire            pck,                // (8)      RAM parity error
    input   wire            io_ch_ck,           // (4)      Error on an adapter card
    input   wire            t_c_2_out,          // (10)
    input   wire            cass_data_in,       // (10)

    // Control, written at port 61h
    output  logic           tim_2_gate_spk,     // (10)
    output  logic           spkr_data,          // (10)
    output  logic           motor_off,          // (10)
    output  logic           enb_ram_pck_n,      // (8)
    output  logic           enable_io_ck_n,     // (4)

    output  logic           irq1,               // (3)      Keyboard interrupt
    output  logic           np_instl_sw,        // (4)      1 = 8087 installed

    // DIP switches, numbered as on the board: 1 = ON (closed)
    input   wire    [8:1]   sw1,
    input   wire    [8:1]   sw2,                // 6 to 8 are not connected

    // Keyboard, J7
    input   wire            kbd_clk_in,
    output  logic           kbd_clk_low,
    input   wire            kbd_data_in,
    output  logic           kbd_data_low,
    output  logic           kbd_reset_n
);

    //
    // U36: 8255A-5 peripheral interface
    //
    wire    [7:0]   pa;
    wire    [7:0]   pb;
    wire    [7:0]   pc;
    wire    [7:0]   u36_pb_out;
    wire            u36_pb_is_input;

    KF8255 u36_8255 (
        .clock              (clock),
        .reset              (reset),
        .chip_select_n      (ppi_cs_n),
        .read_enable_n      (xior_n),
        .write_enable_n     (xiow_n),
        .address            (xa),
        .data_bus_in        (xd_in),
        .data_bus_out       (xd_out),

        .port_a_in          (pa),
        .port_a_out         (),
        .port_a_io          (),
        .port_b_in          (pb),
        .port_b_out         (u36_pb_out),
        .port_b_io          (u36_pb_is_input),
        .port_c_in          (pc),
        .port_c_out         (),
        .port_c_io          ()
    );

    // The control register cannot be read: at port 63h the 8255 leaves the bus alone
    assign  xd_oe = ~ppi_cs_n & ~xior_n & (xa != 2'b11);

    assign  pb             = u36_pb_is_input ? 8'hFF : u36_pb_out;
    assign  tim_2_gate_spk = pb[0];
    assign  spkr_data      = pb[1];
    assign  motor_off      = pb[3];
    assign  enb_ram_pck_n  = pb[4];
    assign  enable_io_ck_n = pb[5];


    //
    // SW2, U63 and U80: switch block 2 on port C
    //
    // The right-hand sides of switches 1 to 4 are one net, which U63 pulls low when
    // PB2 is 1. When it is 0, U80 pulls the right-hand side of switch 5 low instead.
    // Switches 1 and 5 share PC0, so if both are ON, U80 also pulls that net low, and
    // the other switches that are ON show up too. Programs must only look at bit 0.
    //
    logic           u80_3_low;
    logic           common_low;
    logic   [3:0]   sense_low;

    assign  u80_3_low    = ~pb[2];
    assign  common_low   = pb[2] | (u80_3_low & sw2[5] & sw2[1]);
    assign  sense_low    = (sw2[4:1] & {4{common_low}}) | {3'b000, sw2[5] & u80_3_low};

    assign  pc           = {pck, io_ch_ck, t_c_2_out, cass_data_in, ~sense_low};


    //
    // U49: PB7 clears the keyboard circuits and picks what drives port A
    //
    logic           u49_12;

    assign  u49_12       = ~pb[7];


    //
    // SW1 and U23: switch block 1 on port A
    //
    wire    [7:0]   u23_y;
    wire    [1:0]   u23_y_oe;

    ls244 u23_ls244 (
        .g1_n   (u49_12),
        .g2_n   (u49_12),
        .a      (~sw1),
        .y      (u23_y),
        .y_oe   (u23_y_oe)
    );

    assign  np_instl_sw  = ~sw1[2];


    //
    // U80 and U26: keyboard clock
    //
    wire    [3:0]   u26_q;
    wire    [3:0]   u26_q_n;
    logic           kbd_clk;

    assign  kbd_clk_low  = ~pb[6];
    assign  kbd_clk      = kbd_clk_in & ~kbd_clk_low;

    ls175 u26_ls175 (
        .clock  (clock),
        .clr_n  (reset_drv_n),
        .clk    (pclk),
        .d      ({2'b00, u26_q[0], kbd_clk}),
        .q      (u26_q),
        .q_n    (u26_q_n)
    );


    //
    // U24, U82 and U80: keyboard data and interrupt
    //
    wire    [7:0]   u24_q;
    wire            u24_q_oe;
    wire            u24_qh;
    wire            u82_q_n;
    logic           kbd_data;

    assign  kbd_data_low = ~u82_q_n;
    assign  kbd_data     = kbd_data_in & ~kbd_data_low;

    ls322 u24_ls322 (
        .clock  (clock),
        .clr_n  (u49_12),
        .clk    (u26_q_n[1]),
        .g_n    (irq1),
        .s_p_n  (1'b1),
        .se_n   (1'b1),
        .ds     (1'b1),
        .d0     (1'b1),
        .d1     (kbd_data),
        .oe_n   (pb[7]),
        .d      (pa),
        .q      (u24_q),
        .q_oe   (u24_q_oe),
        .qh     (u24_qh)
    );

    ls74 u82_s74 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (u49_12),
        .clk    (u26_q_n[1]),
        .d      (u24_qh),
        .q      (irq1),
        .q_n    (u82_q_n)
    );

    // PB7 enables one of the two
    assign  pa           = u24_q_oe    ? u24_q :
                           u23_y_oe[0] ? u23_y : 8'hFF;

    assign  kbd_reset_n  = reset_drv_n;

endmodule

`default_nettype wire
