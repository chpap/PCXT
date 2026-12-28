//
// LS112
// 74LS112-LIKE JK FLIP-FLOP WITH PRESET AND CLEAR, NEGATIVE EDGE
//
// This is one of the two independent flip-flops in the package, since the
// schematics draw and place each half on its own. Use two for a whole part. The
// S112 is the same function in a faster family, so this stands in for it too.
//
//   pr_n   clr_n   clk       j   k   q
//   L      H       X         X   X   H
//   H      L       X         X   X   L
//   L      L       X         X   X   q and q_n both H
//   H      H       falling   L   L   unchanged
//   H      H       falling   H   L   H
//   H      H       falling   L   H   L
//   H      H       falling   H   H   toggles
//   H      H       else      X   X   unchanged
//
// clk is a signal here, not an FPGA clock: it is sampled by clock and its falling
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock.
//
// The outputs change one clock after clk falls or pr_n or clr_n falls. They take
// j and k as they were before clk fell, so those may change together with clk.
//
// If pr_n and clr_n are released on the same clock the real part settles either
// way. Here it settles set. As on the real part, q is unknown until the first
// preset, clear or clock edge that loads it.
//

module ls112 (
    input   logic           clock,
    input   logic           pr_n,       // pin 4 or 10, preset
    input   logic           clr_n,      // pin 15 or 14, clear
    input   logic           clk,        // pin 1 or 13
    input   logic           j,          // pin 3 or 11
    input   logic           k,          // pin 2 or 12
    output  logic           q,          // pin 5 or 9
    output  logic           q_n         // pin 6 or 7
);

    logic   prev_clk = 1'b0;
    logic   prev_j;
    logic   prev_k;

    always_ff @(posedge clock) begin
        prev_clk <= clk;
        prev_j   <= j;
        prev_k   <= k;
    end

    always_ff @(posedge clock) begin
        if (~pr_n | ~clr_n) begin
            q   <= ~pr_n;
            q_n <= ~clr_n;
        end
        else if (~clk & prev_clk) begin
            case ({prev_j, prev_k})
                2'b10:   {q, q_n} <= 2'b10;
                2'b01:   {q, q_n} <= 2'b01;
                2'b11:   {q, q_n} <= {~q, q};
                default: {q, q_n} <= {q, ~q};
            endcase
        end
        else if (q & q_n)
            q_n <= 1'b0;
    end

endmodule
