//
// nexys_a7_top
// TOP LEVEL FOR THE DIGILENT NEXYS A7 (ARTIX-7, FORMERLY NEXYS 4 DDR)
//
// This file holds what the FPGA board has to provide in place of the PC's
// power supply. The system board sheets (boards/sb*.sv) are instantiated
// here. The 14.31818 MHz crystal is part of sheet 3, so it is not made here.
//
//   clock      50 MHz, for all the board logic
//   core_clock 100 MHz, edge-aligned with clock, for the 8088 core
//   reset      active high, FPGA housekeeping: high until the MMCM locks. The
//              PC's own RESET comes from the 8284A, not from this
//   pwr_good   POWER GOOD from the power supply; pressing CPU RESET drops it,
//              like switching the PC off and on again
//
// Pins are in nexys_a7.xdc. Bench: boards/TESTBENCH/nexys_a7_top_tb.sv
//

module nexys_a7_top #(
    // POWER GOOD delay is 2^PWR_GOOD_BITS clocks: 168 ms, which also debounces
    // the button. The bench shortens it.
    parameter   PWR_GOOD_BITS   = 23
) (
    input   logic           CLK100MHZ,
    input   logic           CPU_RESETN,     // red button, low when pressed
    output  logic   [3:0]   LED
);

    //
    // 100 MHz -> 50 MHz and 100 MHz, from one MMCM so that their edges line up
    //
    wire    clkfb_out;
    wire    clkfb;
    wire    clock_mmcm;
    wire    core_clock_mmcm;
    wire    clock;
    wire    core_clock;
    wire    locked;

    MMCME2_BASE #(
        .CLKIN1_PERIOD      (10.0),
        .DIVCLK_DIVIDE      (1),
        .CLKFBOUT_MULT_F    (10.0),         // VCO at 1000 MHz
        .CLKOUT0_DIVIDE_F   (20.0),
        .CLKOUT1_DIVIDE     (10)
    ) u_mmcm (
        .CLKIN1     (CLK100MHZ),
        .CLKFBIN    (clkfb),
        .CLKFBOUT   (clkfb_out),
        .CLKFBOUTB  (),
        .CLKOUT0    (clock_mmcm),
        .CLKOUT0B   (),
        .CLKOUT1    (core_clock_mmcm),
        .CLKOUT1B   (),
        .CLKOUT2    (),
        .CLKOUT2B   (),
        .CLKOUT3    (),
        .CLKOUT3B   (),
        .CLKOUT4    (),
        .CLKOUT5    (),
        .CLKOUT6    (),
        .LOCKED     (locked),
        .PWRDWN     (1'b0),
        .RST        (1'b0)
    );

    BUFG u_bufg_fb          (.I(clkfb_out),       .O(clkfb));
    BUFG u_bufg_clock       (.I(clock_mmcm),      .O(clock));
    BUFG u_bufg_core_clock  (.I(core_clock_mmcm), .O(core_clock));


    //
    // Reset: asserted at once when lock is lost, released on clock
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]   reset_sync = 2'b11;

    always_ff @(posedge clock or negedge locked) begin
        if (~locked)
            reset_sync <= 2'b11;
        else
            reset_sync <= {reset_sync[0], 1'b0};
    end

    wire    reset = reset_sync[1];


    //
    // POWER GOOD: goes high once the button has been up for the whole delay
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]                   button_n_sync = 2'b00;
    logic   [PWR_GOOD_BITS-1:0]     pwr_good_count = '0;
    logic                           pwr_good = 1'b0;

    always_ff @(posedge clock)
        button_n_sync <= {button_n_sync[0], CPU_RESETN};

    always_ff @(posedge clock) begin
        if (reset | ~button_n_sync[1]) begin
            pwr_good_count <= '0;
            pwr_good       <= 1'b0;
        end
        else if (&pwr_good_count)
            pwr_good       <= 1'b1;
        else
            pwr_good_count <= pwr_good_count + 1'b1;
    end


    //
    // System board
    //
    // Signals from sheets that do not exist yet are tied to inactive levels, and
    // with no memory every read returns FF.
    //
    // Clocks, reset and CPU
    wire            clk88;
    wire            dclk_posedge;
    wire            dclk_negedge;
    wire            pc_reset;
    wire            reset_drv_n;
    wire    [2:0]   s_n;
    wire            lock_n;
    wire            np_npi;
    wire            nmi;
    wire            ale;

    // Wait states and DMA arbitration
    wire            rdy_n_wait;
    wire            rdy_to_dma;
    wire            hrq_dma_n;
    wire            holda;
    wire            dma_wait_n;
    wire            aen_brd;
    wire            aen_n;
    wire            dma_aen_n;
    wire            dack0;
    wire            dack0_brd_n;

    // Decodes
    wire            intr_cs_n;
    wire            dma_cs_n;
    wire            wrt_nmi_reg_n;
    wire            wrt_dma_pg_reg_n;

    // What each sheet drives onto the shared buses
    wire    [19:0]  sb3_a;
    wire            sb3_a_oe;
    wire    [7:0]   sb3_d;
    wire            sb3_d_oe;
    wire            sb3_iow_n;
    wire            sb3_memw_n;
    wire            sb3_ior_n;
    wire            sb3_memr_n;
    wire    [19:0]  sb6_a;
    wire            sb6_a_oe;
    wire    [7:0]   sb6_xa;
    wire            sb6_xa_oe;
    wire    [7:0]   sb6_xd;
    wire            sb6_xd_oe;
    wire            sb6_xior_n;
    wire            sb6_xiow_n;
    wire            sb6_xmemr_n;
    wire            sb6_xmemw_n;

    // Address bus. It reads all ones when nothing drives it.
    wire    [19:0]  a = sb6_a_oe ? sb6_a :
                        sb3_a_oe ? sb3_a : 20'hFFFFF;

    // Stand-in for sheet 7: the X buses follow the CPU, or the 8237A during DMA.
    // sb3 releases its command lines (they read 1) while DMA owns the bus.
    wire            xiow_n  = sb3_iow_n  & sb6_xiow_n;
    wire            xior_n  = sb3_ior_n  & sb6_xior_n;
    wire            xmemw_n = sb3_memw_n & sb6_xmemw_n;
    wire            xmemr_n = sb3_memr_n & sb6_xmemr_n;
    wire    [9:0]   xa      = ~aen_brd  ? a[9:0] :
                              sb6_xa_oe ? {2'b11, sb6_xa} : 10'h3FF;
    wire    [7:0]   xd      = sb6_xd_oe             ? sb6_xd :
                              (~aen_brd & sb3_d_oe) ? sb3_d  : 8'hFF;

    // Sheet 3: 8088, 8284A, 8288, 8259A and the bus latches
    sb3 u_sb3 (
        .clock          (clock),
        .core_clock     (core_clock),

        .pwr_good       (pwr_good),
        .osc            (),
        .pclk           (),
        .clk88          (clk88),
        .clk88_posedge  (),
        .clk88_negedge  (),
        .reset          (pc_reset),

        // Sheet 4: wait states, DMA arbitration, NMI
        .dma_wait_n     (dma_wait_n),
        .rdy_n_wait     (rdy_n_wait),
        .aen_brd        (aen_brd),
        .aen_n          (aen_n),
        .s_n            (s_n),
        .lock_n         (lock_n),
        .nmi            (nmi),
        .np_npi         (np_npi),

        // Sheets 10, 11 and 12: interrupt requests
        .irq            (8'h00),

        // 8259A register access
        .intr_cs_n      (intr_cs_n),
        .xior_n         (xior_n),
        .xiow_n         (xiow_n),
        .xa0            (xa[0]),

        // Address, data and command buses
        .a              (sb3_a),
        .a_oe           (sb3_a_oe),
        .ale            (ale),
        .d_in           (sb6_xd_oe ? sb6_xd : 8'hFF),
        .d_out          (sb3_d),
        .d_oe           (sb3_d_oe),
        .iow_n          (sb3_iow_n),
        .memw_n         (sb3_memw_n),
        .ior_n          (sb3_ior_n),
        .memr_n         (sb3_memr_n)
    );

    // Sheet 4: wait states, DMA arbitration, NMI
    sb4 u_sb4 (
        .clock          (clock),

        .clk88          (clk88),
        .clk            (clk88),
        .dclk           (),
        .dclk_posedge   (dclk_posedge),
        .dclk_negedge   (dclk_negedge),

        .reset          (pc_reset),
        .reset_drv      (),
        .reset_drv_n    (reset_drv_n),
        .run            (),

        // Wait states. Sheet 12: I/O CH RDY
        .io_ch_rdy      (1'b1),
        .xior_n         (xior_n),
        .xiow_n         (xiow_n),
        .xmemr_n        (xmemr_n),
        .dack0_brd_n    (dack0_brd_n),
        .rdy_n_wait     (rdy_n_wait),
        .rdy_to_dma     (rdy_to_dma),

        // DMA arbitration. Sheet 12: hold request from the I/O channel
        .s_n            (s_n),
        .lock_n         (lock_n),
        .hrq_dma_n      (hrq_dma_n),
        .hrq_io_ch_n    (1'b1),
        .holda          (holda),
        .aen_brd        (aen_brd),
        .aen_n          (aen_n),
        .dma_wait_n     (dma_wait_n),
        .dma_aen_n      (dma_aen_n),

        // NMI. Sheets 8, 11 and 12
        .np_npi         (np_npi),
        .np_instl_sw    (1'b0),
        .pck_n          (1'b1),
        .io_ch_ck_n     (1'b1),
        .enable_io_ck_n (1'b1),
        .xd7            (xd[7]),
        .wrt_nmi_reg_n  (wrt_nmi_reg_n),
        .io_ch_ck       (),
        .nmi            (nmi)
    );

    // Sheet 5: I/O, ROM and RAM decodes, RAM timing
    sb5 u_sb5 (
        .clock          (clock),

        // I/O. Sheets 10 and 11: timer and PPI selects
        .xa             (xa[9:5]),
        .aen_n          (aen_n),
        .xiow_n         (xiow_n),
        .dma_cs_n       (dma_cs_n),
        .intr_cs_n      (intr_cs_n),
        .tc_cs_n        (),
        .ppi_cs_n       (),
        .wrt_nmi_reg_n  (wrt_nmi_reg_n),
        .wrt_dma_pg_reg_n   (wrt_dma_pg_reg_n),

        // Memory. Sheets 6 and 7: RAM and ROM selects
        .a              (a[19:13]),
        .xmemr_n        (xmemr_n),
        .xmemw_n        (xmemw_n),
        .reset_drv_n    (reset_drv_n),
        .rom_addr_sel_n (),
        .ram_addr_sel_n (),
        .cs_n           (),

        // RAM timing. Sheets 8 and 9: the RAM
        .dack0          (dack0),
        .dack0_brd_n    (dack0_brd_n),
        .ras_n          (),
        .cas_n          (),
        .addr_sel       ()
    );

    // Sheet 6: DMA controller
    sb6 u_sb6 (
        .clock          (clock),

        .dclk_posedge   (dclk_posedge),
        .dclk_negedge   (dclk_negedge),
        .reset          (pc_reset),

        .rdy_to_dma     (rdy_to_dma),
        .holda          (holda),
        .dma_aen_n      (dma_aen_n),
        .hrq_dma_n      (hrq_dma_n),

        // Channels. Sheet 10: refresh request. Sheet 12: the I/O channel
        .drq            (4'b0000),
        .dack0          (dack0),
        .dack0_brd_n    (dack0_brd_n),
        .dack_n         (),
        .t_c            (),

        .dma_cs_n       (dma_cs_n),
        .wrt_dma_pg_reg_n   (wrt_dma_pg_reg_n),

        .xa_in          (xa[3:0]),
        .xa_out         (sb6_xa),
        .xa_oe          (sb6_xa_oe),
        .xd_in          (xd),
        .xd_out         (sb6_xd),
        .xd_oe          (sb6_xd_oe),
        .xior_n_in      (xior_n),
        .xiow_n_in      (xiow_n),
        .xior_n_out     (sb6_xior_n),
        .xiow_n_out     (sb6_xiow_n),
        .xmemr_n        (sb6_xmemr_n),
        .xmemw_n        (sb6_xmemw_n),
        .a              (sb6_a),
        .a_oe           (sb6_a_oe)
    );


    //
    // LEDs
    //
    //   0   clock is running and out of reset
    //   1   POWER GOOD
    //   2   blinks at about 0.75 Hz, counted from clock
    //   3   blinks while the 8088 runs bus cycles, counted from ALE
    //
    logic   [25:0]  blink_count = 26'd0;

    always_ff @(posedge clock)
        blink_count <= blink_count + 1'b1;

    logic   [20:0]  ale_count = 21'd0;
    logic           prev_ale = 1'b0;

    always_ff @(posedge clock) begin
        prev_ale <= ale;
        if (ale & ~prev_ale)
            ale_count <= ale_count + 1'b1;
    end

    assign  LED = {ale_count[20], blink_count[25], pwr_good, ~reset};

endmodule
