//
// sb12
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 12 OF 12: I/O CHANNEL
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-11. Comments name the parts by their reference designators on that sheet.
//
//   J1-J5    62-pin connectors   the five expansion slots
//   P1, P2   power connectors    only POWER GOOD, P1 pin 1, exists here
//   C5-C7                        decoupling capacitors, not needed here
//
// What it does
//   Joins the five expansion slots to the system buses. All slots are wired in
//   parallel, so a card works in any of them.
//
//   Pin   Signal        Pin       Signal         Pin       Signal
//   A01   I/O CH CK     B02       RESET DRV      B17       DACK1
//   A02   D7            B04       IRQ2           B18       DRQ1
//    to                 B06       DRQ2           B19       DACK0
//   A09   D0            B08       HRQ I/O CH     B20       CLK
//   A10   I/O CH RDY    B11       MEMW           B21       IRQ7
//   A11   AEN           B12       MEMR            to
//   A12   A19           B13       IOW            B25       IRQ3
//    to                 B14       IOR            B26       DACK2
//   A31   A0            B15       DACK3          B27       T/C
//                       B16       DRQ3           B28       ALE
//                                                B30       OSC
//
//   The rest are power: B01, B10 and B31 ground, B03 and B29 +5 V, B05 -5 V,
//   B07 -12 V, B09 +12 V.
//
// Ports
//   The first group are the off-sheet connections on the drawing, with the sheets
//   they go to in the comments. The second group, slot_*, are the pins of the
//   slots. An overbar becomes an _n suffix.
//
//   Pins that only the system board drives are the same in every slot, so there is
//   one output for all five. Pins that a card can drive have one input for each
//   slot, with the slot number, 1 to 5 for J1 to J5, as the first index.
//
//   There are no internal tri-states. D and the IRQ lines, which a card can
//   release, have an _oe input for each slot. slot_d_out[n] is what card n drives
//   on D, and slot_d_in[n] is what it sees, without what it drives itself. d_in
//   must be the bus as driven by the OTHER sheets only, and FF when none does.
//
//   A released line reads as on the board:
//     D             1
//     IRQ           1. The 8259A has pull-ups. It needs a rising edge, so a line
//                   that stays high does not interrupt
//     I/O CH CK, I/O CH RDY and HRQ I/O CH
//                   1. Pull-ups on sheet 4. Cards must pull them low or release
//                   them, so the slots are ANDed
//     DRQ           0. A real board leaves these floating, and software keeps the
//                   channels without a card masked
//
//   For an empty slot tie slot_d_oe, slot_irq_oe and slot_drq to 0, and
//   slot_io_ch_ck_n, slot_io_ch_rdy and slot_hrq_io_ch_n to 1.
//
// Clocks
//   There are none: everything is combinational. CLK and OSC are ordinary signals
//   that change on the FPGA clock. Cards must run on the FPGA clock and not use
//   these as clocks.
//

`default_nettype none

module sb12 (
    // Power supply, P1
    input   wire            p1_pwr_good,        // P1 pin 1
    output  logic           pwr_good,           // (3)

    // System buses. The commands and A are the merged ones, which no card drives.
    input   wire    [19:0]  a,                  // (3)
    input   wire    [7:0]   d_in,               // (3)
    output  logic   [7:0]   d_out,              // (3)
    output  logic           d_oe,
    input   wire            ior_n,              // (3)
    input   wire            iow_n,              // (3)
    input   wire            memr_n,             // (3)
    input   wire            memw_n,             // (3)

    // Clocks and status
    input   wire            clk,                // (7)      4.77 MHz
    input   wire            osc,                // (3)      14.31818 MHz
    input   wire            t_c,                // (6)      Terminal count
    input   wire            aen,                // (7)      1 = DMA owns the bus
    input   wire            reset_drv,          // (4)
    input   wire            dack0_n,            // (7)      0 = refresh cycle
    input   wire    [3:1]   dack_n,             // (6)
    input   wire            ale,                // (3)

    // From the cards
    output  logic           io_ch_ck_n,         // (4)      Error on a card
    output  logic           io_ch_rdy,          // (4)      0 = extend the cycle
    output  logic           hrq_io_ch_n,        // (4)      Hold request
    output  logic   [7:2]   irq,                // (3)
    output  logic   [3:1]   drq,                // (6)

    // J1 to J5, the same in every slot
    output  logic   [19:0]  slot_a,             // A31-A12
    output  logic           slot_ior_n,         // B14
    output  logic           slot_iow_n,         // B13
    output  logic           slot_memr_n,        // B12
    output  logic           slot_memw_n,        // B11
    output  logic           slot_clk,           // B20
    output  logic           slot_osc,           // B30
    output  logic           slot_t_c,           // B27
    output  logic           slot_aen,           // A11
    output  logic           slot_reset_drv,     // B02
    output  logic   [3:0]   slot_dack_n,        // B15, B26, B17, B19
    output  logic           slot_ale,           // B28

    // J1 to J5, one for each slot
    output  logic   [7:0]   slot_d_in       [1:5],  // A02-A09
    input   wire    [7:0]   slot_d_out      [1:5],
    input   wire            slot_d_oe       [1:5],
    input   wire            slot_io_ch_ck_n [1:5],  // A01
    input   wire            slot_io_ch_rdy  [1:5],  // A10
    input   wire            slot_hrq_io_ch_n[1:5],  // B08
    input   wire    [7:2]   slot_irq        [1:5],  // B21-B25, B04
    input   wire    [7:2]   slot_irq_oe     [1:5],
    input   wire    [3:1]   slot_drq        [1:5]   // B16, B06, B18
);

    //
    // P1
    //
    assign  pwr_good       = p1_pwr_good;


    //
    // J1 to J5: from the system board to the cards
    //
    assign  slot_a         = a;
    assign  slot_ior_n     = ior_n;
    assign  slot_iow_n     = iow_n;
    assign  slot_memr_n    = memr_n;
    assign  slot_memw_n    = memw_n;
    assign  slot_clk       = clk;
    assign  slot_osc       = osc;
    assign  slot_t_c       = t_c;
    assign  slot_aen       = aen;
    assign  slot_reset_drv = reset_drv;
    assign  slot_dack_n    = {dack_n, dack0_n};
    assign  slot_ale       = ale;


    //
    // J1 to J5: data
    //
    // One card at most drives D at a time. Each card also gets the data of the
    // others, because a DMA transfer can go from one card to another: from a memory
    // card to a disk card, for example.
    //
    always_comb begin
        d_out = 8'hFF;
        d_oe  = 1'b0;
        for (int i = 1; i <= 5; i++)
            if (slot_d_oe[i]) begin
                d_out = d_out & slot_d_out[i];
                d_oe  = 1'b1;
            end
    end

    generate
        for (genvar n = 1; n <= 5; n++) begin : g_slot
            always_comb begin
                slot_d_in[n] = d_in;
                for (int i = 1; i <= 5; i++)
                    if (i != n && slot_d_oe[i])
                        slot_d_in[n] = slot_d_in[n] & slot_d_out[i];
            end
        end
    endgenerate


    //
    // J1 to J5: from the cards to the system board
    //
    always_comb begin
        io_ch_ck_n  = 1'b1;
        io_ch_rdy   = 1'b1;
        hrq_io_ch_n = 1'b1;
        irq         = 6'b111111;
        drq         = 3'b000;
        for (int i = 1; i <= 5; i++) begin
            io_ch_ck_n  = io_ch_ck_n  & slot_io_ch_ck_n[i];
            io_ch_rdy   = io_ch_rdy   & slot_io_ch_rdy[i];
            hrq_io_ch_n = hrq_io_ch_n & slot_hrq_io_ch_n[i];
            irq         = irq & (slot_irq[i] | ~slot_irq_oe[i]);
            drq         = drq | slot_drq[i];
        end
    end

endmodule

`default_nettype wire
