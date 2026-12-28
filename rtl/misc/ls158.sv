//
// LS158
// 74LS158-LIKE QUAD 2-TO-1 MULTIPLEXER WITH INVERTED OUTPUTS
//
//   g_n   s    y_n
//   H     X    H
//   L     L    ~a
//   L     H    ~b
//
// Purely combinational, as on the real part.
//

module ls158 (
    input   logic           g_n,        // pin 15, enable
    input   logic           s,          // pin 1,  0 = A, 1 = B
    input   logic   [3:0]   a,          // 4A..1A
    input   logic   [3:0]   b,          // 4B..1B
    output  logic   [3:0]   y_n         // 4Y..1Y
);

    assign y_n = g_n ? 4'b1111 : ~(s ? b : a);

endmodule
