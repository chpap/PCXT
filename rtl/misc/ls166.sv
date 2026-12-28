//
// LS166
// 74LS166-LIKE 8-BIT SHIFT REGISTER, PARALLEL OR SERIAL IN, SERIAL OUT
//
//   clr_n   clk_inh   clk      sh_ld_n   register
//   L       X         X        X         0
//   H       L         rising   L         loads d
//   H       L         rising   H         shifts one place from A towards H, and
//                                        ser enters at A
//   H       H         X        X         unchanged
//
// d[0] is input A and d[7] is input H. Only the H stage has a pin, so d[7] comes
// out first.
//
// clk is a signal here, not an FPGA clock: it is sampled by clock and its rising
// edges are detected, so each of its levels must last at least one period of
// clock, and all inputs must be synchronous to clock. On the real part clk and
// clk_inh are the two inputs of an OR gate, so clk_inh may only change while clk
// is high, and here too.
//
// qh changes one clock after clk rises or clr_n falls. It takes the other inputs
// as they were before clk rose, so they may change together with clk.
//

module ls166 (
    input   logic           clock,
    input   logic           clr_n,      // pin 9,  clear
    input   logic           clk,        // pin 7
    input   logic           clk_inh,    // pin 6
    input   logic           sh_ld_n,    // pin 15, high = shift, low = load
    input   logic           ser,        // pin 1
    input   logic   [7:0]   d,          // H..A
    output  logic           qh          // pin 13
);

    wire            gated_clk = clk | clk_inh;
    logic           prev_clk = 1'b1;
    logic           prev_sh_ld_n;
    logic           prev_ser;
    logic   [7:0]   prev_d;
    logic   [7:0]   stages;

    always_ff @(posedge clock) begin
        prev_clk     <= gated_clk;
        prev_sh_ld_n <= sh_ld_n;
        prev_ser     <= ser;
        prev_d       <= d;
    end

    always_ff @(posedge clock) begin
        if (~clr_n)
            stages <= 8'h00;
        else if (gated_clk & ~prev_clk)
            stages <= prev_sh_ld_n ? {stages[6:0], prev_ser} : prev_d;
    end

    assign qh = stages[7];

endmodule
