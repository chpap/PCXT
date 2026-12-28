//
// The Xilinx parts of nexys_a7_top.sv, for the Yosys build only. Vivado has its own.
//
// Yosys cannot pass real numbers to a primitive, so MMCME2_BASE turns them into the text
// that nextpnr expects ("35.250"). MMCME2_ADV and BUFG are empty: nextpnr knows them.
//

module MMCME2_BASE #(
    parameter real      CLKIN1_PERIOD       = 0.0,
    parameter integer   DIVCLK_DIVIDE       = 1,
    parameter real      CLKFBOUT_MULT_F     = 5.0,
    parameter real      CLKOUT0_DIVIDE_F    = 1.0,
    parameter integer   CLKOUT1_DIVIDE      = 1,
    parameter integer   CLKOUT2_DIVIDE      = 1
) (
    input   wire    CLKIN1, CLKFBIN, PWRDWN, RST,
    output  wire    CLKFBOUT, CLKFBOUTB,
    output  wire    CLKOUT0, CLKOUT0B, CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B,
    output  wire    CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6,
    output  wire    LOCKED
);

    MMCME2_ADV #(
        .CLKIN1_PERIOD      ($sformatf("%.3f", CLKIN1_PERIOD)),
        .DIVCLK_DIVIDE      (DIVCLK_DIVIDE),
        .CLKFBOUT_MULT_F    ($sformatf("%.3f", CLKFBOUT_MULT_F)),
        .CLKOUT0_DIVIDE_F   ($sformatf("%.3f", CLKOUT0_DIVIDE_F)),
        .CLKOUT1_DIVIDE     (CLKOUT1_DIVIDE),
        .CLKOUT2_DIVIDE     (CLKOUT2_DIVIDE)
    ) mmcm (
        .CLKIN1             (CLKIN1),
        .CLKINSEL           (1'b1),         // use CLKIN1
        .CLKFBIN            (CLKFBIN),
        .CLKFBOUT           (CLKFBOUT),
        .CLKOUT0            (CLKOUT0),
        .CLKOUT1            (CLKOUT1),
        .CLKOUT2            (CLKOUT2),
        .LOCKED             (LOCKED),
        .PWRDWN             (PWRDWN),
        .RST                (RST)
    );

    // The top file does not use these
    assign  {CLKFBOUTB, CLKOUT0B, CLKOUT1B, CLKOUT2B} = 4'b0000;
    assign  {CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6} = 5'b00000;

endmodule


(* blackbox *)
module MMCME2_ADV #(
    parameter           CLKIN1_PERIOD       = "0.000",
    parameter integer   DIVCLK_DIVIDE       = 1,
    parameter           CLKFBOUT_MULT_F     = "5.000",
    parameter           CLKOUT0_DIVIDE_F    = "1.000",
    parameter integer   CLKOUT1_DIVIDE      = 1,
    parameter integer   CLKOUT2_DIVIDE      = 1
) (
    input   wire    CLKIN1, CLKINSEL, CLKFBIN, PWRDWN, RST,
    output  wire    CLKFBOUT, CLKOUT0, CLKOUT1, CLKOUT2, LOCKED
);
endmodule


(* blackbox *)
module BUFG (input wire I, output wire O);
endmodule
