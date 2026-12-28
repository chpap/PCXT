//
// LS155
// 74LS155-LIKE DUAL 2-TO-4 DECODER, ACTIVE-LOW OUTPUTS
//
// Both halves share the select inputs, but the C input of half 1 is active high
// and the one of half 2 active low:
//
//   g1_n   c1   y1_n                               g2_n   c2_n   y2_n
//   L      H    output number {b, a} low           L      L      output {b, a} low
//   any other   all high                           any other     all high
//
// Purely combinational, as on the real part, so the outputs can glitch while the
// inputs change. Sample them with a clock rather than using them as one.
//

module ls155 (
    input   logic           a,          // pin 13, select, least significant
    input   logic           b,          // pin 3,  select, most significant
    input   logic           g1_n,       // pin 2,  enable, half 1
    input   logic           c1,         // pin 1,  enable, half 1
    input   logic           g2_n,       // pin 14, enable, half 2
    input   logic           c2_n,       // pin 15, enable, half 2
    output  logic   [3:0]   y1_n,       // 1Y3..1Y0
    output  logic   [3:0]   y2_n        // 2Y3..2Y0
);

    assign y1_n = ~({3'd0, ~g1_n & c1}    << {b, a});
    assign y2_n = ~({3'd0, ~g2_n & ~c2_n} << {b, a});

endmodule
