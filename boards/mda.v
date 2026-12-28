//
// mda
// IBM MONOCHROME DISPLAY AND PARALLEL PRINTER ADAPTER
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// Logic 3 to 12 of 12, pages D-14 to D-23. The manual says that sheets 1 and 2
// are not applicable. Comments name the parts by their reference designators,
// and the sections below follow the sheets.
//
//   U60          LS244   address buffer, status register         ls244
//   U18-U16      LS157   video RAM address multiplexer           ls157
//   U35          MC6845  CRT controller                          crtc6845
//   U15-U8       2114    video RAM, 4 KB                         sram2114
//   U7           LS139   video RAM chip selects                  ls139
//   U24          LS153   dot clock and ROM address select        ls153
//   U1           S174    dot counter                             ls174
//   U5           S112A   character clock, write pulse            ls112
//   U4           LS74    CPU access synchronizer                 ls74
//   U55          LS174   CRT controller output delay             ls174
//   U50-U52      LS138   I/O and memory decodes                  ls138
//   U42          LS139   read gates, box-drawing characters      ls139
//   U45          LS74    6845 enable, light pen latch            ls74
//   U28          LS393   blink dividers                          ls393
//   U31, U30     LS273   attribute latches                       ls273
//   U47-U49      LS138   attribute decodes                       ls138
//   U29          LS175   attribute latch                         ls175
//   U22, U19     LS244   CPU data to the video RAM               ls244
//   U21, U20     LS374   video RAM data to the CPU               ls374
//   U23          LS245   data bus transceiver                    ls245
//   U58          LS175   mode register                           ls175
//   U63          LS157   color multiplexer                       ls157
//   U64          LS244   video output drivers                    in this file
//   U101         S74     video output latch                      ls74
//   U41          LS374   printer data latch                      ls374
//   U39          LS174   printer control latch                   ls174
//   U61          LS155   printer port decodes                    ls155
//   U40          LS244   printer data readback                   ls244
//   U37          LS240   printer status and control readback     ls240
//   U34          LS273   character latch                         ls273
//   U33          MK36000 character generator ROM                 rom8kx8
//   U32          LS166   dot shift register                      ls166
//   U2, U3, U6, U25-U27, U36, U38, U43, U44, U46, U53, U54, U56, U57, U59, U62
//                        gates and buffers                       in this file
//
//   The scan is faint at U101, so that designator is a best reading.
//
// What the CPU sees
//   B0000-B7FFF   video RAM. The 4 KB repeat 8 times, as A12-A14 are not decoded.
//                 Even bytes are characters, odd bytes are attributes
//   3B0-3B7       6845: address register at even ports, data at odd ones
//   3B8           mode register: bit 0 high resolution, bit 3 video enable, bit 5
//                 blink enable
//   3B9           any access sets the light pen latch
//   3BA           status: bit 0 horizontal sync, bit 1 light pen latch, bit 2 light
//                 pen switch, bit 3 video
//   3BB           any access clears the light pen latch
//   3BC           printer data
//   3BD           printer status: bit 3 -ERROR, 4 SLCT, 5 PE, 6 -ACK, 7 not BUSY
//   3BE           printer control: bit 0 STROBE, 1 AUTO FD XT, 2 -INIT, 3 SLCT IN,
//                 4 interrupt enable
//
//   Two things follow from the drawing that software has to know:
//   - Bit 0 of the mode register gates the dot clock. Until it is set there is no
//     character clock, so an access to the video RAM or the 6845 never gets I/O CH
//     RDY and the CPU stops for good. The BIOS sets it first.
//   - U50 decodes 3B8-3BB for reads and writes alike. Reading 3B8 therefore loads
//     the mode register, from a data bus that nothing drives.
//
// Ports
//   The I/O slot, J1 to J4, the clock, and the dot clock for whatever converts the
//   picture for a modern screen. An overbar or a minus sign becomes an _n suffix.
//
//   There are no internal tri-states. The data bus is split into _in, _out and
//   _oe: when _oe is 0, the card leaves the bus alone. Undriven lines of the
//   card's own buses read 1. io_ch_rdy reads 1 when the card releases it, so the
//   cards' lines can be ANDed.
//
// Clocks
//   clock is 50 MHz, runs everything, and all inputs must be synchronous to it.
//   The 16.257 MHz oscillator is made here from clock, so single dots last 3 or 4
//   clocks and are right on average. One character is 9 dots.
//
// Differences from the drawing
//   - The oscillator stays high for exactly 2 clocks. U5 samples the dot counter
//     on the falling edge, half a dot after it changed, and this keeps the two in
//     order.
//   - U33 latches its address when CE falls, and rom8kx8 does not. The address
//     holds for the whole character, so it makes no difference.
//   - The crtc6845 core has no reset input, no light pen registers (they read 0)
//     and no interlace, and lets the CPU read registers that a real 6845 does not.
//   - J1 picks an external clock for a color monitor that the drawing leaves
//     unconnected. With J1_INSTALLED the dot clock stands still.
//   - The printer control lines are open-collector on the card, so a device could
//     pull them low and the CPU would see that at 3BE. Here they are plain outputs.
//
// The character generator ROM is copyrighted by IBM and is not in the repository:
// scripts/download_roms.sh fetches it. Its first 2 KB hold lines 0 to 7 of each
// character and the next 2 KB lines 8 to 13. The other 4 KB are the fonts of the
// Color/Graphics adapter, which uses the same chip.
//

`default_nettype none

module mda #(
    // The file in U33, empty for an empty socket. See rom8kx8
    parameter               U33_FILE     = "",
    parameter               J1_INSTALLED = 1'b0
) (
    input   wire            clock,

    // I/O slot
    input   wire    [19:0]  a,
    input   wire    [7:0]   d_in,
    output  wire    [7:0]   d_out,
    output  wire            d_oe,
    input   wire            aen,
    input   wire            ior_n,
    input   wire            iow_n,
    input   wire            memr_n,
    input   wire            memw_n,
    input   wire            clk,                // CLK, 4.77 MHz
    input   wire            reset_drv,
    output  wire            io_ch_rdy,
    output  wire            irq7,
    output  wire            irq7_oe,

    // J3, display. The IBM 5151 uses the last four
    output  wire            red,                // pin 3
    output  wire            green,              // pin 4
    output  wire            blue,               // pin 5
    output  wire            high_light,         // pin 6
    output  wire            video,              // pin 7
    output  wire            horiz_drive,        // pin 8
    output  wire            vert_drive_n,       // pin 9

    // Not on a connector: video changes on the rising edges of this
    output  wire            dotclk,

    // J2, light pen
    input   wire            lpen_input,         // pin 1
    input   wire            lpen_sw,            // pin 3

    // J4, printer
    output  wire            strobe_n,           // pin 1
    output  wire    [7:0]   data,               // pins 2 to 9
    input   wire            ack_n,              // pin 10
    input   wire            busy,               // pin 11
    input   wire            pe,                 // pin 12
    input   wire            slct,               // pin 13
    output  wire            auto_fd_xt_n,       // pin 14
    input   wire            error_n,            // pin 15
    output  wire            init_n,             // pin 16
    output  wire            slct_in_n           // pin 17
);

    //
    // Signals between the sheets
    //
    wire    [3:0]   ba;                 // Sheet 3
    wire            reset;
    wire            reset_n;

    wire    [7:0]   cc;                 // Sheet 4: character and attribute buses
    wire    [7:0]   at;
    wire    [3:0]   ra;
    wire            cursor;
    wire            hsync;
    wire            vsync;
    wire            dispen;

    wire            jumper;             // Sheet 5
    wire            jumper_n;
    wire            cerom_n;
    wire            q5;
    wire            sh_ld_n;
    wire            we_n;
    wire            cacs_cclk;
    wire            cclk;
    wire            cclk_n;
    wire            xack;
    wire            roma11;
    wire            clr_video_n;
    wire            cursor_dly;
    wire            cursor_dly_n;
    wire            dispen_dly;
    wire            dispen_dly_n;
    wire            hsync_dly;
    wire            vsync_dly;

    wire            e;                  // Sheet 6
    wire            e_6845;
    wire            grpdcd;
    wire            cs_6845_n;
    wire            cs_6845;
    wire            sel1_n;
    wire            lpenstb;
    wire            rdgate_cc_n;
    wire            rdgate_at_n;
    wire            cpumsel_n;
    wire            datagate_n;

    wire            i_b;                // Sheet 7
    wire    [7:0]   attr;
    wire            alpha_dots;
    wire            bw_video;
    wire            serin;

    wire    [7:0]   bd;                 // Sheet 8

    wire            hres_n;             // Sheet 9
    wire            video_enable;
    wire            enable_blink;
    wire            enable_blink_n;
    wire            lvideo;
    wire            serdata;

    wire            irqen;              // Sheet 10
    wire            irqen_n;
    wire            rpa_n;
    wire            rpb_n;
    wire            rpc_n;

    wire            cgen_bit0;          // Sheet 12
    wire            s_dots;
    wire            lcc7;
    wire            lcc6;
    wire            lcc5;


    // ------------------------------------------------------------------------
    // Sheet 3: I/O slot
    // ------------------------------------------------------------------------

    // U60: one half buffers A0-A3, the other is the status register on sheet 6
    wire    [7:0]   u60_y;
    wire    [1:0]   u60_y_oe;
    wire            status_sel_n;

    ls244 u60_ls244 (
        .g1_n   (status_sel_n),
        .g2_n   (1'b0),
        .a      ({a[3:0], lvideo, lpen_sw, lpenstb, hsync_dly}),
        .y      (u60_y),
        .y_oe   (u60_y_oe)
    );

    assign  ba      = u60_y[7:4];

    // U59 buffers RESET DRV and three commands, which keep their names here. U56
    assign  reset   = reset_drv;
    assign  reset_n = ~reset;


    // ------------------------------------------------------------------------
    // Sheet 4: CRT controller and video RAM
    // ------------------------------------------------------------------------

    //
    // U35: 6845 CRT controller, clocked by the falling edge of -CCLK
    //
    wire    [7:0]   u35_d_out;
    wire            u35_d_oe;
    wire    [13:0]  ma;
    wire    [4:0]   u35_ra;
    reg             prev_cclk_n = 1'b1;

    always @(posedge clock)
        prev_cclk_n <= cclk_n;

    crtc6845 u35_6845 (
        .clk            (clock),
        .divclk         (prev_cclk_n & ~cclk_n),
        .cs             (cs_6845),
        .a0             (ba[0]),
        .write          (e_6845 & ~iow_n),
        .read           (e_6845 & iow_n),
        .bus            (bd),
        .bus_out        (u35_d_out),
        .lock           (1'b0),
        .hsync          (hsync),
        .vsync          (vsync),
        .display_enable (dispen),
        .cursor         (cursor),
        .mem_addr       (ma),
        .row_addr       (u35_ra),
        .line_reset     ()
    );

    // The address register is write-only
    assign  u35_d_oe = cs_6845 & e_6845 & iow_n & ba[0];
    assign  ra       = u35_ra[3:0];

    //
    // U18, U17, U16: the video RAM address, from the 6845 or from the CPU
    //
    wire    [9:0]   rma;
    wire            u16_3y;
    wire            u16_4y;

    ls157 u18_ls157 (
        .sel    (cacs_cclk),
        .g_n    (1'b0),
        .a      (ma[3:0]),
        .b      ({a[4], ba[3:1]}),
        .y      (rma[3:0])
    );

    ls157 u17_ls157 (
        .sel    (cacs_cclk),
        .g_n    (1'b0),
        .a      (ma[7:4]),
        .b      (a[8:5]),
        .y      (rma[7:4])
    );

    ls157 u16_ls157 (
        .sel    (cacs_cclk),
        .g_n    (1'b0),
        .a      ({1'b0, ma[10:8]}),
        .b      ({ba[0], a[11:9]}),
        .y      ({u16_4y, u16_3y, rma[9:8]})
    );

    //
    // U7: chip selects. The 6845 reads a character and its attribute together, and
    // the CPU selects one of them with A0. U2 and U27 keep the attribute RAM off
    // when the CPU wants a character
    //
    wire    [3:0]   u7a_y_n;
    wire    [3:0]   u7b_y_n;
    wire            u27_4;

    assign  u27_4 = ~(~cacs_cclk | ba[0]);

    ls139 u7a_ls139 (
        .g_n    (u16_4y),
        .a      (u16_3y),
        .b      (1'b0),
        .y_n    (u7a_y_n)
    );

    ls139 u7b_ls139 (
        .g_n    (u27_4),
        .a      (u16_3y),
        .b      (1'b0),
        .y_n    (u7b_y_n)
    );

    //
    // U15 to U8: video RAM. The first chip of each pair is the lower 1K
    //
    wire    [7:0]   cc_lo;              // U13, U15
    wire    [7:0]   cc_hi;              // U12, U14
    wire    [7:0]   at_lo;              // U9, U11
    wire    [7:0]   at_hi;              // U8, U10
    wire            cc_lo_oe;
    wire            cc_hi_oe;
    wire            at_lo_oe;
    wire            at_hi_oe;

    sram2114 u15_2114 (.clock(clock), .cs_n(u7a_y_n[0]), .we_n(we_n), .a(rma),
                       .io_in(cc[3:0]), .io_out(cc_lo[3:0]), .io_oe(cc_lo_oe));
    sram2114 u14_2114 (.clock(clock), .cs_n(u7a_y_n[1]), .we_n(we_n), .a(rma),
                       .io_in(cc[3:0]), .io_out(cc_hi[3:0]), .io_oe(cc_hi_oe));
    sram2114 u13_2114 (.clock(clock), .cs_n(u7a_y_n[0]), .we_n(we_n), .a(rma),
                       .io_in(cc[7:4]), .io_out(cc_lo[7:4]), .io_oe());
    sram2114 u12_2114 (.clock(clock), .cs_n(u7a_y_n[1]), .we_n(we_n), .a(rma),
                       .io_in(cc[7:4]), .io_out(cc_hi[7:4]), .io_oe());
    sram2114 u11_2114 (.clock(clock), .cs_n(u7b_y_n[0]), .we_n(we_n), .a(rma),
                       .io_in(at[3:0]), .io_out(at_lo[3:0]), .io_oe(at_lo_oe));
    sram2114 u10_2114 (.clock(clock), .cs_n(u7b_y_n[1]), .we_n(we_n), .a(rma),
                       .io_in(at[3:0]), .io_out(at_hi[3:0]), .io_oe(at_hi_oe));
    sram2114 u9_2114  (.clock(clock), .cs_n(u7b_y_n[0]), .we_n(we_n), .a(rma),
                       .io_in(at[7:4]), .io_out(at_lo[7:4]), .io_oe());
    sram2114 u8_2114  (.clock(clock), .cs_n(u7b_y_n[1]), .we_n(we_n), .a(rma),
                       .io_in(at[7:4]), .io_out(at_hi[7:4]), .io_oe());


    // ------------------------------------------------------------------------
    // Sheet 5: timing
    // ------------------------------------------------------------------------

    // J1, U2
    assign  jumper_n = ~J1_INSTALLED;
    assign  jumper   = ~jumper_n;

    //
    // OSC1: 16.257 MHz. An accumulator overflows 16257 times every 50000 clocks
    //
    localparam [15:0] OSC_STEP   = 16'd16257;
    localparam [15:0] OSC_MODULO = 16'd50000;

    reg     [15:0]  osc_phase = 16'd0;
    reg             osc_tick  = 1'b0;
    reg             osc       = 1'b0;

    always @(posedge clock) begin
        if (osc_phase >= OSC_MODULO - OSC_STEP) begin
            osc_phase <= osc_phase - (OSC_MODULO - OSC_STEP);
            osc_tick  <= 1'b1;
        end
        else begin
            osc_phase <= osc_phase + OSC_STEP;
            osc_tick  <= 1'b0;
        end
        osc <= (osc_phase >= OSC_MODULO - OSC_STEP) | osc_tick;
    end

    //
    // U24: the dot clock, and line 8 and up of the character generator
    //
    ls153 u24_ls153 (
        .a      (jumper),
        .b      (hres_n),
        .g_n    (2'b00),
        .c1     ({3'b000, osc}),
        .c2     ({2'b00, 1'b1, ra[3]}),
        .y      ({roma11, dotclk})
    );

    //
    // U1, with U3 and U27: the dot counter. With J1 open Q1 to Q5 go through nine
    // states, 00000 10000 11000 11100 11110 01111 00111 00011 00001. U1's sixth
    // flip-flop is not used
    //
    wire    [5:0]   u1_q;
    wire            q1 = u1_q[0];
    wire            q4 = u1_q[3];

    assign  q5 = u1_q[4];

    ls174 u1_s174 (
        .clock  (clock),
        .clr_n  (reset_n),
        .clk    (dotclk),
        .d      ({q5, u1_q[3:0], ~(q4 | (q5 & jumper_n))}),
        .q      (u1_q)
    );

    // U3, U54, U25
    assign  cerom_n = reset ^ (q4 & q5);
    assign  sh_ld_n = ~(q4 & q1);

    //
    // U5, with U2 and U57: the character clock. Q5 is high for 4 dots, and U5 adds
    // half a dot
    //
    wire            u5a_q;

    ls112 u5a_s112 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (jumper_n),
        .clk    (dotclk),
        .j      (q5),
        .k      (~q5),
        .q      (u5a_q),
        .q_n    ()
    );

    assign  cclk_n = ~(q5 | u5a_q);
    assign  cclk   = ~cclk_n;

    //
    // U5, with U3, U25 and U44: the write pulse, 3 dots in the CPU's half of the
    // character. U44 inverts the clock: the direct connection is cut on the drawing
    //
    wire            u5b_q;

    ls112 u5b_s112 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (1'b1),
        .clk    (~dotclk),
        .j      (q4 & q5),
        .k      (~(q4 & q5)),
        .q      (u5b_q),
        .q_n    ()
    );

    //
    // U4, with U3 and U25: gives the CPU one whole high half of CCLK. The first
    // half waits for the next Q4, the second ends the access when CCLK falls and
    // lets the CPU continue
    //
    wire            access_6845_n = ~(cs_6845 & e);
    wire            access_n      = cpumsel_n & access_6845_n;
    wire            u4a_q;
    wire            u4a_q_n;
    wire            xack_n;

    ls74 u4a_ls74 (
        .clock  (clock),
        .pr_n   (xack_n),
        .clr_n  (1'b1),
        .clk    (q4),
        .d      (access_n),
        .q      (u4a_q),
        .q_n    (u4a_q_n)
    );

    ls74 u4b_ls74 (
        .clock  (clock),
        .pr_n   (~access_n),
        .clr_n  (xack_n),
        .clk    (cclk_n),
        .d      (u4a_q),
        .q      (xack_n),
        .q_n    (xack)
    );

    // U26, U6
    assign  cacs_cclk = access_6845_n & u4a_q_n & cclk;
    assign  we_n      = ~(u5b_q & ~memw_n & u4a_q_n);

    // U36 drives I/O CH RDY during an access only
    assign  io_ch_rdy = access_n | xack;

    //
    // U55: the 6845's outputs wait for the character generator. Display enable and
    // the cursor go through twice
    //
    wire    [5:0]   u55_q;

    ls174 u55_ls174 (
        .clock  (clock),
        .clr_n  (reset_n),
        .clk    (cclk),
        .d      ({vsync, hsync, u55_q[1:0], cursor, dispen}),
        .q      (u55_q)
    );

    assign  dispen_dly   = u55_q[2];
    assign  cursor_dly   = u55_q[3];
    assign  hsync_dly    = u55_q[4];
    assign  vsync_dly    = u55_q[5];

    // U43, U44, U56
    assign  clr_video_n  = u55_q[0] | dispen_dly;
    assign  cursor_dly_n = ~cursor_dly;
    assign  dispen_dly_n = ~dispen_dly;


    // ------------------------------------------------------------------------
    // Sheet 6: decodes, status register, light pen
    // ------------------------------------------------------------------------

    // U53
    assign  e = ~(ior_n & iow_n);

    //
    // U52, with U46: I/O ports 3B0 to 3BF
    //
    wire    [7:0]   u52_y_n;
    wire            io_sel_n = u52_y_n[7];

    ls138 u52_ls138 (
        .a      (a[4]),
        .b      (a[5]),
        .c      (a[7]),
        .g2a_n  (aen),
        .g2b_n  (a[6]),
        .g1     (a[8] & a[9]),
        .y_n    (u52_y_n)
    );

    // U53, U43, U44
    assign  grpdcd    = ~io_sel_n;
    assign  cs_6845_n = io_sel_n | ba[3];
    assign  cs_6845   = ~cs_6845_n;

    //
    // U50: ports 3B8 to 3BB, for reads and writes
    //
    wire    [7:0]   u50_y_n;

    ls138 u50_ls138 (
        .a      (ba[0]),
        .b      (ba[1]),
        .c      (ba[2]),
        .g2a_n  (~e),
        .g2b_n  (io_sel_n),
        .g1     (ba[3]),
        .y_n    (u50_y_n)
    );

    assign  sel1_n       = u50_y_n[0];
    assign  status_sel_n = u50_y_n[2];

    //
    // U51, with U46: B0000 to B7FFF
    //
    wire    [7:0]   u51_y_n;

    ls138 u51_ls138 (
        .a      (a[15]),
        .b      (a[16]),
        .c      (a[17]),
        .g2a_n  (a[18]),
        .g2b_n  (memr_n & memw_n),
        .g1     (a[19]),
        .y_n    (u51_y_n)
    );

    assign  cpumsel_n = u51_y_n[6];

    //
    // U42: read gates
    //
    wire    [3:0]   u42a_y_n;

    ls139 u42a_ls139 (
        .g_n    (cpumsel_n),
        .a      (ba[0]),
        .b      (memr_n),
        .y_n    (u42a_y_n)
    );

    assign  rdgate_cc_n = u42a_y_n[0];
    assign  rdgate_at_n = u42a_y_n[1];

    // U57, U56, U46
    assign  datagate_n  = cpumsel_n & (~e | io_sel_n);

    //
    // U45: E for the 6845, from the first rise of CLK in a command to its end
    //
    ls74 u45a_s74 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (e),
        .clk    (clk),
        .d      (e),
        .q      (e_6845),
        .q_n    ()
    );

    //
    // U45: light pen latch
    //
    ls74 u45b_ls74 (
        .clock  (clock),
        .pr_n   (u50_y_n[1]),
        .clr_n  (u50_y_n[3]),
        .clk    (lpen_input),
        .d      (1'b1),
        .q      (lpenstb),
        .q_n    ()
    );


    // ------------------------------------------------------------------------
    // Sheet 7: attributes
    // ------------------------------------------------------------------------

    //
    // U28: cursor blink, 16 frames, and character blink, 32 frames
    //
    wire    [3:0]   u28a_q;
    wire    [3:0]   u28b_q;
    wire            cursor_blink = u28a_q[3];
    wire            blink        = u28b_q[0];

    ls393 u28a_ls393 (
        .clock  (clock),
        .clr    (reset),
        .a      (vsync_dly),
        .q      (u28a_q)
    );

    ls393 u28b_ls393 (
        .clock  (clock),
        .clr    (reset),
        .a      (cursor_blink),
        .q      (u28b_q)
    );

    //
    // U31, U30: attribute latches. With the video off, U31 holds attribute 00,
    // which displays nothing
    //
    wire    [7:0]   atx;

    ls273 u31_ls273 (
        .clock  (clock),
        .clr_n  (video_enable),
        .clk    (cclk),
        .d      (at),
        .q      (atx)
    );

    ls273 u30_ls273 (
        .clock  (clock),
        .clr_n  (reset_n),
        .clk    (q5),
        .d      (atx),
        .q      (attr)
    );

    //
    // U49, U48, U47: attributes with a meaning of their own. A foreground of 0 is
    // reverse video on background 7 and nothing on background 0. A foreground of 1
    // is underlined, on line 12
    //
    wire    [7:0]   u49_y_n;
    wire    [7:0]   u48_y_n;
    wire    [7:0]   u47_y_n;

    ls138 u49_ls138 (
        .a      (atx[0]),
        .b      (atx[1]),
        .c      (atx[2]),
        .g2a_n  (1'b0),
        .g2b_n  (1'b0),
        .g1     (1'b1),
        .y_n    (u49_y_n)
    );

    ls138 u48_ls138 (
        .a      (atx[4]),
        .b      (atx[5]),
        .c      (atx[6]),
        .g2a_n  (1'b0),
        .g2b_n  (1'b0),
        .g1     (1'b1),
        .y_n    (u48_y_n)
    );

    ls138 u47_ls138 (
        .a      (ra[0]),
        .b      (ra[1]),
        .c      (ra[2]),
        .g2a_n  (u49_y_n[1]),
        .g2b_n  (jumper),
        .g1     (ra[3]),
        .y_n    (u47_y_n)
    );

    //
    // U29, with U27 and U44: the decodes, in step with U30, and the ninth dot
    //
    wire    [3:0]   u29_q;
    wire    [3:0]   u29_q_n;

    ls175 u29_ls175 (
        .clock  (clock),
        .clr_n  (clr_video_n),
        .clk    (q5),
        .d      ({serdata,
                  ~u47_y_n[4],
                  ~(u49_y_n[0] | u48_y_n[7]),
                  ~(u49_y_n[0] | u48_y_n[0])}),
        .q      (u29_q),
        .q_n    (u29_q_n)
    );

    wire            nodsply_n = u29_q_n[0];
    wire            rvv       = u29_q[1];
    wire            underline = u29_q[2];

    assign  serin = u29_q[3];

    //
    // U46, U62, U43, U26, U3, U54: a blinking character goes off, except where the
    // cursor is, and the cursor goes over everything. Reverse video comes last
    //
    wire            blink_off_n = ~(blink & attr[7] & enable_blink & cursor_dly_n);
    wire            dots        = blink_off_n & nodsply_n & (s_dots | underline);

    assign  i_b        = enable_blink_n & attr[7];
    assign  alpha_dots = (cursor_blink & cursor_dly) | dots;
    assign  bw_video   = alpha_dots ^ rvv;


    // ------------------------------------------------------------------------
    // Sheet 8: data buses
    // ------------------------------------------------------------------------

    //
    // U22, U19: CPU data to both video RAM buses. U7 lets only one RAM write it
    //
    wire    [7:0]   u22_y;
    wire    [7:0]   u19_y;
    wire    [1:0]   u22_y_oe;
    wire    [1:0]   u19_y_oe;

    ls244 u22_ls244 (
        .g1_n   (we_n),
        .g2_n   (we_n),
        .a      (bd),
        .y      (u22_y),
        .y_oe   (u22_y_oe)
    );

    ls244 u19_ls244 (
        .g1_n   (we_n),
        .g2_n   (we_n),
        .a      (bd),
        .y      (u19_y),
        .y_oe   (u19_y_oe)
    );

    assign  cc = u22_y_oe[0] ? u22_y :
                 cc_lo_oe    ? cc_lo :
                 cc_hi_oe    ? cc_hi : 8'hFF;
    assign  at = u19_y_oe[0] ? u19_y :
                 at_lo_oe    ? at_lo :
                 at_hi_oe    ? at_hi : 8'hFF;

    //
    // U21, U20: video RAM data for the CPU, held from the end of its half of CCLK
    //
    wire    [7:0]   u21_q;
    wire    [7:0]   u20_q;
    wire            u21_q_oe;
    wire            u20_q_oe;

    ls374 u21_ls374 (
        .clock  (clock),
        .oc_n   (rdgate_cc_n),
        .clk    (xack),
        .d      (cc),
        .q      (u21_q),
        .q_oe   (u21_q_oe)
    );

    ls374 u20_ls374 (
        .clock  (clock),
        .oc_n   (rdgate_at_n),
        .clk    (xack),
        .d      (at),
        .q      (u20_q),
        .q_oe   (u20_q_oe)
    );

    //
    // BD bus. U23 drives it on writes. On reads, one of the registers does
    //
    wire    [7:0]   bd_read;
    wire    [7:0]   u23_a_out;
    wire            u23_a_oe;
    wire    [7:0]   u40_y;
    wire    [1:0]   u40_y_oe;
    wire    [7:0]   u37_y_n;
    wire    [1:0]   u37_y_oe;

    assign  bd_read = u21_q_oe    ? u21_q :
                      u20_q_oe    ? u20_q :
                      u35_d_oe    ? u35_d_out :
                      u60_y_oe[0] ? {4'hF, u60_y[3:0]} :
                      u40_y_oe[0] ? u40_y :
                      u37_y_oe[0] ? {u37_y_n[3:0], error_n, 3'b111} :
                      u37_y_oe[1] ? {3'b111, irqen, u37_y_n[7:4]} : 8'hFF;
    assign  bd      = u23_a_oe    ? u23_a_out : bd_read;

    ls245 u23_ls245 (
        .dir    (~(ior_n & memr_n)),    // U53
        .oe_n   (datagate_n),
        .a_in   (bd_read),
        .a_out  (u23_a_out),
        .a_oe   (u23_a_oe),
        .b_in   (d_in),
        .b_out  (d_out),
        .b_oe   (d_oe)
    );


    // ------------------------------------------------------------------------
    // Sheet 9: mode register and display connector
    // ------------------------------------------------------------------------

    //
    // U58: mode register, loaded at the end of the command. Bit 2, B/W, goes nowhere
    //
    wire    [3:0]   u58_q;
    wire    [3:0]   u58_q_n;

    ls175 u58_ls175 (
        .clock  (clock),
        .clr_n  (reset_n),
        .clk    (sel1_n),
        .d      ({bd[5], bd[3], bd[2], bd[0]}),
        .q      (u58_q),
        .q_n    (u58_q_n)
    );

    assign  hres_n         = u58_q_n[0];
    assign  video_enable   = u58_q[2];
    assign  enable_blink   = u58_q[3];
    assign  enable_blink_n = u58_q_n[3];

    //
    // U63: foreground color where there is a dot, background color elsewhere
    //
    ls157 u63_ls157 (
        .sel    (alpha_dots),
        .g_n    (dispen_dly_n),
        .a      ({i_b,     attr[4], attr[5], attr[6]}),
        .b      ({attr[3], attr[0], attr[1], attr[2]}),
        .y      ({high_light, blue, green, red})
    );

    //
    // U101: the video signal, one dot behind the colors
    //
    ls74 u101_s74 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (dispen_dly),
        .clk    (dotclk),
        .d      (bw_video),
        .q      (lvideo),
        .q_n    ()
    );

    // U64, U54
    assign  video        = lvideo;
    assign  horiz_drive  = hsync_dly;
    assign  vert_drive_n = vsync_dly ^ jumper_n;

    //
    // U42, with U25, U44 and U26: characters C0 to DF, which hold the box-drawing
    // characters, repeat their eighth dot in the ninth
    //
    wire    [3:0]   u42b_y_n;

    ls139 u42b_ls139 (
        .g_n    (lcc5),
        .a      (clr_video_n),
        .b      (~(lcc7 & lcc6)),
        .y_n    (u42b_y_n)
    );

    assign  serdata = ~u42b_y_n[1] & cgen_bit0;


    // ------------------------------------------------------------------------
    // Sheet 10: printer outputs
    // ------------------------------------------------------------------------

    //
    // U61, with U62 and U57: ports 3BC to 3BF, reads in half 1 and writes in half 2
    //
    wire    [3:0]   u61_y1_n;
    wire    [3:0]   u61_y2_n;
    wire            u62_8 = ~(ba[3] & ba[2] & grpdcd);

    ls155 u61_ls155 (
        .a      (ba[0]),
        .b      (ba[1]),
        .g1_n   (1'b0),
        .c1     (~(ior_n | u62_8)),
        .g2_n   (iow_n),
        .c2_n   (u62_8),
        .y1_n   (u61_y1_n),
        .y2_n   (u61_y2_n)
    );

    assign  rpa_n = u61_y1_n[0];
    assign  rpb_n = u61_y1_n[1];
    assign  rpc_n = u61_y1_n[2];

    //
    // U41: data, always driven
    //
    ls374 u41_ls374 (
        .clock  (clock),
        .oc_n   (1'b0),
        .clk    (u61_y2_n[0]),
        .d      (bd),
        .q      (data),
        .q_oe   ()
    );

    //
    // U39: control, with U38's open-collector drivers. -INIT goes through two
    //
    wire    [5:0]   u39_q;

    ls174 u39_ls174 (
        .clock  (clock),
        .clr_n  (reset_n),
        .clk    (u61_y2_n[2]),
        .d      (bd[5:0]),
        .q      (u39_q)
    );

    assign  strobe_n     = ~u39_q[0];
    assign  auto_fd_xt_n = ~u39_q[1];
    assign  init_n       = u39_q[2];
    assign  slct_in_n    = ~u39_q[3];
    assign  irqen        = u39_q[4];
    assign  irqen_n      = ~irqen;


    // ------------------------------------------------------------------------
    // Sheet 11: printer inputs. U36 puts -ERROR and IRQEN on BD, see sheet 8
    // ------------------------------------------------------------------------

    ls244 u40_ls244 (
        .g1_n   (rpa_n),
        .g2_n   (rpa_n),
        .a      (data),
        .y      (u40_y),
        .y_oe   (u40_y_oe)
    );

    // U56, U54, U57 and U38 invert, and U37 inverts again
    ls240 u37_ls240 (
        .g1_n   (rpb_n),
        .g2_n   (rpc_n),
        .a      ({slct_in_n, ~init_n, auto_fd_xt_n, strobe_n,
                  busy,      ~ack_n,  ~pe,          ~slct}),
        .y_n    (u37_y_n),
        .y_oe   (u37_y_oe)
    );

    // U57, U36: the interrupt
    assign  irq7    = ~ack_n;
    assign  irq7_oe = ~irqen_n;


    // ------------------------------------------------------------------------
    // Sheet 12: character generator
    // ------------------------------------------------------------------------

    //
    // U34, U33: character latch and ROM
    //
    wire    [7:0]   lcc;
    wire    [7:0]   u33_d;
    wire            u33_d_oe;
    wire    [7:0]   cgen;

    ls273 u34_ls273 (
        .clock  (clock),
        .clr_n  (1'b1),
        .clk    (cclk),
        .d      (cc),
        .q      (lcc)
    );

    rom8kx8 #(
        .MEM_FILE   (U33_FILE)
    ) u33_mk36000 (
        .clock  (clock),
        .cs_n   (cerom_n),
        .a      ({jumper, roma11, lcc, ra[2:0]}),
        .d      (u33_d),
        .d_oe   (u33_d_oe)
    );

    assign  cgen      = u33_d_oe ? u33_d : 8'hFF;
    assign  cgen_bit0 = cgen[0];
    assign  lcc5      = lcc[5];
    assign  lcc6      = lcc[6];
    assign  lcc7      = lcc[7];

    //
    // U32: dot shift register. Bit 7 is the leftmost dot
    //
    ls166 u32_ls166 (
        .clock      (clock),
        .clr_n      (clr_video_n),
        .clk        (dotclk),
        .clk_inh    (1'b0),
        .sh_ld_n    (sh_ld_n),
        .ser        (serin),
        .d          (cgen),
        .qh         (s_dots)
    );

endmodule

`default_nettype wire
