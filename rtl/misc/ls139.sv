//
// LS139
// 74LS139-LIKE 2-TO-4 DECODER, ACTIVE-LOW OUTPUTS
//
// This is one of the two independent decoders in the package, since the
// schematics draw and place each half on its own. Use two for a whole part.
//
//   g_n   y_n
//   L     output number {b, a} low, the rest high
//   H     all high
//
// Purely combinational, as on the real part, so y_n can glitch while the
// inputs change. Sample it with a clock rather than using it as one.
//

module ls139 (
    input   logic           g_n,        // pin 1 or 15, enable
    input   logic           a,          // pin 2 or 14, select, least significant
    input   logic           b,          // pin 3 or 13, select, most significant
    output  logic   [3:0]   y_n         // Y3..Y0
);

    assign y_n = ~({3'd0, ~g_n} << {b, a});

endmodule
