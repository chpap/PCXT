//
// LS244
// 74LS244-LIKE OCTAL BUFFER, TWO GROUPS OF FOUR WITH 3-STATE OUTPUTS
//
// Bits 3:0 are group 1, enabled by g1_n. Bits 7:4 are group 2, enabled by g2_n.
//
// The 3-state outputs are split into y and y_oe, one enable per group, since
// FPGAs have no internal 3-state buses: where the real outputs would float,
// y_oe is low and whatever merges the bus must ignore y.
//
// Purely combinational, as on the real part.
//

module ls244 (
    input   logic           g1_n,       // pin 1,  enables group 1
    input   logic           g2_n,       // pin 19, enables group 2
    input   logic   [7:0]   a,          // 2A4..2A1, 1A4..1A1
    output  logic   [7:0]   y,          // 2Y4..2Y1, 1Y4..1Y1
    output  logic   [1:0]   y_oe        // [1] y[7:4] is driving, [0] y[3:0] is
);

    assign y    = a;
    assign y_oe = {~g2_n, ~g1_n};

endmodule
