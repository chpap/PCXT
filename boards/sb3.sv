//
// sb3
// IBM 5150 SYSTEM BOARD, LOGIC SHEET 3 OF 12: PROCESSOR AND SUPPORT
//
// Source: IBM 5150 Technical Reference (6025005, August 1981), Appendix D,
// page D-2. Comments name the parts by their reference designators on that sheet.
//
//   Y1   crystal 14.31818 MHz           in this file
//   U11  8284A   clock generator        i8284
//   U3   8088    processor              i8088
//   XU4  socket  8087, not fitted       see below
//   U2   8259A   interrupt controller   KF8259
//   U6   8288    bus controller         KF8288
//   U10  LS373   address latch A19-A16  ls373
//   U9   LS373   address latch A15-A8   ls373
//   U7   LS373   address latch A7-A0    ls373
//   U8   LS245   data bus transceiver   ls245
//   U84  LS10    transceiver enable     in this file (one gate of three)
//
// Ports
//   Every off-sheet connection on the drawing is a port here, with the sheets it
//   goes to in its comment. An overbar becomes an _n suffix.
//
//   There are no internal tri-states. A bus that this sheet can release has an
//   _oe output: when it is 0, another sheet drives the bus. The four command
//   lines have pull-ups (RN1), so they read 1 when released, and the board can
//   simply AND them with the other drivers of the same line.
//
// Clocks
//   clock       50 MHz. Runs everything on this sheet except the 8088.
//   core_clock  100 MHz, edge-aligned with clock. Runs the 8088 core, whose
//               instruction timing at 4.77 MHz assumes this frequency.
//
//   CLK88, OSC and PCLK are ordinary signals that change on clock. Do not use
//   them as clocks. Logic that runs at the CPU rate uses clock with the enables
//   clk88_posedge and clk88_negedge, each high for the one clock period that
//   follows the edge.
//
// Differences from the drawing
//   - XU4 is an empty socket. The i8088 core has no QS0/QS1 or RQ/GT pins, so an
//     8087 cannot be added without changing the core.
//   - The i8088 core ties TEST low internally, so WAIT completes at once. On the
//     real board TEST is pulled high by RN1 and WAIT hangs with no 8087 fitted.
//   - The 8259A and 8288 have no reset pin, but their cores need one. They use
//     the RESET net.
//

`default_nettype none

module sb3 (
    input   wire            clock,
    input   wire            core_clock,

    // Clock and reset
    input   wire            pwr_good,           // (12)
    output  logic           osc,                // (12)    14.31818 MHz
    output  logic           pclk,               // (10,11) 2.38636 MHz
    output  logic           clk88,              // (4,7)   4.77273 MHz, 33% duty
    output  logic           clk88_posedge,      // Not on the drawing: clock enable
    output  logic           clk88_negedge,      // Not on the drawing: clock enable
    output  logic           reset,              // (4,6,11)

    // Wait states and DMA arbitration
    input   wire            dma_wait_n,         // (4)
    input   wire            rdy_n_wait,         // (4)     0 = ready, 1 = wait
    input   wire            aen_brd,            // (4)     1 = DMA owns the bus
    input   wire            aen_n,              // (4)     0 = DMA owns the bus
    output  logic   [2:0]   s_n,                // (4)     S2, S1, S0
    output  logic           lock_n,             // (4)

    // Interrupts
    input   wire            nmi,                // (4)
    input   wire    [7:0]   irq,                // (10) IRQ0, (11) IRQ1, (12) IRQ2-7
    output  logic           np_npi,             // (4)     8087 interrupt

    // 8259A register access
    input   wire            intr_cs_n,          // (5)
    input   wire            xior_n,             // (7)
    input   wire            xiow_n,             // (7)
    input   wire            xa0,                // (7)

    // Address bus
    output  logic   [19:0]  a,                  // (5,6,7,8,12)
    output  logic           a_oe,
    output  logic           ale,                // (12)

    // Data bus
    input   wire    [7:0]   d_in,               // (7,8,12)
    output  logic   [7:0]   d_out,              // (7,8,12)
    output  logic           d_oe,

    // Bus commands
    output  logic           iow_n,              // (7,12)
    output  logic           memw_n,             // (7,12)
    output  logic           ior_n,              // (7,12)
    output  logic           memr_n              // (7,12)
);

    // CPU local bus, AD7-AD0. The bus itself is resolved at the end of the file.
    logic   [7:0]   ad;


    //
    // Y1: 14.31818 MHz crystal (315/22 MHz)
    //
    // A phase accumulator makes it from the 50 MHz clock. It has 28.63636 M edges
    // per second, which is 63 for every 110 clocks. Single edges move by up to one
    // clock period, but the average frequency is exact.
    //
    localparam logic [7:0] Y1_EDGE_NUM = 8'd63;
    localparam logic [7:0] Y1_EDGE_DEN = 8'd110;

    logic   [7:0]   y1_phase = 8'd0;
    logic           y1       = 1'b0;
    wire    [7:0]   y1_phase_sum = y1_phase + Y1_EDGE_NUM;
    wire            y1_edge      = (y1_phase_sum >= Y1_EDGE_DEN);

    always_ff @(posedge clock) begin
        y1_phase <= y1_edge ? (y1_phase_sum - Y1_EDGE_DEN) : y1_phase_sum;
        y1       <= y1 ^ y1_edge;
    end


    //
    // U11: 8284A clock generator
    //
    // F/C is grounded, which selects the crystal, and CSYNC is grounded, so the
    // dividers run freely. ASYNC is grounded, which selects two-stage READY
    // synchronization. RDY2 is grounded and AEN2 is high, so only the first
    // RDY/AEN pair counts.
    //
    logic           ready;
    logic   [1:0]   pwr_good_sync = 2'b00;

    // PWR GOOD is asynchronous
    always_ff @(posedge clock)
        pwr_good_sync <= {pwr_good_sync[0], pwr_good};

    i8284 u11_8284a (
        .clock                                  (clock),

        .x1                                     (y1),
        .efi                                    (1'b0),
        .f_c                                    (1'b0),
        .csync                                  (1'b0),
        .osc                                    (osc),

        .clk                                    (clk88),
        .pclk                                   (pclk),
        .clk_ce_posedge                         (clk88_posedge),
        .clk_ce_negedge                         (clk88_negedge),

        .res_n                                  (pwr_good_sync[1]),
        .reset                                  (reset),

        .rdy1                                   (dma_wait_n),
        .aen1_n                                 (rdy_n_wait),
        .rdy2                                   (1'b0),
        .aen2_n                                 (1'b1),
        .async_n                                (1'b0),
        .ready                                  (ready)
    );


    //
    // U3: 8088 processor, in maximum mode (MN/MX grounded)
    //
    logic           intr;
    logic   [19:0]  cpu_ad;

    i8088 u3_8088 (
        .CORE_CLK                               (core_clock),
        .CLK                                    (clk88),
        .RESET                                  (reset),

        .READY                                  (ready),
        .INTR                                   (intr),
        .NMI                                    (nmi),

        .ad_out                                 (cpu_ad),
        .dout                                   (),
        .din                                    (ad),

        .lock_n                                 (lock_n),
        .s6_3_mux                               (),
        .s2_s0_out                              (s_n),
        .SEGMENT                                (),
        .biu_done                               (),

        // Cycle-accurate 4.77 MHz 8088
        .cycle_accrate                          (1'b1),
        .clock_cycle_counter_division_ratio     (8'd0),
        .clock_cycle_counter_decrement_value    (8'd1),
        .shift_read_timing                      (1'b0),
        .is8086                                 (1'b0),
        .fake286_flags                          (1'b0),

        // The core's private 16-bit memory path does not exist on this board
        .word_read_request                      (),
        .word_write_request                     (),
        .data_bus_word_out                      (),
        .data_bus_word                          (16'h0000),
        .word_access_possible                   (1'b0)
    );


    //
    // XU4: 8087 socket, empty
    //
    assign  np_npi = 1'b0;


    //
    // U6: 8288 bus controller
    //
    // IOB is grounded (system bus mode). AEN is AEN BRD and CEN is the AEN
    // signal, so both release the commands while DMA owns the bus. IOW and MEMW
    // come from the advanced write outputs, AIOWC and AMWC.
    //
    logic           inta_n;
    logic           den;
    logic           dt_r_n;
    logic           u6_io_enable;
    logic           u6_memory_enable;
    logic           u6_aiowc_n;
    logic           u6_iorc_n;
    logic           u6_amwc_n;
    logic           u6_mrdc_n;

    KF8288 u6_8288 (
        .clock                                  (clock),
        .cpu_ce_posedge                         (clk88_posedge),
        .cpu_ce_negedge                         (clk88_negedge),
        .reset                                  (reset),
        .address_enable_n                       (aen_brd),
        .command_enable                         (aen_n),
        .io_bus_mode                            (1'b0),

        .processor_status                       (s_n),

        .enable_io_command                      (u6_io_enable),
        .advanced_io_write_command_n            (u6_aiowc_n),
        .io_write_command_n                     (),
        .io_read_command_n                      (u6_iorc_n),
        .interrupt_acknowledge_n                (inta_n),

        .enable_memory_command                  (u6_memory_enable),
        .advanced_memory_write_command_n        (u6_amwc_n),
        .memory_write_command_n                 (),
        .memory_read_command_n                  (u6_mrdc_n),

        .direction_transmit_or_receive_n        (dt_r_n),
        .data_enable                            (den),
        .master_cascade_enable                  (),
        .peripheral_data_enable_n               (),
        .address_latch_enable                   (ale)
    );

    // RN1 pulls the command lines high when U6 releases them
    assign  iow_n  = u6_aiowc_n | ~u6_io_enable;
    assign  ior_n  = u6_iorc_n  | ~u6_io_enable;
    assign  memw_n = u6_amwc_n  | ~u6_memory_enable;
    assign  memr_n = u6_mrdc_n  | ~u6_memory_enable;


    //
    // U2: 8259A interrupt controller
    //
    // It sits on the CPU side of U8. Once the BIOS programs it for buffered mode,
    // SP/EN goes low whenever it drives AD7-AD0, which turns U8 off. Until then
    // SP/EN is an input that RN3 pulls high, making the 8259A a master.
    //
    logic   [7:0]   u2_data;
    logic           u2_data_oe_n;
    logic           u2_buffer_enable;
    logic           sp_en_n;

    KF8259 u2_8259a (
        .clock                                  (clock),
        .reset                                  (reset),
        .chip_select_n                          (intr_cs_n),
        .read_enable_n                          (xior_n),
        .write_enable_n                         (xiow_n),
        .address                                (xa0),
        .data_bus_in                            (ad),
        .data_bus_out                           (u2_data),
        .data_bus_io                            (u2_data_oe_n),

        .cascade_in                             (3'b000),
        .cascade_out                            (),
        .cascade_io                             (),

        .slave_program_n                        (1'b1),
        .buffer_enable                          (u2_buffer_enable),
        .slave_program_or_enable_buffer         (),

        .interrupt_acknowledge_n                (inta_n),
        .interrupt_to_cpu                       (intr),

        .interrupt_request                      (irq)
    );

    assign  sp_en_n = ~u2_buffer_enable;


    //
    // U10, U9, U7: LS373 address latches
    //
    // ALE opens them and AEN BRD releases their outputs. U10 uses only four of
    // its eight latches.
    //
    // On the drawing U7 is wired to AD7-AD0. Only the CPU drives those lines while
    // ALE is high, so U7 takes the CPU's output directly. Using ad here would form
    // a combinational loop from the address, through a read, back to the address.
    //
    logic   [3:0]   u10_unused;

    ls373 u10_ls373 (
        .clock  (clock),
        .g      (ale),
        .oe_n   (aen_brd),
        .d      ({4'b0000, cpu_ad[19:16]}),
        .q      ({u10_unused, a[19:16]}),
        .q_oe   (a_oe)
    );

    ls373 u9_ls373 (
        .clock  (clock),
        .g      (ale),
        .oe_n   (aen_brd),
        .d      (cpu_ad[15:8]),
        .q      (a[15:8]),
        .q_oe   ()                  // Same as U10
    );

    ls373 u7_ls373 (
        .clock  (clock),
        .g      (ale),
        .oe_n   (aen_brd),
        .d      (cpu_ad[7:0]),
        .q      (a[7:0]),
        .q_oe   ()                  // Same as U10
    );


    //
    // U84 (LS10) and U8 (LS245): data bus transceiver
    //
    // DIR is DT/R: 1 sends AD7-AD0 (side A) to D7-D0 (side B), 0 the reverse.
    //
    logic           u8_g_n;
    logic   [7:0]   ad_local;           // AD7-AD0 as driven on this side of U8
    logic   [7:0]   u8_a_out;
    logic           u8_a_oe;

    assign  u8_g_n   = ~(den & sp_en_n & sp_en_n);
    assign  ad_local = u2_data_oe_n ? cpu_ad[7:0] : u2_data;

    ls245 u8_ls245 (
        .dir    (dt_r_n),
        .oe_n   (u8_g_n),
        .a_in   (ad_local),
        .a_out  (u8_a_out),
        .a_oe   (u8_a_oe),
        .b_in   (d_in),
        .b_out  (d_out),
        .b_oe   (d_oe)
    );


    //
    // CPU local bus AD7-AD0
    //
    // U2 wins over U8. The two only overlap if software reads U2 before setting
    // buffered mode, which is a bus conflict on the real board.
    //
    assign  ad = (u8_a_oe & u2_data_oe_n) ? u8_a_out : ad_local;

endmodule

`default_nettype wire
