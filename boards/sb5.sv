//
// sb5
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 5 OF 12: DEVICE DECODES
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-4. Comments name the parts by their reference designators on that sheet.
//
//   U66  LS138   I/O chip selects                       ls138
//   U48  LS138   RAM address select                     ls138
//   U47  LS138   CAS for each RAM bank                  ls138
//   U46  LS138   ROM chip selects                       ls138
//   U65  S138    RAS for each RAM bank                  ls138
//   TD1          delay line for the RAM timing          in this file
//   U50  LS02, U51 LS04, U64 LS20, U81 S00, U49 S08     gates, in this file
//
//   The scan is faint at U48, so that designator is a best reading.
//
// What it decodes
//   I/O, CPU cycles only. A15-A10 are not decoded, so all of this repeats every
//   400h, and each device repeats within its 32 ports.
//     000-01F  DMA CS              080-09F  WRT DMA PG REG, writes only
//     020-03F  INTR CS             0A0-0BF  WRT NMI REG, writes only
//     040-05F  T/C CS              0C0-0FF  nothing
//     060-07F  PPI CS
//
//   Memory
//     00000-0FFFF  RAM ADDR SEL, in four 16 KB banks with RAS0-3 and CAS0-3
//     F0000-FFFFF  ROM ADDR SEL, in eight 8 KB parts with CS0-7, reads only
//
//   Refresh (DACK0) pulses all four RAS lines at any address, and no CAS.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
// Clocks
//   clock runs only TD1. Everything else is combinational, so the outputs can
//   glitch while the inputs settle after a clock edge. RAS, CAS and the write
//   strobes are ordinary signals: sample them with clock, do not use them as
//   clocks. RAM built from the FPGA's block RAM can do the same.
//
// Differences from the drawing
//   - TD1's taps are whole periods of clock, which must be 50 MHz to match them.
//

`default_nettype none

module sb5 (
    input   wire            clock,

    // I/O decode
    input   wire    [9:5]   xa,                 // (7)
    input   wire            aen_n,              // (4)      0 = DMA owns the bus
    input   wire            xiow_n,             // (7)
    output  logic           dma_cs_n,           // (6)      8237A
    output  logic           intr_cs_n,          // (3)      8259A
    output  logic           tc_cs_n,            // (10)     8253
    output  logic           ppi_cs_n,           // (11)     8255A
    output  logic           wrt_nmi_reg_n,      // (4)
    output  logic           wrt_dma_pg_reg_n,   // (6)

    // Memory decode
    input   wire    [19:13] a,                  // (3)
    input   wire            xmemr_n,            // (7)
    input   wire            xmemw_n,            // (7)
    input   wire            reset_drv_n,        // (4)
    output  logic           rom_addr_sel_n,     // (7)
    output  logic           ram_addr_sel_n,     // (8)
    output  logic   [7:0]   cs_n,               // (7)      ROM. CS0 and CS1 are not used

    // Dynamic RAM timing
    input   wire            dack0,              // (6)      1 = refresh cycle
    input   wire            dack0_brd_n,        // (6)      0 = refresh cycle
    output  logic   [3:0]   ras_n,              // (8) RAS0-1, (9) RAS2-3
    output  logic   [3:0]   cas_n,              // (8) CAS0-1, (9) CAS2-3
    output  logic           addr_sel            // (8)      0 = row, 1 = column
);

    //
    // U66: I/O chip selects
    //
    logic   [7:0]   u66_y_n;

    ls138 u66_ls138 (
        .a      (xa[5]),
        .b      (xa[6]),
        .c      (xa[7]),
        .g2a_n  (xa[9]),
        .g2b_n  (xa[8]),
        .g1     (aen_n),
        .y_n    (u66_y_n)
    );

    assign  dma_cs_n  = u66_y_n[0];
    assign  intr_cs_n = u66_y_n[1];
    assign  tc_cs_n   = u66_y_n[2];
    assign  ppi_cs_n  = u66_y_n[3];


    //
    // U50 and U51: write strobes for the two registers without a chip select
    //
    logic           u50_10;
    logic           u50_13;

    assign  u50_10           = ~(u66_y_n[5] | xiow_n);
    assign  wrt_nmi_reg_n    = ~(u50_10 | u50_10);

    assign  u50_13           = ~(u66_y_n[4] | xiow_n);
    assign  wrt_dma_pg_reg_n = ~u50_13;


    //
    // U64 and U46: ROM
    //
    assign  rom_addr_sel_n = ~(&a[19:16]);

    ls138 u46_ls138 (
        .a      (a[13]),
        .b      (a[14]),
        .c      (a[15]),
        .g2a_n  (xmemr_n),
        .g2b_n  (rom_addr_sel_n),
        .g1     (reset_drv_n),
        .y_n    (cs_n)
    );


    //
    // U48: RAM address select, off during refresh
    //
    logic   [7:0]   u48_y_n;

    ls138 u48_ls138 (
        .a      (a[16]),
        .b      (a[17]),
        .c      (a[18]),
        .g2a_n  (1'b0),
        .g2b_n  (a[19]),
        .g1     (dack0_brd_n),
        .y_n    (u48_y_n)
    );

    assign  ram_addr_sel_n = u48_y_n[0];


    //
    // U81 and TD1: dynamic RAM timing
    //
    // Any memory command starts RAS at once. The address multiplexer switches from
    // row to column 60 ns later and CAS starts 100 ns later. At the end of the
    // command RAS ends at once, CAS after 20 ns and the column address after 60 ns.
    //
    logic           ras;
    logic   [5:1]   td1 = 5'b00000;     // Taps at 100, 80, 60, 40 and 20 ns
    logic           cas_common_n;

    assign  ras = ~(xmemw_n & xmemr_n);

    always_ff @(posedge clock)
        td1 <= {td1[4:1], ras};

    assign  addr_sel     = td1[3];
    assign  cas_common_n = ~(td1[5] & td1[1]);


    //
    // U47: CAS for the selected bank
    //
    logic   [7:0]   u47_y_n;

    ls138 u47_ls138 (
        .a      (a[14]),
        .b      (a[15]),
        .c      (1'b0),
        .g2a_n  (ram_addr_sel_n),
        .g2b_n  (cas_common_n),
        .g1     (dack0_brd_n),
        .y_n    (u47_y_n)
    );

    assign  cas_n = u47_y_n[3:0];


    //
    // U65, U81 and U49: RAS for the selected bank, or for all of them on refresh
    //
    logic   [7:0]   u65_y_n;
    logic           refresh_gate_n;

    ls138 u65_s138 (
        .a      (a[14]),
        .b      (a[15]),
        .c      (1'b1),
        .g2a_n  (dack0),
        .g2b_n  (ram_addr_sel_n),
        .g1     (ras),
        .y_n    (u65_y_n)
    );

    assign  refresh_gate_n = ~(ras & dack0);
    assign  ras_n          = u65_y_n[7:4] & {4{refresh_gate_n}};

endmodule

`default_nettype wire
