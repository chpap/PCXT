//
// sb7
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 7 OF 12: ROS AND BUS DRIVER
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-6. Comments name the parts by their reference designators on that sheet.
//
//   U16  LS244    XA7-XA0                               ls244
//   U15  LS244    XA12-XA8, CLK, AEN and DACK0          ls244
//   U13  LS245    XD7-XD0                               ls245
//   U14  LS245    XIOR, XIOW, XMEMR and XMEMW           ls245
//   XU28-XU33     8K x 8 ROM sockets                    rom8kx8
//   U27  LS02     direction of U13                      gates, in this file
//   RN1           pull-ups on the X commands            see below
//
// What it does
//   Makes the peripheral (X) buses, which carry the ROM and the on-board I/O
//   devices, from the system buses that go to the RAM and the expansion slots.
//
//   Address   A to XA. During DMA, U16 is off and the 8237A drives XA7-XA0.
//   Data      D to XD, except when the CPU reads something that is on XD: a port
//             with XA9 = 0, or the ROM. Off during DMA.
//   Commands  From the CPU's lines to the X lines, or the reverse during DMA.
//
//   ROM sockets
//     XU28  F4000-F5FFF  CS2   empty as shipped
//     XU29  F6000-F7FFF  CS3   Cassette BASIC
//     XU30  F8000-F9FFF  CS4   Cassette BASIC
//     XU31  FA000-FBFFF  CS5   Cassette BASIC
//     XU32  FC000-FDFFF  CS6   Cassette BASIC
//     XU33  FE000-FFFFF  CS7   BIOS
//
//   The parameters name the file in each socket. See rom8kx8 for the format. An
//   empty name is an empty socket.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
//   There are no internal tri-states. A bus that this sheet can drive is split
//   into _in, _out and _oe: when _oe is 0, another sheet drives the bus. The
//   command outputs read 1 when released (RN1 pulls up the X side), so the board
//   can simply AND them with the other drivers of the same line.
//
//   Connect every _in to the bus as driven by the OTHER sheets only, without this
//   sheet's own _out. This sheet repeats each bus onto the other side, so the
//   fully merged buses would form combinational loops.
//
// Clocks
//   clock runs only the ROMs. Everything else is combinational.
//

`default_nettype none

module sb7 #(
    parameter               XU28_FILE = "",
    parameter               XU29_FILE = "",
    parameter               XU30_FILE = "",
    parameter               XU31_FILE = "",
    parameter               XU32_FILE = "",
    parameter               XU33_FILE = ""
) (
    input   wire            clock,

    // Signals that U15 only buffers
    input   wire            clk88,              // (3)
    input   wire            aen_brd,            // (4)      1 = DMA owns the bus
    input   wire            dack0_brd_n,        // (6)      0 = refresh cycle
    output  logic           clk,                // (4,6,12)
    output  logic           aen,                // (12)
    output  logic           dack0_n,            // (12)

    // Address buses. XA12-XA10 go only to the ROMs, but are here for debugging.
    input   wire    [12:0]  a,                  // (3)
    input   wire    [7:0]   xa_in,              // (6)
    output  logic   [12:0]  xa_out,             // (3,5,6,10,11)
    output  logic           xa_oe,              // For XA7-XA0. XA12-XA8 always drive

    // Data buses
    input   wire    [7:0]   d_in,               // (3,8,12)
    output  logic   [7:0]   d_out,              // (3,8,12)
    output  logic           d_oe,
    input   wire    [7:0]   xd_in,              // (6,10,11)
    output  logic   [7:0]   xd_out,             // (4,6,10,11)
    output  logic           xd_oe,

    // Commands, system side
    input   wire            dma_aen_n,          // (4)      0 = the 8237A gives commands
    input   wire            ior_n_in,           // (3)
    input   wire            iow_n_in,           // (3)
    input   wire            memr_n_in,          // (3)
    input   wire            memw_n_in,          // (3)
    output  logic           ior_n_out,          // (3,12)
    output  logic           iow_n_out,          // (3,12)
    output  logic           memr_n_out,         // (3,12)
    output  logic           memw_n_out,         // (3,12)

    // Commands, peripheral side
    input   wire            xior_n_in,          // (6)
    input   wire            xiow_n_in,          // (6)
    input   wire            xmemr_n_in,         // (6)
    input   wire            xmemw_n_in,         // (6)
    output  logic           xior_n_out,         // (3,4,6,10,11)
    output  logic           xiow_n_out,         // (3,4,5,6,10,11)
    output  logic           xmemr_n_out,        // (4,5,6,8)
    output  logic           xmemw_n_out,        // (5,6,8)

    // ROM selects
    input   wire            rom_addr_sel_n,     // (5)
    input   wire    [7:2]   cs_n                // (5)
);

    //
    // U16 and U15: address
    //
    // AEN BRD turns U16 off. U15 is always on.
    //
    logic   [1:0]   u16_y_oe;

    ls244 u16_ls244 (
        .g1_n   (aen_brd),
        .g2_n   (aen_brd),
        .a      (a[7:0]),
        .y      (xa_out[7:0]),
        .y_oe   (u16_y_oe)
    );

    assign  xa_oe = u16_y_oe[0];

    ls244 u15_ls244 (
        .g1_n   (1'b0),
        .g2_n   (1'b0),
        .a      ({dack0_brd_n, aen_brd, clk88, a[12:8]}),
        .y      ({dack0_n, aen, clk, xa_out[12:8]}),
        .y_oe   ()
    );


    //
    // U14 and RN1: commands
    //
    // DIR is DMA AEN: 1 sends the CPU's commands (side A) to the X lines (side B).
    // It is always enabled, and four of its eight bits are not used.
    //
    logic   [7:0]   u14_a_out;
    logic           u14_a_oe;
    logic   [7:0]   u14_b_out;
    logic           u14_b_oe;

    ls245 u14_ls245 (
        .dir    (dma_aen_n),
        .oe_n   (1'b0),
        .a_in   ({4'b1111, memw_n_in, memr_n_in, iow_n_in, ior_n_in}),
        .a_out  (u14_a_out),
        .a_oe   (u14_a_oe),
        .b_in   ({4'b1111, xmemw_n_in, xmemr_n_in, xiow_n_in, xior_n_in}),
        .b_out  (u14_b_out),
        .b_oe   (u14_b_oe)
    );

    assign  {memw_n_out,  memr_n_out,  iow_n_out,  ior_n_out}  = u14_a_out[3:0] | {4{~u14_a_oe}};
    assign  {xmemw_n_out, xmemr_n_out, xiow_n_out, xior_n_out} = u14_b_out[3:0] | {4{~u14_b_oe}};


    //
    // XU28 to XU33: ROM
    //
    logic   [12:0]  xa;
    logic   [7:0]   rom_d [2:7];
    logic   [7:2]   rom_oe;

    assign  xa = {xa_out[12:8], xa_oe ? xa_out[7:0] : xa_in};

    rom8kx8 #(.MEM_FILE(XU28_FILE)) xu28_rom (.clock(clock), .cs_n(cs_n[2]), .a(xa), .d(rom_d[2]), .d_oe(rom_oe[2]));
    rom8kx8 #(.MEM_FILE(XU29_FILE)) xu29_rom (.clock(clock), .cs_n(cs_n[3]), .a(xa), .d(rom_d[3]), .d_oe(rom_oe[3]));
    rom8kx8 #(.MEM_FILE(XU30_FILE)) xu30_rom (.clock(clock), .cs_n(cs_n[4]), .a(xa), .d(rom_d[4]), .d_oe(rom_oe[4]));
    rom8kx8 #(.MEM_FILE(XU31_FILE)) xu31_rom (.clock(clock), .cs_n(cs_n[5]), .a(xa), .d(rom_d[5]), .d_oe(rom_oe[5]));
    rom8kx8 #(.MEM_FILE(XU32_FILE)) xu32_rom (.clock(clock), .cs_n(cs_n[6]), .a(xa), .d(rom_d[6]), .d_oe(rom_oe[6]));
    rom8kx8 #(.MEM_FILE(XU33_FILE)) xu33_rom (.clock(clock), .cs_n(cs_n[7]), .a(xa), .d(rom_d[7]), .d_oe(rom_oe[7]));

    // XD as driven by everything except U13. Sheet 5 selects one ROM at most.
    logic   [7:0]   xd_local;

    always_comb begin
        xd_local = xd_in;
        for (int i = 2; i < 8; i++)
            if (rom_oe[i])
                xd_local = rom_d[i];
    end


    //
    // U27 and U13: data
    //
    // DIR 1 sends D (side A) to XD (side B), 0 the reverse.
    //
    logic           u27_13;
    logic           u27_4;
    logic           u13_dir;
    logic   [7:0]   u13_b_out;
    logic           u13_b_oe;

    assign  u27_13  = ~(xa[9] | (xior_n_out & xior_n_in));
    assign  u27_4   = ~(rom_addr_sel_n | (xmemr_n_out & xmemr_n_in));
    assign  u13_dir = ~(u27_13 | u27_4);

    ls245 u13_ls245 (
        .dir    (u13_dir),
        .oe_n   (aen_brd),
        .a_in   (d_in),
        .a_out  (d_out),
        .a_oe   (d_oe),
        .b_in   (xd_local),
        .b_out  (u13_b_out),
        .b_oe   (u13_b_oe)
    );

    assign  xd_out = u13_b_oe ? u13_b_out : xd_local;
    assign  xd_oe  = u13_b_oe | (|rom_oe);

endmodule

`default_nettype wire
