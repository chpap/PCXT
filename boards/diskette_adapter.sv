//
// diskette_adapter
// IBM 5 1/4-INCH DISKETTE DRIVE ADAPTER
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D, pages D-35 to
// D-38: logic sheets 3 to 6 of 6. The manual says that sheets 1 and 2 are not applicable.
// Page 2-89 and those after it describe the card. Comments name the parts by their
// reference designators on those sheets.
//
//   Sheet 3, D-35
//     P1             the expansion slot
//     P2, J1         connectors for drives 1 and 2 (A and B), and for 3 and 4 (C and D)
//     U8, U9  7438   drivers to the drives
//     U18     LS240  signals from the drives         ls240
//   Sheet 4, D-36
//     U6      uPD765 diskette controller             upd765
//     U7      MC3487 drivers for IRQ6 and DRQ2
//     U17     LS273  digital output register         ls273
//     U25     LS175  delays DRQ                      ls175
//     U28     LS245  data bus buffer                 ls245
//     U26     LS30, U12-U16, U27                     gates, in this file
//   Sheet 5, D-37
//     U4, U5, U12, U14                               gates, in this file
//
// Differences from the drawings
//   What carries the bits of a real diskette is not here, because upd765 gets whole
//   sectors from its drives instead (see upd765.sv and sd_diskette.sv):
//
//   - All of sheet 6: the data separator. Its three main parts, U19 to U21, are IBM's own
//     modules (5564252, 4217812 and 4217813), and the drawing does not show what is in
//     them. Part of the circuit is analog.
//   - On sheet 5, the write precompensation (U10, U11) and the write clock (U2, U3). A
//     divider makes the 2 MHz for U25.
//   - On P2 and J1, READ DATA, WRITE DATA, WRITE ENABLE and INDEX. The ports from track on
//     take their place, for the drives on P2 only.
//
// I/O ports
//   3F2h  digital output register, write only
//           bits 1-0   drive select. The drive's motor must be on too
//           bit 2      0 = reset the controller
//           bit 3      1 = let IRQ6 and DRQ2 through
//           bits 7-4   motors of drives D to A
//   3F4h  main status register of the controller
//   3F5h  data register of the controller
//
//   The card does not decode all of the address: a write to any port from 3F0h to 3F3h
//   goes to the digital output register, and 3F0h and 3F1h also reach the controller. It
//   drives the bus for a read of any port from 3F0h to 3F7h.
//
// The card uses IRQ6 and DMA channel 2. An overbar or a minus sign on the drawings becomes
// an _n suffix.
//
// clock is 50 MHz, and the slot's signals must be synchronous to it.
//
// Bench: boards/TESTBENCH/diskette_adapter_tb.sv
//

`default_nettype none

module diskette_adapter #(
    parameter   int             BYTE_CLOCKS = 400,      // see upd765
    parameter   int             STEP_CLOCKS = 50000
) (
    input   wire            clock,

    // P1: the expansion slot
    input   wire    [9:0]   a,                  // A31-A22
    input   wire    [7:0]   d_in,               // A09-A02
    output  wire    [7:0]   d_out,
    output  wire            d_oe,
    input   wire            aen,                // A11      1 = DMA owns the bus
    input   wire            ior_n,              // B14
    input   wire            iow_n,              // B13
    input   wire            reset_drv,          // B02
    input   wire            t_c,                // B27
    input   wire            dack2_n,            // B26
    output  wire            drq2,               // B06
    output  wire            irq6,               // B22
    output  wire            irq6_oe,

    // P2 and J1, outputs. The last three are the same on both
    output  wire    [4:1]   drive_select_n,
    output  wire    [4:1]   motor_enable_n,
    output  wire            step_n,
    output  wire            direction_n,        // 0 = away from track 0
    output  wire            select_head_1_n,

    // P2 and J1, inputs. They have pull-ups: 1 when no drive is connected
    input   wire            p2_write_protect_n,
    input   wire            p2_track_0_n,
    input   wire            j1_write_protect_n,
    input   wire            j1_track_0_n,

    // P2, sectors in place of data bits: see upd765
    input   wire    [6:0]   track,
    input   wire    [7:0]   sectors,
    output  wire            start,
    output  wire            write_sector,
    output  wire    [7:0]   sector,
    input   wire            busy,
    input   wire            done,
    input   wire            error,
    output  wire    [8:0]   buffer_address,
    output  wire    [7:0]   buffer_wdata,
    output  wire            buffer_write,
    input   wire    [7:0]   buffer_rdata
);

    //
    // Sheet 4: address decode, 3F0h to 3F7h
    //
    wire            u27_10  = ~(a[3] | aen);
    wire            u26_8_n = ~(&a[9:4] & u27_10);              // LS30


    //
    // Sheet 5: DMA acknowledge
    //
    wire            dma_gate;                                   // DOR bit 3
    wire            u12_9   = ~dack2_n;
    wire            tc      = t_c & u12_9;                      // U14
    wire            dack_n  = ~(u12_9 & dma_gate);              // U5


    //
    // Sheet 4: read and write, for the ports and for DMA
    //
    wire            u14_6_n = u26_8_n & dack_n;
    wire            rd_n    = ior_n | u14_6_n;                  // U13
    wire            wr_n    = iow_n | u14_6_n;                  // U13


    //
    // U28: data bus buffer. It always drives one of its sides
    //
    wire    [7:0]   bd;                         // the card's own bus, as the slot drives it
    wire    [7:0]   u6_d;

    ls245 u28_ls245 (
        .dir        (rd_n),                     // 1 = from the slot to the card
        .oe_n       (1'b0),
        .a_in       (d_in),
        .a_out      (d_out),
        .a_oe       (d_oe),
        .b_in       (u6_d),
        .b_out      (bd),
        .b_oe       ()
    );


    //
    // U17: digital output register
    //
    wire            u13_11  = wr_n | a[2];
    wire            u13_8   = u26_8_n | u13_11;
    wire    [7:0]   dor;

    ls273 u17_ls273 (
        .clock      (clock),
        .clr_n      (~reset_drv),               // U12
        .clk        (u13_8),
        .d          (bd),
        .q          (dor)
    );

    assign  dma_gate = dor[3];


    //
    // Drive select and motor enable. U15 and U16 are 7438s
    //
    wire            enable_drive_3_4   = dor[1];
    wire            enable_drive_3_4_n = ~dor[1];               // U12

    wire            u27_1  = ~(dor[1] | dor[0]);
    wire            u14_11 = dor[0] & enable_drive_3_4_n;
    wire            u27_4  = ~(enable_drive_3_4_n | dor[0]);
    wire            u14_3  = dor[0] & dor[1];

    assign  motor_enable_n    = ~dor[7:4];
    assign  drive_select_n[1] = ~(u27_1  & dor[4]);
    assign  drive_select_n[2] = ~(u14_11 & dor[5]);
    assign  drive_select_n[3] = ~(u27_4  & dor[6]);
    assign  drive_select_n[4] = ~(u14_3  & dor[7]);


    //
    // U18: signals from the drives. Half of it is for P2 and half for J1, and one of them
    // is on. INDEX and READ DATA are not used
    //
    wire    [7:0]   u18_y;
    wire    [1:0]   u18_y_oe;
    wire            write_protect = u18_y_oe[1] ? u18_y[5] : u18_y[1];
    wire            track_0       = u18_y_oe[1] ? u18_y[6] : u18_y[2];

    ls240 u18_ls240 (
        .g1_n       (enable_drive_3_4),
        .g2_n       (enable_drive_3_4_n),
        .a          ({1'b1, j1_track_0_n, j1_write_protect_n, 1'b1,
                      1'b1, p2_track_0_n, p2_write_protect_n, 1'b1}),
        .y_n        (u18_y),
        .y_oe       (u18_y_oe)
    );


    //
    // U6: diskette controller. A1 is its chip select
    //
    wire            u6_drq;
    wire            u6_int;
    wire            u6_seek;
    wire            u6_step;
    wire            u6_direction;
    wire            u6_head;

    upd765 #(
        .BYTE_CLOCKS    (BYTE_CLOCKS),
        .STEP_CLOCKS    (STEP_CLOCKS)
    ) u6_upd765 (
        .clock          (clock),
        .reset          (~dor[2]),              // U12

        .cs_n           (a[1]),
        .a0             (a[0]),
        .rd_n           (rd_n),
        .wr_n           (wr_n),
        .d_in           (bd),
        .d_out          (u6_d),
        .int_out        (u6_int),

        .drq            (u6_drq),
        .dack_n         (dack_n),
        .tc             (tc),

        .seek           (u6_seek),
        .step           (u6_step),
        .direction      (u6_direction),
        .head           (u6_head),
        .track0         (track_0 & u6_seek),    // U4
        .write_protect  (write_protect),        // U4 is not connected here
        .track          (track),
        .sectors        (sectors),

        .start          (start),
        .write_sector   (write_sector),
        .sector         (sector),
        .busy           (busy),
        .done           (done),
        .error          (error),

        .buffer_address (buffer_address),
        .buffer_wdata   (buffer_wdata),
        .buffer_write   (buffer_write),
        .buffer_rdata   (buffer_rdata)
    );

    // U4 on sheet 5, then U8 and U9 on sheet 3
    assign  step_n          = ~(u6_step & u6_seek);
    assign  direction_n     = ~u6_direction;
    assign  select_head_1_n = ~u6_head;


    //
    // U25: DRQ goes through its four flip-flops at 2 MHz, which DACK clears
    //
    logic   [4:0]   divider  = 5'd0;
    logic           two_mhz  = 1'b0;
    wire    [3:0]   u25_q;

    always_ff @(posedge clock) begin
        divider <= (divider == 5'd24) ? 5'd0 : divider + 1'b1;
        two_mhz <= (divider < 5'd12);
    end

    ls175 u25_ls175 (
        .clock      (clock),
        .clr_n      (dack_n),
        .clk        (two_mhz),
        .d          ({u25_q[2:0], u6_drq}),
        .q          (u25_q),
        .q_n        ()
    );


    //
    // U7: IRQ6 and DRQ2. The slots have no released state for DRQ: it reads 0
    //
    assign  drq2    = u25_q[3] & dma_gate;
    assign  irq6    = u6_int;
    assign  irq6_oe = dma_gate;

endmodule

`default_nettype wire
