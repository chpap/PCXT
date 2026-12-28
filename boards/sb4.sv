//
// sb4
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 4 OF 12: WAIT STATE GENERATOR
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-3. Comments name the parts by their reference designators on that sheet.
//
//   U82  LS74    wait state latch (one half)            ls74
//   U98  LS175   wait and DMA synchronizer              ls175
//   U67  LS74    hold acknowledge (one half)            ls74
//   U96  LS74    NMI mask (one half)                    ls74
//   TD2          delay line for DCLK                    in this file
//   U5   LS30, U50 LS02, U51, U83, U99 LS04, U52 LS00,
//   U64  LS20, U81 S00, U84 LS10, U97 LS08              gates, in this file
//
//   The scan is faint at U82 and U96, so those two designators are a best reading.
//
// What it does
//   - Gives every CPU I/O cycle one wait state, and drops RDY TO DMA at the start
//     of every DMA memory read except refresh. I/O CH RDY can stretch any cycle.
//   - Takes the bus from the 8088 for the 8237A: once a hold is requested and the
//     CPU is between bus cycles, it raises HOLDA, then AEN, then DMA AEN.
//   - Collects the NMI sources and masks them.
//   - Makes DCLK, the 8237A's clock, from CLK88 by lengthening its high time.
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix. RN1 pulls up
//   io_ch_rdy, hrq_io_ch_n and io_ch_ck_n: tie them to 1 when nothing drives them.
//
// Clocks
//   clock runs everything. All inputs must be synchronous to it, so signals that
//   come from outside the FPGA need synchronizers first.
//
//   CLK, CLK88 and DCLK are ordinary signals that change on clock. Do not use them
//   as clocks. Logic that runs at the 8237A's rate uses clock with the enables
//   dclk_posedge and dclk_negedge, each high for the one clock period that follows
//   the edge.
//
// Differences from the drawing
//   - The drawing gives no value for TD2. See TD2_CLOCKS.
//   - The I/O CH CK latch is a pair of cross-coupled gates on the drawing. Here a
//     flip-flop holds its state, so there is no combinational loop.
//

`default_nettype none

module sb4 #(
    // Delay of TD2 in periods of clock, at least 1. The 8237A-5 needs CLK high for
    // 80 ns and low for 68 ns. CLK88 is high for only 70 ns of its 210 ns, so any
    // delay from 10 to 72 ns works. 2 is 40 ns at 50 MHz, which makes DCLK roughly
    // symmetrical.
    parameter   TD2_CLOCKS  = 2
) (
    input   wire            clock,

    // Clocks
    input   wire            clk88,              // (3)
    input   wire            clk,                // (7)      CLK88 after its buffer
    output  logic           dclk,               // (6)
    output  logic           dclk_posedge,       // Not on the drawing: clock enable
    output  logic           dclk_negedge,       // Not on the drawing: clock enable

    // Reset
    input   wire            reset,              // (3)
    output  logic           reset_drv,          // (12)
    output  logic           reset_drv_n,        // (5,10,11)
    output  logic           run,                // The +RUN pin on the board

    // Wait states
    input   wire            io_ch_rdy,          // (12)     0 = extend the cycle
    input   wire            xior_n,             // (7)
    input   wire            xiow_n,             // (7)
    input   wire            xmemr_n,            // (7)
    input   wire            dack0_brd_n,        // (6)      0 = refresh cycle
    output  logic           rdy_n_wait,         // (3)      0 = ready, 1 = wait
    output  logic           rdy_to_dma,         // (6)

    // DMA arbitration
    input   wire    [2:0]   s_n,                // (3)      S2, S1, S0
    input   wire            lock_n,             // (3)
    input   wire            hrq_dma_n,          // (6)
    input   wire            hrq_io_ch_n,        // (12)
    output  logic           holda,              // (6)
    output  logic           aen_brd,            // (3,7)    1 = DMA owns the bus
    output  logic           aen_n,              // (3,5)    0 = DMA owns the bus
    output  logic           dma_wait_n,         // (3)
    output  logic           dma_aen_n,          // (6,7)

    // NMI
    input   wire            np_npi,             // (3)      8087 interrupt
    input   wire            np_instl_sw,        // (11)     1 = 8087 installed
    input   wire            pck_n,              // (8)      RAM parity error
    input   wire            io_ch_ck_n,         // (12)     Error on an adapter card
    input   wire            enable_io_ck_n,     // (11)     1 clears the I/O CH CK latch
    input   wire            xd7,                // (7)
    input   wire            wrt_nmi_reg_n,      // (5)
    output  logic           io_ch_ck,           // (11)
    output  logic           nmi                 // (3)
);

    //
    // U51: reset drivers
    //
    assign  reset_drv_n = ~reset;
    assign  reset_drv   = ~reset_drv_n;
    assign  run         = ~reset_drv_n;


    //
    // U98: LS175
    //
    // The drawing shows it in two pieces. Bit 2 belongs to the wait states and the
    // others to the DMA arbitration.
    //
    logic   [3:0]   u98_d;
    logic   [3:0]   u98_q;
    logic   [3:0]   u98_q_n;

    ls175 u98_ls175 (
        .clock  (clock),
        .clr_n  (reset_drv_n),
        .clk    (clk),
        .d      (u98_d),
        .q      (u98_q),
        .q_n    (u98_q_n)
    );


    //
    // U83, U84, U64 and U82: wait states
    //
    // The start of a command sets U82, which stops the CPU or the 8237A. The next
    // rising edge of CLK copies that into U98, which clears U82 again: one wait
    // state. While I/O CH RDY is low it presets U82, so the wait goes on.
    //
    // CPU memory cycles do not set U82, because U84 passes MEMR only during DMA. It
    // leaves out refresh (DACK0) too.
    //
    logic           u84_6;
    logic           u64_8;
    logic           u82_q_n;

    assign  u84_6 = ~(dack0_brd_n & aen_brd & ~xmemr_n);
    assign  u64_8 = ~(xior_n & xiow_n & u84_6);

    ls74 u82_ls74 (
        .clock  (clock),
        .pr_n   (io_ch_rdy),
        .clr_n  (u98_q_n[2]),
        .clk    (u64_8),
        .d      (1'b1),
        .q      (rdy_n_wait),
        .q_n    (u82_q_n)
    );

    assign  u98_d[2]   = rdy_n_wait;
    assign  rdy_to_dma = u82_q_n & u98_q_n[2];


    //
    // U52, U5, U83, U99 and U67: hold request and acknowledge
    //
    // The CPU can give up the bus when its status is passive (S2-S0 all high) and
    // LOCK is off. U98 samples that on the rising edge of CLK and U67 on the falling
    // edge. Once set, U67 holds itself through its preset until the request ends.
    //
    logic           hrq;
    logic           clk_n;
    logic           u67_q_n;

    assign  hrq      = ~(hrq_dma_n & hrq_io_ch_n);
    assign  clk_n    = ~clk88;
    assign  u98_d[3] = (&s_n) & lock_n & hrq;

    ls74 u67_ls74 (
        .clock  (clock),
        .pr_n   (u67_q_n),
        .clr_n  (hrq),
        .clk    (clk_n),
        .d      (u98_q[3]),
        .q      (holda),
        .q_n    (u67_q_n)
    );


    //
    // U98, U97 and U50: bus handover
    //
    // AEN follows HOLDA on the next CLK, and DMA WAIT follows AEN one CLK later.
    // DMA AEN needs both, so it starts last and ends together with AEN.
    //
    assign  u98_d[0]   = holda;
    assign  aen_brd    = u98_q[0];
    assign  aen_n      = u98_q_n[0];

    assign  u98_d[1]   = aen_brd;
    assign  dma_wait_n = u98_q_n[1];

    assign  dma_aen_n  = ~(u98_q[1] & u98_q[0]);


    //
    // U52 and U51: I/O CH CK latch
    //
    // Set by I/O CH CK low, and held until ENABLE I/O CK goes high. As on the board,
    // io_ch_ck still follows the pin while the latch is disabled, but only the
    // latched error reaches the NMI.
    //
    logic           io_ch_ck_held = 1'b0;
    logic           u52_8;

    assign  io_ch_ck = ~io_ch_ck_n | io_ch_ck_held;
    assign  u52_8    = ~(io_ch_ck & ~enable_io_ck_n);

    always_ff @(posedge clock)
        io_ch_ck_held <= ~u52_8;


    //
    // U81, U84, U96 and U97: NMI
    //
    // Writing 80h to the NMI register allows NMI and writing 00h masks it. Reset
    // masks it too.
    //
    logic           u81_11;
    logic           u84_8;
    logic           allow_nmi;

    assign  u81_11 = ~(np_npi & np_instl_sw);
    assign  u84_8  = ~(u81_11 & pck_n & u52_8);

    ls74 u96_ls74 (
        .clock  (clock),
        .pr_n   (1'b1),
        .clr_n  (reset_drv_n),
        .clk    (wrt_nmi_reg_n),
        .d      (xd7),
        .q      (allow_nmi),
        .q_n    ()
    );

    assign  nmi = u84_8 & allow_nmi;


    //
    // U51, TD2, R11, R12 and U52: DCLK
    //
    // DCLK rises with CLK88 and falls TD2 later than CLK88 does.
    //
    logic   [TD2_CLOCKS-1:0]    td2 = '1;
    logic                       prev_dclk = 1'b0;

    always_ff @(posedge clock)
        td2 <= TD2_CLOCKS'({td2, ~clk});

    assign  dclk = ~(clk_n & td2[TD2_CLOCKS-1]);

    always_ff @(posedge clock)
        prev_dclk <= dclk;

    assign  dclk_posedge = dclk & ~prev_dclk;
    assign  dclk_negedge = ~dclk & prev_dclk;

endmodule

`default_nettype wire
