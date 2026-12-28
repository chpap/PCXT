//
// sb9
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 9 OF 12: DYNAMIC MEMORY EXTENDED
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-8. Comments name the parts by their reference designators on that sheet.
//
//   XU69-XU77  16K x 1  bank 2, 08000-0BFFF, optional   dram16kx1
//   XU85-XU93  16K x 1  bank 3, 0C000-0FFFF, optional   dram16kx1
//
// What it does
//   Holds the second 32 KB of RAM. Everything around it is on sheet 8.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
//   There are no internal tri-states. MD and MDP are split into _in, _out and _oe:
//   when md_oe is 0, sheet 8 drives them. md_in and mdp_in must be the buses as
//   driven by sheet 8 only.
//
// Clocks
//   clock runs the RAM chips, and all inputs must be synchronous to it.
//

`default_nettype none

module sb9 #(
    parameter               BANK2_INSTALLED = 1,    // 0 = empty sockets
    parameter               BANK3_INSTALLED = 1
) (
    input   wire            clock,

    input   wire    [3:2]   ras_n,              // (5)
    input   wire    [3:2]   cas_n,              // (5)
    input   wire            we_n,               // (8)
    input   wire    [6:0]   ma,                 // (8)

    input   wire    [7:0]   md_in,              // (8)
    output  logic   [7:0]   md_out,             // (8)
    input   wire            mdp_in,             // (8)      Parity bit
    output  logic           mdp_out,            // (8)
    output  logic           md_oe               // For MD and MDP
);

    //
    // XU69 to XU77 and XU85 to XU93: RAM. Bit 8 is parity.
    //
    logic   [8:0]   ram_din;
    logic   [8:0]   bank_q  [2:3];
    logic   [8:0]   bank_oe [2:3];

    assign  ram_din = {mdp_in, md_in};

    generate
        for (genvar b = 2; b < 4; b++) begin : g_bank
            for (genvar i = 0; i < 9; i++) begin : g_bit
                if ((b == 2) ? (BANK2_INSTALLED != 0) : (BANK3_INSTALLED != 0)) begin : g_chip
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
    assign  {mdp_out, md_out} = bank_oe[2][0] ? bank_q[2] : bank_q[3];
    assign  md_oe             = bank_oe[2][0] | bank_oe[3][0];

endmodule

`default_nettype wire
