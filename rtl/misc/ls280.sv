//
// LS280
// 74LS280-LIKE 9-BIT PARITY GENERATOR AND CHECKER
//
// even is 1 when an even number of the nine inputs are 1 (none counts as even),
// and odd is always its opposite.
//
// Purely combinational, as on the real part.
//

module ls280 (
    input   logic   [8:0]   d,          // I..A
    output  logic           even,       // pin 5
    output  logic           odd         // pin 6
);

    assign odd  = ^d;
    assign even = ~odd;

endmodule
