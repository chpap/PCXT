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
//   vga_clock  28.369 MHz, for the VGA picture. Not related to clock
//   reset      active high, FPGA housekeeping: high until the MMCM locks. The
//              PC's own RESET comes from the 8284A, not from this
//   pwr_good   POWER GOOD from the power supply; pressing CPU RESET drops it,
//              like switching the PC off and on again
//
// The ROMs are files made by scripts/download_roms.sh and scripts/rom_to_mem.sh.
//
// The 16 slide switches are the PC's two DIP switch blocks; up is ON:
//
//   SW[0] to SW[7]     block 1, switches 1 to 8
//   SW[8] to SW[15]    block 2, switches 1 to 8
//
// For 64 KB of RAM, a monochrome display and one diskette drive, put up SW[1] and SW[6] to
// SW[11], and leave the others down. For two drives, put SW[6] down too. For none, put
// SW[0] and SW[6] up: the PC then goes straight to BASIC. The BIOS reads the switches after
// a reset.
//
// The diskettes are images on an SD card, which scripts/make_sd_image.sh makes. The PC
// boots from drive A. The diskette drive adapter is in slot J3.
//
// The monitor goes on the VGA connector, and shows the monochrome display adapter in
// slot J1.
//
// The 7-segment display shows the last two POST codes that the PC wrote to port 80h, the
// newer one on the right. It belongs to the POST card in slot J2 (post_card.sv). IBM's
// 5150 BIOS writes none, so the display then stays at "-- --". GLaBIOS writes some: see
// scripts/build_glabios.sh. Defining GLABIOS puts it in the BIOS socket.
//
// The speaker is on the audio jack.
//
// The keyboard goes in the USB HOST connector. The board turns it into PS/2 signals, and
// ps2_xt_keyboard turns those into what the PC's own keyboard sends.
//
// Pins are in nexys_a7.xdc. Bench: boards/TESTBENCH/nexys_a7_top_tb.sv
//

module nexys_a7_top #(
    // POWER GOOD delay is 2^PWR_GOOD_BITS clocks: 168 ms, which also debounces
    // the button. The bench shortens it.
    parameter   PWR_GOOD_BITS   = 23,

    // The file in each ROM socket, empty for an empty socket.
    // BIOS: 5700051 (04/24/81), 5700671 (10/19/81) or 1501476 (10/27/82). The
    // first is the one listed in Appendix A of the Technical Reference.
    // BASIC: C1.00. For C1.10, which needs the 10/27/82 BIOS, use 5000019,
    // 5000021, 5000022 and 5000023.
    parameter   XU28_FILE       = "",
    parameter   XU29_FILE       = "5700019.u29.mem",
    parameter   XU30_FILE       = "5700027.u30.mem",
    parameter   XU31_FILE       = "5700035.u31.mem",
    parameter   XU32_FILE       = "5700043.u32.mem",
`ifdef GLABIOS
    parameter   XU33_FILE       = "glabios.u33.mem",
`else
    parameter   XU33_FILE       = "5700051.u33.mem",
`endif

    // The character generator on the monochrome display adapter
    parameter   MDA_U33_FILE    = "5788005.mda.u33.mem"
) (
    input   logic           CLK100MHZ,
    input   logic           CPU_RESETN,     // red button, low when pressed
    input   logic   [15:0]  SW,
    output  logic   [6:0]   LED,
    output  wire            CA,             // 7-segment display, all active low
    output  wire            CB,
    output  wire            CC,
    output  wire            CD,
    output  wire            CE,
    output  wire            CF,
    output  wire            CG,
    output  wire            DP,
    output  wire    [7:0]   AN,             // AN[0] is the rightmost digit
    input   wire            PS2_CLK,
    input   wire            PS2_DATA,
    output  wire    [3:0]   VGA_R,
    output  wire    [3:0]   VGA_G,
    output  wire    [3:0]   VGA_B,
    output  wire            VGA_HS,
    output  wire            VGA_VS,
    output  wire            AUD_PWM,        // open drain
    output  wire            AUD_SD,         // 1 = amplifier on
    output  wire            SD_RESET,       // 1 = the card has no power
    output  wire            SD_SCK,
    output  wire            SD_CMD,         // to the card
    inout   wire    [3:0]   SD_DAT          // [0] from the card, [3] card select
);

    //
    // 100 MHz -> 50 MHz and 100 MHz, from one MMCM so that their edges line up, and
    // the VGA clock. Only CLKOUT0 can divide by a fraction.
    //
    wire    clkfb_out;
    wire    clkfb;
    wire    clock_mmcm;
    wire    core_clock_mmcm;
    wire    vga_clock_mmcm;
    wire    clock;
    wire    core_clock;
    wire    vga_clock;
    wire    locked;

    MMCME2_BASE #(
        .CLKIN1_PERIOD      (10.0),
        .DIVCLK_DIVIDE      (1),
        .CLKFBOUT_MULT_F    (10.0),         // VCO at 1000 MHz
        .CLKOUT0_DIVIDE_F   (35.25),        // 28.369 MHz
        .CLKOUT1_DIVIDE     (10),
        .CLKOUT2_DIVIDE     (20)
    ) u_mmcm (
        .CLKIN1     (CLK100MHZ),
        .CLKFBIN    (clkfb),
        .CLKFBOUT   (clkfb_out),
        .CLKFBOUTB  (),
        .CLKOUT0    (vga_clock_mmcm),
        .CLKOUT0B   (),
        .CLKOUT1    (core_clock_mmcm),
        .CLKOUT1B   (),
        .CLKOUT2    (clock_mmcm),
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
    BUFG u_bufg_vga_clock   (.I(vga_clock_mmcm),  .O(vga_clock));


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
    // DIP switches
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [15:0]  sw_meta = '0;
    (* ASYNC_REG = "TRUE" *)
    logic   [15:0]  sw_sync = '0;

    always_ff @(posedge clock) begin
        sw_meta <= SW;
        sw_sync <= sw_meta;
    end


    //
    // System board
    //
    // Reads of missing devices return FF. All four RAM banks are installed (64 KB).
    //
    // Clocks, reset and CPU
    wire            sys_pwr_good;
    wire            osc;
    wire            pclk;
    wire            clk88;
    wire            clk;
    wire            dclk_posedge;
    wire            dclk_negedge;
    wire            pc_reset;
    wire            reset_drv;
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

    // I/O channel
    wire            aen;
    wire            dack0_n;
    wire    [3:1]   dack_n;
    wire            t_c;
    wire            io_ch_rdy;
    wire            io_ch_ck_n;
    wire            hrq_io_ch_n;
    wire    [7:2]   irq_io_ch;
    wire    [3:1]   drq_io_ch;

    // Timer
    wire            irq0;
    wire            drq0;
    wire            t_c_2_out;

    // Keyboard, sense and control
    wire            irq1;
    wire            np_instl_sw;
    wire            io_ch_ck;
    wire            pck;
    wire            tim_2_gate_spk;
    wire            spkr_data;
    wire            motor_off;
    wire            cass_data_in;
    wire            enb_ram_pck_n;
    wire            enable_io_ck_n;
    wire            speaker;
    wire            kbd_clk_in;
    wire            kbd_clk_low;
    wire            kbd_data_in;
    wire            kbd_data_low;

    // Decodes
    wire            intr_cs_n;
    wire            tc_cs_n;
    wire            ppi_cs_n;
    wire            dma_cs_n;
    wire            wrt_nmi_reg_n;
    wire            wrt_dma_pg_reg_n;
    wire            rom_addr_sel_n;
    wire            ram_addr_sel_n;
    wire    [7:0]   cs_n;

    // RAM timing and the RAM's own buses
    wire    [3:0]   ras_n;
    wire    [3:0]   cas_n;
    wire            addr_sel;
    wire            ram_we_n;
    wire    [6:0]   ma;
    wire            pck_n;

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
    wire    [12:0]  sb7_xa;
    wire            sb7_xa_oe;
    wire    [7:0]   sb7_d;
    wire            sb7_d_oe;
    wire            sb7_ior_n;
    wire            sb7_iow_n;
    wire            sb7_memr_n;
    wire            sb7_memw_n;
    wire    [7:0]   sb7_xd;
    wire            sb7_xd_oe;
    wire            sb7_xior_n;
    wire            sb7_xiow_n;
    wire            sb7_xmemr_n;
    wire            sb7_xmemw_n;
    wire    [7:0]   sb8_d;
    wire            sb8_d_oe;
    wire    [7:0]   sb8_md;
    wire            sb8_md_oe;
    wire            sb8_mdp;
    wire            sb8_mdp_oe;
    wire    [7:0]   sb9_md;
    wire            sb9_md_oe;
    wire            sb9_mdp;
    wire    [7:0]   sb10_xd;
    wire            sb10_xd_oe;
    wire    [7:0]   sb11_xd;
    wire            sb11_xd_oe;
    wire    [7:0]   sb12_d;
    wire            sb12_d_oe;

    // Address bus. It reads all ones when nothing drives it.
    wire    [19:0]  a = sb6_a_oe ? sb6_a :
                        sb3_a_oe ? sb3_a : 20'hFFFFF;

    // System commands. Released command lines read 1, so the drivers can be ANDed.
    // During DMA, sheet 7 repeats the 8237A's commands from the X side.
    wire            ior_n   = sb3_ior_n  & sb7_ior_n;
    wire            iow_n   = sb3_iow_n  & sb7_iow_n;
    wire            memr_n  = sb3_memr_n & sb7_memr_n;
    wire            memw_n  = sb3_memw_n & sb7_memw_n;

    // Peripheral (X) buses
    wire            xior_n  = sb7_xior_n  & sb6_xior_n;
    wire            xiow_n  = sb7_xiow_n  & sb6_xiow_n;
    wire            xmemr_n = sb7_xmemr_n & sb6_xmemr_n;
    wire            xmemw_n = sb7_xmemw_n & sb6_xmemw_n;
    wire    [9:0]   xa      = {sb7_xa[9:8], sb7_xa_oe ? sb7_xa[7:0] :
                                            sb6_xa_oe ? sb6_xa : 8'hFF};
    wire    [7:0]   xd      = sb7_xd_oe  ? sb7_xd :
                              sb6_xd_oe  ? sb6_xd :
                              sb10_xd_oe ? sb10_xd :
                              sb11_xd_oe ? sb11_xd : 8'hFF;

    // Sheet 3: 8088, 8284A, 8288, 8259A and the bus latches
    sb3 u_sb3 (
        .clock          (clock),
        .core_clock     (core_clock),

        .pwr_good       (sys_pwr_good),
        .osc            (osc),
        .pclk           (pclk),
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
        .irq            ({irq_io_ch, irq1, irq0}),

        // 8259A register access
        .intr_cs_n      (intr_cs_n),
        .xior_n         (xior_n),
        .xiow_n         (xiow_n),
        .xa0            (xa[0]),

        // Address, data and command buses
        .a              (sb3_a),
        .a_oe           (sb3_a_oe),
        .ale            (ale),
        .d_in           (sb7_d_oe ? sb7_d :
                         sb8_d_oe ? sb8_d :
                         sb12_d_oe ? sb12_d : 8'hFF),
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
        .clk            (clk),
        .dclk           (),
        .dclk_posedge   (dclk_posedge),
        .dclk_negedge   (dclk_negedge),

        .reset          (pc_reset),
        .reset_drv      (reset_drv),
        .reset_drv_n    (reset_drv_n),
        .run            (),

        // Wait states. Sheet 12: I/O CH RDY
        .io_ch_rdy      (io_ch_rdy),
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
        .hrq_io_ch_n    (hrq_io_ch_n),
        .holda          (holda),
        .aen_brd        (aen_brd),
        .aen_n          (aen_n),
        .dma_wait_n     (dma_wait_n),
        .dma_aen_n      (dma_aen_n),

        // NMI. Sheets 11 and 12
        .np_npi         (np_npi),
        .np_instl_sw    (np_instl_sw),
        .pck_n          (pck_n),
        .io_ch_ck_n     (io_ch_ck_n),
        .enable_io_ck_n (enable_io_ck_n),
        .xd7            (xd[7]),
        .wrt_nmi_reg_n  (wrt_nmi_reg_n),
        .io_ch_ck       (io_ch_ck),
        .nmi            (nmi)
    );

    // Sheet 5: I/O, ROM and RAM decodes, RAM timing
    sb5 u_sb5 (
        .clock          (clock),

        // I/O. Sheet 11: PPI select
        .xa             (xa[9:5]),
        .aen_n          (aen_n),
        .xiow_n         (xiow_n),
        .dma_cs_n       (dma_cs_n),
        .intr_cs_n      (intr_cs_n),
        .tc_cs_n        (tc_cs_n),
        .ppi_cs_n       (ppi_cs_n),
        .wrt_nmi_reg_n  (wrt_nmi_reg_n),
        .wrt_dma_pg_reg_n   (wrt_dma_pg_reg_n),

        // Memory
        .a              (a[19:13]),
        .xmemr_n        (xmemr_n),
        .xmemw_n        (xmemw_n),
        .reset_drv_n    (reset_drv_n),
        .rom_addr_sel_n (rom_addr_sel_n),
        .ram_addr_sel_n (ram_addr_sel_n),
        .cs_n           (cs_n),

        // RAM timing
        .dack0          (dack0),
        .dack0_brd_n    (dack0_brd_n),
        .ras_n          (ras_n),
        .cas_n          (cas_n),
        .addr_sel       (addr_sel)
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

        // Channels. Channel 0 is the refresh. Sheet 12: the I/O channel
        .drq            ({drq_io_ch, drq0}),
        .dack0          (dack0),
        .dack0_brd_n    (dack0_brd_n),
        .dack_n         (dack_n),
        .t_c            (t_c),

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

    // Sheet 7: ROM and bus drivers. Its _in ports take what the other sheets drive.
    sb7 #(
        .XU28_FILE      (XU28_FILE),
        .XU29_FILE      (XU29_FILE),
        .XU30_FILE      (XU30_FILE),
        .XU31_FILE      (XU31_FILE),
        .XU32_FILE      (XU32_FILE),
        .XU33_FILE      (XU33_FILE)
    ) u_sb7 (
        .clock          (clock),

        // Sheet 12: AEN and DACK0
        .clk88          (clk88),
        .aen_brd        (aen_brd),
        .dack0_brd_n    (dack0_brd_n),
        .clk            (clk),
        .aen            (aen),
        .dack0_n        (dack0_n),

        .a              (a[12:0]),
        .xa_in          (sb6_xa_oe ? sb6_xa : 8'hFF),
        .xa_out         (sb7_xa),
        .xa_oe          (sb7_xa_oe),

        .d_in           (sb3_d_oe ? sb3_d :
                         sb8_d_oe ? sb8_d :
                         sb12_d_oe ? sb12_d : 8'hFF),
        .d_out          (sb7_d),
        .d_oe           (sb7_d_oe),
        .xd_in          (sb6_xd_oe  ? sb6_xd :
                         sb10_xd_oe ? sb10_xd :
                         sb11_xd_oe ? sb11_xd : 8'hFF),
        .xd_out         (sb7_xd),
        .xd_oe          (sb7_xd_oe),

        // Sheet 12: the system commands
        .dma_aen_n      (dma_aen_n),
        .ior_n_in       (sb3_ior_n),
        .iow_n_in       (sb3_iow_n),
        .memr_n_in      (sb3_memr_n),
        .memw_n_in      (sb3_memw_n),
        .ior_n_out      (sb7_ior_n),
        .iow_n_out      (sb7_iow_n),
        .memr_n_out     (sb7_memr_n),
        .memw_n_out     (sb7_memw_n),
        .xior_n_in      (sb6_xior_n),
        .xiow_n_in      (sb6_xiow_n),
        .xmemr_n_in     (sb6_xmemr_n),
        .xmemw_n_in     (sb6_xmemw_n),
        .xior_n_out     (sb7_xior_n),
        .xiow_n_out     (sb7_xiow_n),
        .xmemr_n_out    (sb7_xmemr_n),
        .xmemw_n_out    (sb7_xmemw_n),

        .rom_addr_sel_n (rom_addr_sel_n),
        .cs_n           (cs_n[7:2])
    );

    // Sheet 8: RAM banks 0 and 1, and the parity check
    sb8 u_sb8 (
        .clock          (clock),

        .a              (a[13:0]),
        .d_in           (sb3_d_oe ? sb3_d :
                         sb7_d_oe ? sb7_d :
                         sb12_d_oe ? sb12_d : 8'hFF),
        .d_out          (sb8_d),
        .d_oe           (sb8_d_oe),
        .xmemr_n        (xmemr_n),
        .xmemw_n        (xmemw_n),

        .ram_addr_sel_n (ram_addr_sel_n),
        .addr_sel       (addr_sel),
        .ras_n          (ras_n[1:0]),
        .cas_n          (cas_n[1:0]),

        .we_n           (ram_we_n),
        .ma             (ma),
        .md_in          (sb9_md_oe ? sb9_md : 8'hFF),
        .md_out         (sb8_md),
        .md_oe          (sb8_md_oe),
        .mdp_in         (sb9_md_oe ? sb9_mdp : 1'b1),
        .mdp_out        (sb8_mdp),
        .mdp_oe         (sb8_mdp_oe),

        // Sheet 11: parity check enable and status
        .enb_memory_pck_n   (enb_ram_pck_n),
        .pck            (pck),
        .pck_n          (pck_n)
    );

    // Sheet 9: RAM banks 2 and 3
    sb9 u_sb9 (
        .clock          (clock),

        .ras_n          (ras_n[3:2]),
        .cas_n          (cas_n[3:2]),
        .we_n           (ram_we_n),
        .ma             (ma),
        .md_in          (sb8_md_oe ? sb8_md : 8'hFF),
        .md_out         (sb9_md),
        .mdp_in         (sb8_mdp_oe ? sb8_mdp : 1'b1),
        .mdp_out        (sb9_mdp),
        .md_oe          (sb9_md_oe)
    );

    // Sheet 10: timer, speaker and cassette
    sb10 u_sb10 (
        .clock          (clock),

        .pclk           (pclk),
        .reset_drv_n    (reset_drv_n),

        .tc_cs_n        (tc_cs_n),
        .xior_n         (xior_n),
        .xiow_n         (xiow_n),
        .xa             (xa[1:0]),
        .xd_in          (xd),
        .xd_out         (sb10_xd),
        .xd_oe          (sb10_xd_oe),

        .irq0           (irq0),
        .t_c_2_out      (t_c_2_out),

        .dack0_brd_n    (dack0_brd_n),
        .drq0           (drq0),

        // Sheet 11: the PPI, which controls the speaker and the cassette. The
        // cassette connector has no pins on the FPGA board.
        .tim_2_gate_spk (tim_2_gate_spk),
        .spkr_data      (spkr_data),
        .motor_off      (motor_off),
        .cass_data_in   (cass_data_in),
        .speaker        (speaker),
        .cassette_data_in   (1'b0),
        .cassette_data_out  (),
        .cassette_motor_on  ()
    );

    // Sheet 11: 8255, DIP switches and keyboard
    sb11 u_sb11 (
        .clock          (clock),

        .pclk           (pclk),
        .reset          (pc_reset),
        .reset_drv_n    (reset_drv_n),

        .ppi_cs_n       (ppi_cs_n),
        .xior_n         (xior_n),
        .xiow_n         (xiow_n),
        .xa             (xa[1:0]),
        .xd_in          (xd),
        .xd_out         (sb11_xd),
        .xd_oe          (sb11_xd_oe),

        .pck            (pck),
        .io_ch_ck       (io_ch_ck),
        .t_c_2_out      (t_c_2_out),
        .cass_data_in   (cass_data_in),

        .tim_2_gate_spk (tim_2_gate_spk),
        .spkr_data      (spkr_data),
        .motor_off      (motor_off),
        .enb_ram_pck_n  (enb_ram_pck_n),
        .enable_io_ck_n (enable_io_ck_n),

        .irq1           (irq1),
        .np_instl_sw    (np_instl_sw),

        .sw1            (sw_sync[7:0]),
        .sw2            (sw_sync[15:8]),

        // The keyboard does not use its reset line
        .kbd_clk_in     (kbd_clk_in),
        .kbd_clk_low    (kbd_clk_low),
        .kbd_data_in    (kbd_data_in),
        .kbd_data_low   (kbd_data_low),
        .kbd_reset_n    ()
    );


    //
    // Keyboard, plugged into J7 on sheet 11. It runs on the FPGA's reset because a real
    // one does not see the PC's.
    //
    ps2_xt_keyboard u_keyboard (
        .clock          (clock),
        .reset          (reset),
        .ps2_clk        (PS2_CLK),
        .ps2_data       (PS2_DATA),
        .kbd_clk_in     (kbd_clk_in),
        .kbd_clk_low    (kbd_clk_low),
        .kbd_data_in    (kbd_data_in),
        .kbd_data_low   (kbd_data_low)
    );


    //
    // Expansion slots, J1 to J5
    //
    // slot_*[n] is what the card in slot n drives. Empty slots release everything.
    //
    wire    [19:0]  slot_a;
    wire            slot_ior_n;
    wire            slot_iow_n;
    wire            slot_memr_n;
    wire            slot_memw_n;
    wire            slot_clk;
    wire            slot_aen;
    wire            slot_reset_drv;
    wire            slot_t_c;
    wire    [3:0]   slot_dack_n;
    wire    [7:0]   slot_d_in           [1:5];
    wire    [7:0]   slot_d_out          [1:5];
    wire            slot_d_oe           [1:5];
    wire            slot_io_ch_ck_n     [1:5];
    wire            slot_io_ch_rdy      [1:5];
    wire            slot_hrq_io_ch_n    [1:5];
    wire    [7:2]   slot_irq            [1:5];
    wire    [7:2]   slot_irq_oe         [1:5];
    wire    [3:1]   slot_drq            [1:5];

    // Sheet 12: the I/O channel. The pins that no card uses yet are left open.
    sb12 u_sb12 (
        .p1_pwr_good    (pwr_good),
        .pwr_good       (sys_pwr_good),

        .a              (a),
        .d_in           (sb3_d_oe ? sb3_d :
                         sb7_d_oe ? sb7_d :
                         sb8_d_oe ? sb8_d : 8'hFF),
        .d_out          (sb12_d),
        .d_oe           (sb12_d_oe),
        .ior_n          (ior_n),
        .iow_n          (iow_n),
        .memr_n         (memr_n),
        .memw_n         (memw_n),

        .clk            (clk),
        .osc            (osc),
        .t_c            (t_c),
        .aen            (aen),
        .reset_drv      (reset_drv),
        .dack0_n        (dack0_n),
        .dack_n         (dack_n),
        .ale            (ale),

        .io_ch_ck_n     (io_ch_ck_n),
        .io_ch_rdy      (io_ch_rdy),
        .hrq_io_ch_n    (hrq_io_ch_n),
        .irq            (irq_io_ch),
        .drq            (drq_io_ch),

        .slot_a             (slot_a),
        .slot_ior_n         (slot_ior_n),
        .slot_iow_n         (slot_iow_n),
        .slot_memr_n        (slot_memr_n),
        .slot_memw_n        (slot_memw_n),
        .slot_clk           (slot_clk),
        .slot_osc           (),
        .slot_t_c           (slot_t_c),
        .slot_aen           (slot_aen),
        .slot_reset_drv     (slot_reset_drv),
        .slot_dack_n        (slot_dack_n),
        .slot_ale           (),

        .slot_d_in          (slot_d_in),
        .slot_d_out         (slot_d_out),
        .slot_d_oe          (slot_d_oe),
        .slot_io_ch_ck_n    (slot_io_ch_ck_n),
        .slot_io_ch_rdy     (slot_io_ch_rdy),
        .slot_hrq_io_ch_n   (slot_hrq_io_ch_n),
        .slot_irq           (slot_irq),
        .slot_irq_oe        (slot_irq_oe),
        .slot_drq           (slot_drq)
    );

    // J1: monochrome display and printer adapter
    wire            mda_irq7;
    wire            mda_irq7_oe;
    wire            mda_high_light;
    wire            mda_video;
    wire            mda_horiz_drive;
    wire            mda_vert_drive_n;
    wire            mda_dotclk;

    mda #(
        .U33_FILE       (MDA_U33_FILE)
    ) u_mda (
        .clock          (clock),

        .a              (slot_a),
        .d_in           (slot_d_in[1]),
        .d_out          (slot_d_out[1]),
        .d_oe           (slot_d_oe[1]),
        .aen            (slot_aen),
        .ior_n          (slot_ior_n),
        .iow_n          (slot_iow_n),
        .memr_n         (slot_memr_n),
        .memw_n         (slot_memw_n),
        .clk            (slot_clk),
        .reset_drv      (slot_reset_drv),
        .io_ch_rdy      (slot_io_ch_rdy[1]),
        .irq7           (mda_irq7),
        .irq7_oe        (mda_irq7_oe),

        // The display. The three color outputs do nothing for a monochrome one
        .red            (),
        .green          (),
        .blue           (),
        .high_light     (mda_high_light),
        .video          (mda_video),
        .horiz_drive    (mda_horiz_drive),
        .vert_drive_n   (mda_vert_drive_n),
        .dotclk         (mda_dotclk),

        // No light pen and no printer: open inputs read 1. If these ever go to FPGA
        // pins, they need synchronizers.
        .lpen_input     (1'b1),
        .lpen_sw        (1'b1),
        .strobe_n       (),
        .data           (),
        .ack_n          (1'b1),
        .busy           (1'b1),
        .pe             (1'b1),
        .slct           (1'b1),
        .auto_fd_xt_n   (),
        .error_n        (1'b1),
        .init_n         (),
        .slct_in_n      ()
    );

    assign  slot_irq[1]         = {mda_irq7, 5'b00000};
    assign  slot_irq_oe[1]      = {mda_irq7_oe, 5'b00000};
    assign  slot_io_ch_ck_n[1]  = 1'b1;
    assign  slot_hrq_io_ch_n[1] = 1'b1;
    assign  slot_drq[1]         = 3'b000;

    // J2: POST card. It only listens, so it is tied off below like an empty slot
    post_card u_post_card (
        .clock          (clock),

        .a              (slot_a[9:0]),
        .d_in           (slot_d_in[2]),
        .aen            (slot_aen),
        .iow_n          (slot_iow_n),
        .reset_drv      (slot_reset_drv),

        .an_n           (AN),
        .seg_n          ({DP, CG, CF, CE, CD, CC, CB, CA})
    );

    // J3: diskette drive adapter
    wire            fdd_irq6;
    wire            fdd_irq6_oe;
    wire            fdd_drq2;
    wire    [4:1]   fdd_drive_select_n;
    wire            fdd_step_n;
    wire            fdd_direction_n;
    wire            fdd_select_head_1_n;
    wire            fdd_track_0_n;
    wire            fdd_write_protect_n;
    wire    [6:0]   fdd_track;
    wire    [7:0]   fdd_sectors;
    wire            fdd_start;
    wire            fdd_write_sector;
    wire    [7:0]   fdd_sector;
    wire            fdd_busy;
    wire            fdd_done;
    wire            fdd_error;
    wire    [8:0]   fdd_buffer_address;
    wire    [7:0]   fdd_buffer_wdata;
    wire            fdd_buffer_write;
    wire    [7:0]   fdd_buffer_rdata;

    diskette_adapter u_diskette_adapter (
        .clock              (clock),

        .a                  (slot_a[9:0]),
        .d_in               (slot_d_in[3]),
        .d_out              (slot_d_out[3]),
        .d_oe               (slot_d_oe[3]),
        .aen                (slot_aen),
        .ior_n              (slot_ior_n),
        .iow_n              (slot_iow_n),
        .reset_drv          (slot_reset_drv),
        .t_c                (slot_t_c),
        .dack2_n            (slot_dack_n[2]),
        .drq2               (fdd_drq2),
        .irq6               (fdd_irq6),
        .irq6_oe            (fdd_irq6_oe),

        .drive_select_n     (fdd_drive_select_n),
        .motor_enable_n     (),
        .step_n             (fdd_step_n),
        .direction_n        (fdd_direction_n),
        .select_head_1_n    (fdd_select_head_1_n),

        // J1, for drives C and D, is empty
        .p2_write_protect_n (fdd_write_protect_n),
        .p2_track_0_n       (fdd_track_0_n),
        .j1_write_protect_n (1'b1),
        .j1_track_0_n       (1'b1),

        .track              (fdd_track),
        .sectors            (fdd_sectors),
        .start              (fdd_start),
        .write_sector       (fdd_write_sector),
        .sector             (fdd_sector),
        .busy               (fdd_busy),
        .done               (fdd_done),
        .error              (fdd_error),
        .buffer_address     (fdd_buffer_address),
        .buffer_wdata       (fdd_buffer_wdata),
        .buffer_write       (fdd_buffer_write),
        .buffer_rdata       (fdd_buffer_rdata)
    );

    assign  slot_irq[3]         = {1'b0, fdd_irq6, 4'b0000};
    assign  slot_irq_oe[3]      = {1'b0, fdd_irq6_oe, 4'b0000};
    assign  slot_drq[3]         = {1'b0, fdd_drq2, 1'b0};
    assign  slot_io_ch_ck_n[3]  = 1'b1;
    assign  slot_io_ch_rdy[3]   = 1'b1;
    assign  slot_hrq_io_ch_n[3] = 1'b1;

    // J2 drives nothing, and J4 and J5 are empty
    generate
        for (genvar n = 2; n <= 5; n++) if (n != 3) begin : g_silent_slot
            assign  slot_d_out[n]       = 8'hFF;
            assign  slot_d_oe[n]        = 1'b0;
            assign  slot_io_ch_ck_n[n]  = 1'b1;
            assign  slot_io_ch_rdy[n]   = 1'b1;
            assign  slot_hrq_io_ch_n[n] = 1'b1;
            assign  slot_irq[n]         = 6'b000000;
            assign  slot_irq_oe[n]      = 6'b000000;
            assign  slot_drq[n]         = 3'b000;
        end
    endgenerate


    //
    // Diskette drives A and B: images on the SD card, which is used in SPI mode. It runs on
    // the FPGA's reset, so that resetting the PC does not cut a write short.
    //
    wire            sd_ready;

    sd_diskette u_sd_diskette (
        .clock              (clock),
        .reset              (reset),

        .drive_select_n     (fdd_drive_select_n[2:1]),
        .step_n             (fdd_step_n),
        .direction_n        (fdd_direction_n),
        .select_head_1_n    (fdd_select_head_1_n),
        .track_0_n          (fdd_track_0_n),
        .write_protect_n    (fdd_write_protect_n),

        .track              (fdd_track),
        .sectors            (fdd_sectors),
        .start              (fdd_start),
        .write_sector       (fdd_write_sector),
        .sector             (fdd_sector),
        .busy               (fdd_busy),
        .done               (fdd_done),
        .error              (fdd_error),
        .buffer_address     (fdd_buffer_address),
        .buffer_wdata       (fdd_buffer_wdata),
        .buffer_write       (fdd_buffer_write),
        .buffer_rdata       (fdd_buffer_rdata),

        .ready              (sd_ready),

        .sd_power_n         (SD_RESET),
        .sd_sck             (SD_SCK),
        .sd_cs_n            (SD_DAT[3]),
        .sd_mosi            (SD_CMD),
        .sd_miso            (SD_DAT[0])
    );

    // SPI mode does not use these. The pins have pull-ups
    assign  SD_DAT[2:0] = 3'bzzz;


    //
    // Monitor: the card's 18.4 kHz picture, converted to VGA
    //
    mda_vga u_mda_vga (
        .clock          (clock),
        .dotclk         (mda_dotclk),
        .video          (mda_video),
        .high_light     (mda_high_light),
        .horiz_drive    (mda_horiz_drive),
        .vert_drive_n   (mda_vert_drive_n),

        .vga_clock      (vga_clock),
        .vga_r          (VGA_R),
        .vga_g          (VGA_G),
        .vga_b          (VGA_B),
        .vga_hs         (VGA_HS),
        .vga_vs         (VGA_VS)
    );


    //
    // Speaker: the audio jack's filter has its own pull-up, so 1 lets the pin go
    //
    assign  AUD_PWM = speaker ? 1'bz : 1'b0;
    assign  AUD_SD  = 1'b1;


    //
    // LEDs
    //
    //   0   clock is running and out of reset
    //   1   POWER GOOD
    //   2   blinks at about 0.75 Hz, counted from clock
    //   3   blinks while the 8088 runs bus cycles, counted from ALE
    //   4   an SD card with diskette images is in the slot
    //   5   the light of diskette drive A
    //   6   the light of diskette drive B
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

    assign  LED = {~fdd_drive_select_n[2:1], sd_ready, ale_count[20], blink_count[25], pwr_good, ~reset};

endmodule
