//
// LS157
// 74LS157-LIKE QUAD 2-TO-1 MULTIPLEXER
//
//   g_n   sel   y
//   L     L     a
//   L     H     b
//   H     X     0
//
// Purely combinational, as on the real part.
//

module ls157 (
    input   logic           sel,        // pin 1
    input   logic           g_n,        // pin 15, enable
    input   logic   [3:0]   a,          // 4A..1A
    input   logic   [3:0]   b,          // 4B..1B
    output  logic   [3:0]   y           // 4Y..1Y
);

    assign y = g_n ? 4'b0000 : sel ? b : a;

endmodule
