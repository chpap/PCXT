//
// LS374
// 74LS374-LIKE OCTAL D FLIP-FLOP WITH 3-STATE OUTPUTS
//
//   clk       q
//   rising    d
//   else      unchanged
//
// The 3-state outputs are split into q and q_oe, since FPGAs have no internal
// 3-state buses: where the real outputs would float, q_oe is low and whatever
// merges the bus must ignore q. As on the real part, oc_n does not affect the
// flip-flops, which still load while the outputs are off.
//
// clk is a signal here, not an FPGA clock: it is sampled by clock and its rising
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock.
//
// q changes one clock after clk rises. It takes d as it was before clk rose, so
// d may change together with clk.
//
// As on the real part, q is unknown until the first clock edge.
//

module ls374 (
    input   logic           clock,
    input   logic           oc_n,       // pin 1,  output control
    input   logic           clk,        // pin 11
    input   logic   [7:0]   d,          // 8D..1D
    output  logic   [7:0]   q,          // 8Q..1Q
    output  logic           q_oe        // q is driving
);

    logic           prev_clk = 1'b1;
    logic   [7:0]   prev_d;

    always_ff @(posedge clock) begin
        prev_clk <= clk;
        prev_d   <= d;
    end

    always_ff @(posedge clock) begin
        if (clk & ~prev_clk)
            q <= prev_d;
    end

    assign q_oe = ~oc_n;

endmodule
