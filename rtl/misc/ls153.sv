//
// LS153
// 74LS153-LIKE DUAL 4-TO-1 MULTIPLEXER
//
//   g_n   y
//   L     input number {b, a}
//   H     L
//
// Both halves share the select inputs. Bit 0 of g_n and y is half 1 and bit 1 is
// half 2.
//
// Purely combinational, as on the real part.
//

module ls153 (
    input   logic           a,          // pin 14, select, least significant
    input   logic           b,          // pin 2,  select, most significant
    input   logic   [1:0]   g_n,        // pins 15 and 1, enables
    input   logic   [3:0]   c1,         // 1C3..1C0
    input   logic   [3:0]   c2,         // 2C3..2C0
    output  logic   [1:0]   y           // 2Y, 1Y
);

    assign y[0] = ~g_n[0] & c1[{b, a}];
    assign y[1] = ~g_n[1] & c2[{b, a}];

endmodule
