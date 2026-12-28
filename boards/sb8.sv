//
// sb8
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 8 OF 12: DYNAMIC MEMORY
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-7. Comments name the parts by their reference designators on that sheet.
//
//   U12        LS245    D7-D0 to MD7-MD0                ls245
//   U62, U79   LS158    row and column address          ls158
//   U37-U45    16K x 1  bank 0, 00000-03FFF             dram16kx1
//   XU53-XU61  16K x 1  bank 1, 04000-07FFF, optional   dram16kx1
//   U94        LS280    parity                          ls280
//   U96        LS74     parity error                    ls74
//   U27 LS02, U80 LS125, U83 and U87 LS04, U97 LS08, U99 LS04
//                                                       gates, in this file
//   RN4        series resistors                         left out
//
//   The scan is faint at U62, U80, U96 and U97, so those designators are best
//   readings.
//
// What it does
//   Holds the first 32 KB of RAM, and what all four banks share: the data buffer,
//   the address multiplexer and the parity circuit. Sheet 9 has the other 32 KB.
//   Sheet 5 decodes the address and makes RAS, CAS and ADDR SEL.
//
//   Each bank is nine chips, for eight data bits and a parity bit, which makes the
//   number of ones odd. If a byte read from RAM has an even number, U96 is set at
//   the end of the read, and it stays set until ENB MEMORY PCK turns it off. On
//   sheet 4 it causes an NMI.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
//   There are no internal tri-states. A bus that this sheet can drive is split
//   into _in, _out and _oe: when _oe is 0, another sheet drives the bus.
//
//   Connect every _in to the bus as driven by the OTHER sheets only, without this
//   sheet's own _out, or combinational loops form. A bus that nothing drives has to
//   read as ones. For MD and MDP that is what TTL inputs do on their own, and it is
//   also correct parity, so an empty bank reads FF without a parity error.
//
// Clocks
//   clock runs the RAM chips and U96. All inputs must be synchronous to it. The
//   data is there one clock after CAS falls.
//
// Differences from the drawing
//   - The parity check takes MDP as driven by the RAM chips, not by U80. U80 drives
//     it only during writes, when U97 blocks it anyway, and the full bus would be a
//     combinational loop.
//

`default_nettype none

module sb8 #(
    parameter               BANK1_INSTALLED = 1     // 0 = empty sockets
) (
    input   wire            clock,

    // Address and data buses
    input   wire    [13:0]  a,                  // (3)
    input   wire    [7:0]   d_in,               // (3)
    output  logic   [7:0]   d_out,              // (3)
    output  logic           d_oe,

    // Commands
    input   wire            xmemr_n,            // (7). The drawing says 3
    input   wire            xmemw_n,            // (7)

    // RAM timing
    input   wire            ram_addr_sel_n,     // (5)      MEMORY ADDR SEL on this sheet
    input   wire            addr_sel,           // (5)      0 = row, 1 = column
    input   wire    [1:0]   ras_n,              // (5)
    input   wire    [1:0]   cas_n,              // (5)

    // To the RAM on sheet 9
    output  logic           we_n,               // (9)
    output  logic   [6:0]   ma,                 // (9)
    input   wire    [7:0]   md_in,              // (9)
    output  logic   [7:0]   md_out,             // (9)
    output  logic           md_oe,
    input   wire            mdp_in,             // (9)      Parity bit
    output  logic           mdp_out,            // (9)
    output  logic           mdp_oe,

    // Parity check
    input   wire            enb_memory_pck_n,   // (11)     1 clears the error
    output  logic           pck,                // (11)
    output  logic           pck_n               // (4)
);

    //
    // U87 and U83: write enable
    //
    assign  we_n = xmemw_n;


    //
    // U62 and U79: address multiplexer
    //
    // The outputs are inverted, which only changes where in the chips a byte ends up.
    //
    logic           u79_y4_n;

    ls158 u62_ls158 (
        .g_n    (1'b0),
        .s      (addr_sel),
        .a      (a[3:0]),
        .b      (a[10:7]),
        .y_n    (ma[3:0])
    );

    ls158 u79_ls158 (
        .g_n    (1'b0),
        .s      (addr_sel),
        .a      ({1'b1, a[6:4]}),
        .b      ({1'b1, a[13:11]}),
        .y_n    ({u79_y4_n, ma[6:4]})
    );


    //
    // U12: data
    //
    // XMEMR is DIR: 1 sends D (side A) to MD (side B), 0 the reverse.
    //
    logic   [7:0]   md_ram;             // MD as driven by the RAM of both sheets
    logic           mdp_ram;
    logic   [7:0]   u12_b_out;
    logic           u12_b_oe;

    ls245 u12_ls245 (
        .dir    (xmemr_n),
        .oe_n   (ram_addr_sel_n),
        .a_in   (d_in),
        .a_out  (d_out),
        .a_oe   (d_oe),
        .b_in   (md_ram),
        .b_out  (u12_b_out),
        .b_oe   (u12_b_oe)
    );


    //
    // U37 to U45 and XU53 to XU61: RAM. Bit 8 is parity.
    //
    logic   [8:0]   ram_din;
    logic   [8:0]   bank_q  [0:1];
    logic   [8:0]   bank_oe [0:1];

    assign  ram_din = {mdp_out, u12_b_out};

    generate
        for (genvar b = 0; b < 2; b++) begin : g_bank
            for (genvar i = 0; i < 9; i++) begin : g_bit
                if (b == 0 || BANK1_INSTALLED != 0) begin : g_chip
                    dram16kx1 u_dram (
                        .clock      (clock),
                        .ras_n      (ras_n[b]),
                        .cas_n      (cas_n[b]),
                        .we_n       (we_n),
                        .a          (ma),
                        .din        (ram_din[i]),
                        .dout       (bank_q[b][i]),
                        .dout_oe    (bank_oe[b][i])
                    );
                end
                else begin : g_empty
                    assign  bank_q[b][i]  = 1'b1;
                    assign  bank_oe[b][i] = 1'b0;
                end
            end
        end
    endgenerate

    // The nine chips of a bank drive together
    assign  {mdp_ram, md_ram} = bank_oe[0][0] ? bank_q[0] :
                                bank_oe[1][0] ? bank_q[1] : {mdp_in, md_in};

    logic           ram_oe;

    assign  ram_oe  = bank_oe[0][0] | bank_oe[1][0];
    assign  md_out  = u12_b_oe ? u12_b_out : md_ram;
    assign  md_oe   = u12_b_oe | ram_oe;


    //
    // U83, U97, U94 and U80: parity
    //
    // On a write, U94 counts the eight data bits and U80 stores EVEN as the ninth.
    // On a read it counts all nine, and ODD is 1 if they are right.
    //
    logic           u97_6;
    logic           u94_even;
    logic           u94_odd;

    assign  u97_6 = mdp_ram & ~xmemr_n;

    ls280 u94_ls280 (
        .d      ({u97_6, u12_b_oe ? u12_b_out : md_ram}),
        .even   (u94_even),
        .odd    (u94_odd)
    );

    assign  mdp_out = ~we_n ? u94_even : mdp_ram;
    assign  mdp_oe  = ~we_n | ram_oe;


    //
    // U27, U99 and U96: parity error
    //
    // The end of XMEMR clocks U96. Its own inverted output holds the preset, so that an error
    // stays until it is cleared.
    //
    logic           u27_10;

    assign  u27_10 = ~(ram_addr_sel_n | u94_odd);

    ls74 u96_ls74 (
        .clock  (clock),
        .pr_n   (pck_n),
        .clr_n  (~enb_memory_pck_n),
        .clk    (xmemr_n),
        .d      (u27_10),
        .q      (pck),
        .q_n    (pck_n)
    );

endmodule

`default_nettype wire
