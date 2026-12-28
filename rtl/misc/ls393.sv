//
// LS393
// 74LS393-LIKE 4-BIT BINARY COUNTER WITH CLEAR
//
// This is one of the two independent counters in the package, since the
// schematics draw and place each half on its own. Use two for a whole part.
//
//   clr   a         q
//   H     X         0
//   L     falling   counts up, from 15 back to 0
//   L     else      unchanged
//
// clr is active high, unlike on most parts of the family.
//
// a is a signal here, not an FPGA clock: it is sampled by clock and its falling
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock. q changes one clock after a
// falls or clr rises, all bits together.
//
// As on the real part, q is unknown until the first clear.
//

module ls393 (
    input   logic           clock,
    input   logic           clr,        // pin 2 or 12, clear
    input   logic           a,          // pin 1 or 13, clock
    output  logic   [3:0]   q           // QD..QA
);

    logic   prev_a = 1'b0;

    always_ff @(posedge clock)
        prev_a <= a;

    always_ff @(posedge clock) begin
        if (clr)
            q <= 4'd0;
        else if (~a & prev_a)
            q <= q + 4'd1;
    end

endmodule
