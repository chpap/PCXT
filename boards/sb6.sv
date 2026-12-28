//
// sb6
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 6 OF 12: DMA
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-5. Comments name the parts by their reference designators on that sheet.
//
//   U35  8237A-5  DMA controller            KF8237
//   U17  LS244    DMA address A7-A0         ls244
//   U18  LS373    DMA address A15-A8        ls373
//   U19  LS670    DMA page, A19-A16         ls670
//   U99, U83 LS04                           gates, in this file
//
// What it does
//   The 8237A makes 16-bit addresses. A7-A0 leave it on their own pins, and A15-A8
//   on its data pins, where ADSTB latches them into U18. U19 adds A19-A16 from a
//   page register, which the CPU writes at these ports:
//
//     81h  channel 2 (diskette)
//     82h  channel 3
//     83h  channels 0 (memory refresh) and 1
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
//   There are no internal tri-states. A bus that this sheet can drive is split
//   into _in, _out and _oe: when _oe is 0, another sheet drives the bus. The four
//   X command lines have pull-ups (RN1 on sheet 7), so the outputs here read 1
//   when released, and the board can simply AND them with the other drivers of
//   the same line.
//
// Clocks
//   clock runs everything, and all inputs must be synchronous to it. The 8237A's
//   CLK pin, DCLK on the drawing, becomes the two clock enables from sheet 4.
//
// Differences from the drawing
//   - U17 and U18 take the address straight from the 8237A, not from the XA and XD
//     buses. The 8237A is the only driver of those buses at that time, so the
//     result is the same. Going through the buses would form combinational loops
//     with the drivers on sheet 7.
//   - The write side of U19 is one clock late, for the same reason.
//   - Nothing else drives EOP on this board, so it is only an output here.
//   - A refresh takes 6 DCLKs (S1 S2 S3 SW SW S4), so AEN lasts one or two CPU
//     clocks longer than on a real board. The 8237A's IOW starts the wait state
//     circuit on sheet 4. Signals here have no delay, so RDY drops in time to add
//     wait states. In a real 8237A, IOW probably comes too late in S3 for that.
//     The KF8237 also always spends at least one SW. Diskette and other device
//     transfers have one wait state anyway, and take 5 DCLKs as they should.
//   - The KF8237 does not implement memory-to-memory transfers.
//

`default_nettype none

module sb6 (
    input   wire            clock,

    // 8237A clock and reset
    input   wire            dclk_posedge,       // (4)      DCLK, as clock enables
    input   wire            dclk_negedge,       // (4)
    input   wire            reset,              // (3)

    // DMA arbitration
    input   wire            rdy_to_dma,         // (4)
    input   wire            holda,              // (4)
    input   wire            dma_aen_n,          // (4)      0 = this sheet drives A19-A0
    output  logic           hrq_dma_n,          // (4)

    // DMA channels
    input   wire    [3:0]   drq,                // (10) DRQ0, (12) DRQ1-3
    output  logic           dack0,              // (5)
    output  logic           dack0_brd_n,        // (4,5,7,10)
    output  logic   [3:1]   dack_n,             // (12)
    output  logic           t_c,                // (12)     Terminal count

    // Register access
    input   wire            dma_cs_n,           // (5)
    input   wire            wrt_dma_pg_reg_n,   // (5)

    // Peripheral address bus. The 8237A reads only XA3-XA0.
    input   wire    [3:0]   xa_in,              // (7)
    output  logic   [7:0]   xa_out,             // (7)
    output  logic           xa_oe,

    // Peripheral data bus
    input   wire    [7:0]   xd_in,              // (7)
    output  logic   [7:0]   xd_out,             // (7)
    output  logic           xd_oe,

    // Peripheral bus commands
    input   wire            xior_n_in,          // (7)
    input   wire            xiow_n_in,          // (7)
    output  logic           xior_n_out,         // (7)
    output  logic           xiow_n_out,         // (7)
    output  logic           xmemr_n,            // (7)
    output  logic           xmemw_n,            // (7)

    // Address bus
    output  logic   [19:0]  a,                  // (3)
    output  logic           a_oe
);

    //
    // U35: 8237A-5 DMA controller
    //
    logic           hrq;
    logic           eop_n;
    logic   [3:0]   u35_dack_n;
    logic   [15:0]  u35_address;
    logic           u35_adstb;
    logic           u35_high_address_oe;        // A15-A8 are on the data pins
    logic           u35_ior_n;
    logic           u35_ior_release;
    logic           u35_iow_n;
    logic           u35_iow_release;

    KF8237 u35_8237a (
        .clock                  (clock),
        .cpu_ce_posedge         (dclk_posedge),
        .cpu_ce_negedge         (dclk_negedge),
        .reset                  (reset),
        .chip_select_n          (dma_cs_n),
        .ready                  (rdy_to_dma),
        .hold_acknowledge       (holda),
        .dma_request            (drq),
        .data_bus_in            (xd_in),
        .data_bus_out           (xd_out),
        .io_read_n_in           (xior_n_in),
        .io_read_n_out          (u35_ior_n),
        .io_read_n_io           (u35_ior_release),
        .io_write_n_in          (xiow_n_in),
        .io_write_n_out         (u35_iow_n),
        .io_write_n_io          (u35_iow_release),
        .end_of_process_n_in    (1'b1),
        .end_of_process_n_out   (eop_n),
        .address_in             (xa_in),
        .address_out            (u35_address),
        .output_highst_address  (u35_high_address_oe),
        .hold_request           (hrq),
        .dma_acknowledge        (u35_dack_n),
        .address_enable         (xa_oe),
        .address_strobe         (u35_adstb),
        .memory_read_n          (xmemr_n),
        .memory_write_n         (xmemw_n)
    );

    assign  xa_out     = u35_address[7:0];
    assign  xd_oe      = u35_high_address_oe | (~dma_cs_n & ~xior_n_in);
    assign  xior_n_out = u35_ior_n | u35_ior_release;
    assign  xiow_n_out = u35_iow_n | u35_iow_release;


    //
    // U99 and U83: inverters
    //
    assign  hrq_dma_n   = ~hrq;
    assign  t_c         = ~eop_n;

    assign  dack0_brd_n = u35_dack_n[0];
    assign  dack_n      = u35_dack_n[3:1];
    assign  dack0       = ~dack0_brd_n;


    //
    // U17, U18 and U19: DMA address
    //
    // DMA AEN enables all three together, so they share one a_oe.
    //
    logic   [1:0]   u17_y_oe;

    ls244 u17_ls244 (
        .g1_n   (dma_aen_n),
        .g2_n   (dma_aen_n),
        .a      (u35_address[7:0]),
        .y      (a[7:0]),
        .y_oe   (u17_y_oe)
    );

    assign  a_oe = u17_y_oe[0];

    ls373 u18_ls373 (
        .clock  (clock),
        .g      (u35_adstb),
        .oe_n   (dma_aen_n),
        .d      (u35_address[15:8]),
        .q      (a[15:8]),
        .q_oe   ()                  // Same as U17
    );

    // The read address is DACK3 (RA) and DACK2 (RB), both active low: 1 for
    // channel 2, 2 for channel 3 and 3 for the other two.
    logic           u19_write_n = 1'b1;
    logic   [1:0]   u19_wa;
    logic   [3:0]   u19_d;

    always_ff @(posedge clock) begin
        u19_write_n <= wrt_dma_pg_reg_n;
        u19_wa      <= xa_in[1:0];
        u19_d       <= xd_in[3:0];
    end

    ls670 u19_ls670 (
        .clock  (clock),
        .gw_n   (u19_write_n),
        .wa     (u19_wa[0]),
        .wb     (u19_wa[1]),
        .d      (u19_d),
        .gr_n   (dma_aen_n),
        .ra     (dack_n[3]),
        .rb     (dack_n[2]),
        .q      (a[19:16]),
        .q_oe   ()                  // Same as U17
    );

endmodule

`default_nettype wire
