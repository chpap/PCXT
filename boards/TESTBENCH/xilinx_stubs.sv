//
// Stand-ins for the Xilinx primitives in nexys_a7_top.sv, for simulation only.
//

`timescale 1ns/1ps

// Only as good as the benches need. The output frequencies follow the parameters
// that the top file sets.
module MMCME2_BASE #(
    parameter real  CLKIN1_PERIOD       = 0.0,
    parameter       DIVCLK_DIVIDE       = 1,
    parameter real  CLKFBOUT_MULT_F     = 5.0,
    parameter real  CLKOUT0_DIVIDE_F    = 1.0,
    parameter       CLKOUT1_DIVIDE      = 1,
    parameter       CLKOUT2_DIVIDE      = 1
) (
    input   CLKIN1, CLKFBIN, PWRDWN, RST,
    output  CLKFBOUT, CLKFBOUTB,
    output  CLKOUT0, CLKOUT0B, CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B,
    output  CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6,
    output  LOCKED
);
    reg     out0 = 1'b0;
    reg     out1 = 1'b0;
    reg     out2 = 1'b0;
    reg     lock = 1'b0;

    always #(CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2.0) out0 = ~out0;
    always #(CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT1_DIVIDE / CLKFBOUT_MULT_F / 2.0) out1 = ~out1;
    always #(CLKIN1_PERIOD * DIVCLK_DIVIDE * CLKOUT2_DIVIDE / CLKFBOUT_MULT_F / 2.0) out2 = ~out2;
    initial #500 lock = 1'b1;

    assign  CLKOUT0  = out0;
    assign  CLKOUT1  = out1;
    assign  CLKOUT2  = out2;
    assign  CLKFBOUT = CLKIN1;
    assign  LOCKED   = lock;
endmodule

module BUFG (input I, output O);
    assign O = I;
endmodule
