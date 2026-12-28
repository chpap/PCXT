//
// LS138
// 74LS138-LIKE 3-TO-8 DECODER, ACTIVE-LOW OUTPUTS
//
//   g1   g2a_n   g2b_n   y_n
//   H    L       L       output number {c, b, a} low, the rest high
//   any other            all high
//
// Purely combinational, as on the real part, so y_n can glitch while the
// inputs change. Sample it with a clock rather than using it as one. The S138
// is the same function in a faster family, so this stands in for it too.
//

module ls138 (
    input   logic           a,          // pin 1,  select, least significant
    input   logic           b,          // pin 2
    input   logic           c,          // pin 3,  select, most significant
    input   logic           g2a_n,      // pin 4,  enable
    input   logic           g2b_n,      // pin 5,  enable
    input   logic           g1,         // pin 6,  enable
    output  logic   [7:0]   y_n         // Y7..Y0
);

    wire    enable = g1 & ~g2a_n & ~g2b_n;

    assign y_n = ~({7'd0, enable} << {c, b, a});

endmodule
