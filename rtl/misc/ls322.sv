//
// LS322
// 74LS322-LIKE 8-BIT SHIFT REGISTER WITH SIGN EXTEND
//
//   clr_n g_n  s_p_n se_n ds  clk       q
//   L     X    X     X    X   X         0
//   H     H    X     X    X   X         unchanged
//   H     L    H     L    X   rising    shift right, QA stays (sign extend)
//   H     L    H     H    L   rising    shift right, QA <- d0
//   H     L    H     H    H   rising    shift right, QA <- d1
//   H     L    L     X    X   rising    parallel load
//
// Bit 7 is QA and bit 0 is QH, so shifting right moves towards bit 0.
//
// The eight pins A/QA to H/QH are inputs and 3-state outputs in one. FPGAs have
// no internal 3-state buses, so they are split into d (in), q (out) and q_oe:
// where the real outputs would float, q_oe is low and whatever merges the bus
// must ignore q. They float when oe_n is high, and also while a parallel load is
// selected. qh, the separate QH' output, always drives.
//
// clk is a signal here, not an FPGA clock: it is sampled by clock and its rising
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock.
//
// q changes one clock after clk rises or clr_n falls. It takes the other inputs
// as they were before clk rose, so they may change together with clk.
//
// As on the real part, q is unknown until the first clear or load.
//

module ls322 (
    input   logic           clock,
    input   logic           clr_n,      // pin 9,  clear
    input   logic           clk,        // pin 11
    input   logic           g_n,        // pin 1,  register enable
    input   logic           s_p_n,      // pin 2,  1 = shift, 0 = parallel load
    input   logic           se_n,       // pin 18, sign extend
    input   logic           ds,         // pin 19, selects d0 or d1
    input   logic           d0,         // pin 3
    input   logic           d1,         // pin 17
    input   logic           oe_n,       // pin 8,  output enable
    input   logic   [7:0]   d,          // A..H, parallel load
    output  logic   [7:0]   q,          // QA..QH
    output  logic           q_oe,       // q is driving the bus
    output  logic           qh          // pin 12, QH'
);

    logic           prev_clk = 1'b1;
    logic           prev_g_n;
    logic           prev_s_p_n;
    logic           prev_serial;
    logic   [7:0]   prev_d;

    always_ff @(posedge clock) begin
        prev_clk    <= clk;
        prev_g_n    <= g_n;
        prev_s_p_n  <= s_p_n;
        prev_serial <= ~se_n ? q[7] : ds ? d1 : d0;
        prev_d      <= d;
    end

    always_ff @(posedge clock) begin
        if (~clr_n)
            q <= 8'h00;
        else if (clk & ~prev_clk & ~prev_g_n)
            q <= prev_s_p_n ? {prev_serial, q[7:1]} : prev_d;
    end

    assign qh   = q[0];
    assign q_oe = ~oe_n & (g_n | s_p_n);

endmodule
