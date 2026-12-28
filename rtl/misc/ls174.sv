//
// LS174
// 74LS174-LIKE HEX D FLIP-FLOP WITH CLEAR
//
//   clr_n   clk       q
//   L       X         0
//   H       rising    d
//   H       else      unchanged
//
// clk is a signal here, not an FPGA clock: it is sampled by clock and its rising
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock.
//
// q changes one clock after clk rises or clr_n falls. It takes d as it was
// before clk rose, so d may change together with clk, and flip-flops chained on
// the same clk shift by one stage per edge as they do on the board.
//
// As on the real part, q is unknown until the first clear or clock edge.
//

module ls174 (
    input   logic           clock,
    input   logic           clr_n,      // pin 1,  clear
    input   logic           clk,        // pin 9
    input   logic   [5:0]   d,          // 6D..1D
    output  logic   [5:0]   q           // 6Q..1Q
);

    logic           prev_clk = 1'b1;
    logic   [5:0]   prev_d;

    always_ff @(posedge clock) begin
        prev_clk <= clk;
        prev_d   <= d;
    end

    always_ff @(posedge clock) begin
        if (~clr_n)
            q <= 6'b000000;
        else if (clk & ~prev_clk)
            q <= prev_d;
    end

endmodule
