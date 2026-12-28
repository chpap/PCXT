// System board sheets 3 to 9 and 12 together, running a real 8088 program
// (sb12_test.S) from the ROMs on sheet 7, with a card in each of the five slots.
//
// The cards have memory, a port, an interrupt and wait states. The ones in slots 1 to
// 3 also use DMA channels 1 to 3. The testbench stands in for the I/O CH CK control
// bit of port 61h and for the timer's refresh requests.
`timescale 1ns / 1ps

//
// The card. See sb12_test.S for its addresses. It pulls I/O CH RDY low for
// 20 * SLOT clocks and drives wrong data until then, so a CPU or DMA controller that
// does not wait reads garbage.
//
module test_card #(
    parameter               SLOT = 1
) (
    input   wire            clock,
    input   wire    [19:0]  a,
    input   wire    [7:0]   d_in,
    output  wire    [7:0]   d_out,
    output  wire            d_oe,
    input   wire            ior_n, iow_n, memr_n, memw_n,
    input   wire            aen,
    input   wire            reset_drv,
    input   wire            t_c,
    input   wire    [3:0]   dack_n,
    output  wire            io_ch_ck_n,
    output  wire            io_ch_rdy,
    output  wire            hrq_io_ch_n,
    output  logic   [7:2]   irq,
    output  logic   [7:2]   irq_oe,
    output  logic   [3:1]   drq
);
    localparam  WAIT = 20 * SLOT;
    localparam  CHANNEL = SLOT <= 3 ? SLOT : 0;

    logic [7:0] mem [0:65535];
    logic [7:0] register = 0, control = 0;

    // DMA device: the bench sets request and to_send
    logic       request = 0;
    logic [7:0] to_send = 0;
    logic [7:0] received [$];
    int         terminal_counts = 0;

    wire        my_dack    = CHANNEL != 0 && !dack_n[CHANNEL];
    wire        mem_select = a[19:16] == SLOT && (!memr_n || !memw_n);
    wire        io_select  = !aen && a[15:4] == 12'(12'h030 + SLOT) && (!ior_n || !iow_n);
    int         waited = 0, hold = 0;
    wire        ready = waited >= WAIT;

    assign  io_ch_rdy   = !(mem_select || io_select) || ready;
    assign  d_oe        = (mem_select && !memr_n) || (io_select && !ior_n) || (my_dack && !ior_n);
    wire [7:0] data     = my_dack ? to_send : mem_select ? mem[a[15:0]] : a[0] ? control : ~register;
    assign  d_out       = my_dack || ready ? data : ~data;
    assign  io_ch_ck_n  = !control[2];
    assign  hrq_io_ch_n = !(hold > 0);

    always_comb begin
        irq = 0; irq_oe = 0; drq = 0;
        irq[SLOT + 2]    = control[0];
        irq_oe[SLOT + 2] = control[1];
        if (SLOT == 1) begin irq[2] = control[4]; irq_oe[2] = control[5]; end
        if (CHANNEL != 0) drq[CHANNEL] = request;
    end

    logic       l_memw_n = 1, l_iow_n = 1, l_t_c = 0, l_my_dack = 0, l_io = 0, l_mem = 0;
    logic [7:0] l_d = 0;
    logic [15:0] l_a = 0;

    always @(posedge clock) begin
        waited <= (mem_select || io_select) ? waited + 1 : 0;
        if (hold > 0) hold <= hold - 1;
        {l_memw_n, l_iow_n, l_t_c, l_my_dack} <= {memw_n, iow_n, t_c, my_dack};
        {l_io, l_mem, l_d, l_a} <= {io_select, mem_select, d_in, a[15:0]};
        if (my_dack) request <= 0;
        if (my_dack && t_c && !l_t_c) terminal_counts <= terminal_counts + 1;
        if (l_mem && !l_memw_n && memw_n) mem[l_a] <= l_d;
        if (!l_iow_n && iow_n) begin
            if (l_my_dack) received.push_back(l_d);
            if (l_io && !l_a[0]) register <= l_d;
            if (l_io && l_a[0]) begin
                control <= l_d;
                if (l_d[3]) hold <= 400;
            end
        end
        if (reset_drv) begin control <= 0; request <= 0; hold <= 0; end
    end
endmodule

module sb12_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    logic        pwr_good = 0;
    logic        drq0 = 0;

    wire         clk88, clk, reset, ale, lock_n, np_npi, nmi;
    wire  [2:0]  s_n;
    wire         dclk_posedge, dclk_negedge, reset_drv_n;
    wire         rdy_n_wait, rdy_to_dma, holda, aen_brd, aen_n, dma_wait_n, dma_aen_n;
    wire         aen, dack0_n;

    wire  [19:0] cpu_a, dma_a;
    wire         cpu_a_oe, dma_a_oe;
    wire  [7:0]  cpu_d, sb7_d;
    wire         cpu_d_oe, sb7_d_oe;
    wire         cpu_iow_n, cpu_memw_n, cpu_ior_n, cpu_memr_n;
    wire         sb7_iow_n, sb7_memw_n, sb7_ior_n, sb7_memr_n;

    wire         hrq_dma_n, dack0, dack0_brd_n, t_c;
    wire  [3:1]  dack_n;
    wire         osc, reset_drv;
    wire         sys_pwr_good, io_ch_ck_n, io_ch_rdy, hrq_io_ch_n;
    wire  [7:2]  irq_io_ch;
    wire  [3:1]  drq_io_ch;
    wire  [7:0]  sb12_d;
    wire         sb12_d_oe;
    wire  [7:0]  dma_xa, dma_xd, sb7_xd;
    wire  [12:0] sb7_xa;
    wire         dma_xa_oe, dma_xd_oe, sb7_xa_oe, sb7_xd_oe;
    wire         dma_xior_n, dma_xiow_n, dma_xmemr_n, dma_xmemw_n;
    wire         sb7_xior_n, sb7_xiow_n, sb7_xmemr_n, sb7_xmemw_n;

    wire         intr_cs_n, dma_cs_n, wrt_dma_pg_reg_n, wrt_nmi_reg_n, rom_addr_sel_n;
    wire  [7:0]  cs_n;

    //
    // Buses. A bus with no driver reads as all ones.
    //
    wire [19:0] a       = dma_a_oe ? dma_a : cpu_a_oe ? cpu_a : 20'hFFFFF;
    wire        ior_n   = cpu_ior_n  & sb7_ior_n;
    wire        iow_n   = cpu_iow_n  & sb7_iow_n;
    wire        memr_n  = cpu_memr_n & sb7_memr_n;
    wire        memw_n  = cpu_memw_n & sb7_memw_n;
    wire        xior_n  = dma_xior_n  & sb7_xior_n;
    wire        xiow_n  = dma_xiow_n  & sb7_xiow_n;
    wire        xmemr_n = dma_xmemr_n & sb7_xmemr_n;
    wire        xmemw_n = dma_xmemw_n & sb7_xmemw_n;
    wire [12:0] xa      = {sb7_xa[12:8], sb7_xa_oe ? sb7_xa[7:0] : dma_xa_oe ? dma_xa : 8'hFF};
    wire [7:0]  xd      = sb7_xd_oe ? sb7_xd : dma_xd_oe ? dma_xd : 8'hFF;

    wire  [3:0]  ras_n, cas_n;
    wire         addr_sel, ram_addr_sel_n;
    wire  [7:0]  sb8_d, sb8_md, sb9_md;
    wire         sb8_d_oe, sb8_md_oe, sb9_md_oe, sb8_mdp, sb8_mdp_oe, sb9_mdp;
    wire  [6:0]  ma;
    wire         we_n, pck, pck_n;
    logic        enable_io_ck_n = 1;        // bit 5 of port 61h

    // D as seen by each sheet, without what it drives itself
    wire [7:0]  d_to_sb3 = sb7_d_oe ? sb7_d : sb8_d_oe ? sb8_d : sb12_d_oe ? sb12_d : 8'hFF;
    wire [7:0]  d_to_sb7 = cpu_d_oe ? cpu_d : sb8_d_oe ? sb8_d : sb12_d_oe ? sb12_d : 8'hFF;
    wire [7:0]  d_to_sb8 = cpu_d_oe ? cpu_d : sb7_d_oe ? sb7_d : sb12_d_oe ? sb12_d : 8'hFF;
    wire [7:0]  d_to_sb12 = cpu_d_oe ? cpu_d : sb7_d_oe ? sb7_d : sb8_d_oe ? sb8_d : 8'hFF;
    wire [7:0]  d        = cpu_d_oe ? cpu_d : d_to_sb3;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(sys_pwr_good),
        .osc(osc), .pclk(), .clk88(clk88), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(aen_n), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq({irq_io_ch, 2'b00}), .np_npi(np_npi),
        .intr_cs_n(intr_cs_n), .xior_n(xior_n), .xiow_n(xiow_n), .xa0(xa[0]),
        .a(cpu_a), .a_oe(cpu_a_oe), .ale(ale),
        .d_in(d_to_sb3), .d_out(cpu_d), .d_oe(cpu_d_oe),
        .iow_n(cpu_iow_n), .memw_n(cpu_memw_n), .ior_n(cpu_ior_n), .memr_n(cpu_memr_n)
    );

    sb4 u_sb4 (
        .clock(clock), .clk88(clk88), .clk(clk),
        .dclk(), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .reset_drv(reset_drv), .reset_drv_n(reset_drv_n), .run(),
        .io_ch_rdy(io_ch_rdy), .xior_n(xior_n), .xiow_n(xiow_n), .xmemr_n(xmemr_n),
        .dack0_brd_n(dack0_brd_n), .rdy_n_wait(rdy_n_wait), .rdy_to_dma(rdy_to_dma),
        .s_n(s_n), .lock_n(lock_n), .hrq_dma_n(hrq_dma_n), .hrq_io_ch_n(hrq_io_ch_n),
        .holda(holda), .aen_brd(aen_brd), .aen_n(aen_n),
        .dma_wait_n(dma_wait_n), .dma_aen_n(dma_aen_n),
        .np_npi(np_npi), .np_instl_sw(1'b0), .pck_n(pck_n),
        .io_ch_ck_n(io_ch_ck_n), .enable_io_ck_n(enable_io_ck_n),
        .xd7(xd[7]), .wrt_nmi_reg_n(wrt_nmi_reg_n), .io_ch_ck(), .nmi(nmi)
    );

    sb5 u_sb5 (
        .clock(clock), .xa(xa[9:5]), .aen_n(aen_n), .xiow_n(xiow_n),
        .dma_cs_n(dma_cs_n), .intr_cs_n(intr_cs_n), .tc_cs_n(), .ppi_cs_n(),
        .wrt_nmi_reg_n(wrt_nmi_reg_n), .wrt_dma_pg_reg_n(wrt_dma_pg_reg_n),
        .a(a[19:13]), .xmemr_n(xmemr_n), .xmemw_n(xmemw_n), .reset_drv_n(reset_drv_n),
        .rom_addr_sel_n(rom_addr_sel_n), .ram_addr_sel_n(ram_addr_sel_n), .cs_n(cs_n),
        .dack0(dack0), .dack0_brd_n(dack0_brd_n), .ras_n(ras_n), .cas_n(cas_n), .addr_sel(addr_sel)
    );

    sb6 u_sb6 (
        .clock(clock), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .rdy_to_dma(rdy_to_dma), .holda(holda), .dma_aen_n(dma_aen_n),
        .hrq_dma_n(hrq_dma_n), .drq({drq_io_ch, drq0}), .dack0(dack0), .dack0_brd_n(dack0_brd_n),
        .dack_n(dack_n), .t_c(t_c),
        .dma_cs_n(dma_cs_n), .wrt_dma_pg_reg_n(wrt_dma_pg_reg_n),
        .xa_in(xa[3:0]), .xa_out(dma_xa), .xa_oe(dma_xa_oe),
        .xd_in(xd), .xd_out(dma_xd), .xd_oe(dma_xd_oe),
        .xior_n_in(xior_n), .xiow_n_in(xiow_n),
        .xior_n_out(dma_xior_n), .xiow_n_out(dma_xiow_n),
        .xmemr_n(dma_xmemr_n), .xmemw_n(dma_xmemw_n),
        .a(dma_a), .a_oe(dma_a_oe)
    );

    sb7 #(
        .XU28_FILE("sb12_test.2.mem"), .XU29_FILE("sb12_test.3.mem"),
        .XU30_FILE("sb12_test.4.mem"), .XU31_FILE("sb12_test.5.mem"),
        .XU32_FILE("sb12_test.6.mem"), .XU33_FILE("sb12_test.7.mem")
    ) u_sb7 (
        .clock(clock), .clk88(clk88), .aen_brd(aen_brd), .dack0_brd_n(dack0_brd_n),
        .clk(clk), .aen(aen), .dack0_n(dack0_n),
        .a(a[12:0]), .xa_in(dma_xa_oe ? dma_xa : 8'hFF), .xa_out(sb7_xa), .xa_oe(sb7_xa_oe),
        .d_in(d_to_sb7), .d_out(sb7_d), .d_oe(sb7_d_oe),
        .xd_in(dma_xd_oe ? dma_xd : 8'hFF), .xd_out(sb7_xd), .xd_oe(sb7_xd_oe),
        .dma_aen_n(dma_aen_n),
        .ior_n_in(cpu_ior_n), .iow_n_in(cpu_iow_n), .memr_n_in(cpu_memr_n), .memw_n_in(cpu_memw_n),
        .ior_n_out(sb7_ior_n), .iow_n_out(sb7_iow_n), .memr_n_out(sb7_memr_n), .memw_n_out(sb7_memw_n),
        .xior_n_in(dma_xior_n), .xiow_n_in(dma_xiow_n), .xmemr_n_in(dma_xmemr_n), .xmemw_n_in(dma_xmemw_n),
        .xior_n_out(sb7_xior_n), .xiow_n_out(sb7_xiow_n), .xmemr_n_out(sb7_xmemr_n), .xmemw_n_out(sb7_xmemw_n),
        .rom_addr_sel_n(rom_addr_sel_n), .cs_n(cs_n[7:2])
    );

    sb8 u_sb8 (
        .clock(clock), .a(a[13:0]), .d_in(d_to_sb8), .d_out(sb8_d), .d_oe(sb8_d_oe),
        .xmemr_n(xmemr_n), .xmemw_n(xmemw_n),
        .ram_addr_sel_n(ram_addr_sel_n), .addr_sel(addr_sel), .ras_n(ras_n[1:0]), .cas_n(cas_n[1:0]),
        .we_n(we_n), .ma(ma),
        .md_in(sb9_md_oe ? sb9_md : 8'hFF), .md_out(sb8_md), .md_oe(sb8_md_oe),
        .mdp_in(sb9_md_oe ? sb9_mdp : 1'b1), .mdp_out(sb8_mdp), .mdp_oe(sb8_mdp_oe),
        .enb_memory_pck_n(1'b1), .pck(pck), .pck_n(pck_n)
    );

    sb9 u_sb9 (
        .clock(clock), .ras_n(ras_n[3:2]), .cas_n(cas_n[3:2]), .we_n(we_n), .ma(ma),
        .md_in(sb8_md_oe ? sb8_md : 8'hFF), .md_out(sb9_md),
        .mdp_in(sb8_mdp_oe ? sb8_mdp : 1'b1), .mdp_out(sb9_mdp), .md_oe(sb9_md_oe)
    );

    //
    // Sheet 12 and the cards
    //
    wire  [19:0] slot_a;
    wire         slot_ior_n, slot_iow_n, slot_memr_n, slot_memw_n;
    wire         slot_clk, slot_osc, slot_t_c, slot_aen, slot_reset_drv, slot_ale;
    wire  [3:0]  slot_dack_n;
    wire  [7:0]  slot_d_in [1:5], slot_d_out [1:5];
    wire         slot_d_oe [1:5], slot_io_ch_ck_n [1:5], slot_io_ch_rdy [1:5], slot_hrq_io_ch_n [1:5];
    wire  [7:2]  slot_irq [1:5], slot_irq_oe [1:5];
    wire  [3:1]  slot_drq [1:5];

    sb12 dut (
        .p1_pwr_good(pwr_good), .pwr_good(sys_pwr_good),
        .a(a), .d_in(d_to_sb12), .d_out(sb12_d), .d_oe(sb12_d_oe),
        .ior_n(ior_n), .iow_n(iow_n), .memr_n(memr_n), .memw_n(memw_n),
        .clk(clk), .osc(osc), .t_c(t_c), .aen(aen), .reset_drv(reset_drv),
        .dack0_n(dack0_n), .dack_n(dack_n), .ale(ale),
        .io_ch_ck_n(io_ch_ck_n), .io_ch_rdy(io_ch_rdy), .hrq_io_ch_n(hrq_io_ch_n),
        .irq(irq_io_ch), .drq(drq_io_ch),
        .slot_a(slot_a), .slot_ior_n(slot_ior_n), .slot_iow_n(slot_iow_n),
        .slot_memr_n(slot_memr_n), .slot_memw_n(slot_memw_n),
        .slot_clk(slot_clk), .slot_osc(slot_osc), .slot_t_c(slot_t_c), .slot_aen(slot_aen),
        .slot_reset_drv(slot_reset_drv), .slot_dack_n(slot_dack_n), .slot_ale(slot_ale),
        .slot_d_in(slot_d_in), .slot_d_out(slot_d_out), .slot_d_oe(slot_d_oe),
        .slot_io_ch_ck_n(slot_io_ch_ck_n), .slot_io_ch_rdy(slot_io_ch_rdy),
        .slot_hrq_io_ch_n(slot_hrq_io_ch_n), .slot_irq(slot_irq), .slot_irq_oe(slot_irq_oe),
        .slot_drq(slot_drq)
    );

    generate
        for (genvar n = 1; n <= 5; n++) begin : g_card
            test_card #(.SLOT(n)) u_card (
                .clock(clock), .a(slot_a), .d_in(slot_d_in[n]), .d_out(slot_d_out[n]), .d_oe(slot_d_oe[n]),
                .ior_n(slot_ior_n), .iow_n(slot_iow_n), .memr_n(slot_memr_n), .memw_n(slot_memw_n),
                .aen(slot_aen), .reset_drv(slot_reset_drv), .t_c(slot_t_c), .dack_n(slot_dack_n),
                .io_ch_ck_n(slot_io_ch_ck_n[n]), .io_ch_rdy(slot_io_ch_rdy[n]),
                .hrq_io_ch_n(slot_hrq_io_ch_n[n]), .irq(slot_irq[n]), .irq_oe(slot_irq_oe[n]),
                .drq(slot_drq[n])
            );
        end
    endgenerate

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            if (errors < 30) $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Standing checks and records
    //
    logic [7:0]  port_e0 [$];
    logic        l_iow_n = 1, l_osc = 0, l_clk = 0, l_hold = 0, l_dack0_n = 1;
    logic [15:0] l_a = 0;
    logic [7:0]  l_d = 0;
    int          osc_edges = 0, clk_edges = 0, ale_cycles = 0, holds = 0, refreshes = 0;

    always @(negedge clock)
        if (!reset)
            check($countones({cpu_d_oe, sb7_d_oe, sb8_d_oe, slot_d_oe[1], slot_d_oe[2],
                              slot_d_oe[3], slot_d_oe[4], slot_d_oe[5]}) <= 1, "two drivers on D");

    always @(posedge clock) begin
        {l_iow_n, l_osc, l_clk, l_a, l_d} <= {iow_n, slot_osc, slot_clk, a[15:0], d};
        if (slot_osc && !l_osc) osc_edges <= osc_edges + 1;
        if (slot_clk && !l_clk) clk_edges <= clk_edges + 1;
        if (slot_ale) ale_cycles <= ale_cycles + 1;

        // A card's hold request gives it AEN, with the CPU off the bus
        l_hold <= slot_aen && !hrq_io_ch_n;
        if (slot_aen && !hrq_io_ch_n && !l_hold) holds <= holds + 1;
        if (slot_aen) check(!cpu_a_oe && !cpu_d_oe, "the CPU is on the bus during AEN");

        l_dack0_n <= slot_dack_n[0];
        if (!slot_dack_n[0] && l_dack0_n) refreshes <= refreshes + 1;

        if (!reset && !l_iow_n && iow_n && !aen_brd) begin
            if (l_a == 16'h0061) enable_io_ck_n <= l_d[5];
            if (l_a == 16'h00E0) port_e0.push_back(l_d);
        end
    end

    // One DMA transfer: request it, then wait until the bus is back
    task transfer(input int ch, input logic [7:0] data);
        int waited;
        @(negedge clock);
        case (ch)
            0: drq0 = 1;
            1: begin g_card[1].u_card.to_send = data; g_card[1].u_card.request = 1; end
            2: begin g_card[2].u_card.to_send = data; g_card[2].u_card.request = 1; end
            3: begin g_card[3].u_card.to_send = data; g_card[3].u_card.request = 1; end
        endcase
        waited = 0;
        while (slot_dack_n[ch] && waited < 4000) begin @(negedge clock); waited++; end
        check(waited < 4000, "no DACK");
        drq0 = 0;
        while (slot_aen && waited < 8000) begin @(negedge clock); waited++; end
        check(waited < 8000, "bus not returned");
        repeat (3 + ($urandom & 63)) @(negedge clock);
    endtask

    localparam int FIRST = 15;              // writes before the DMA transfers
    localparam logic [7:0] EXPECTED [0:FIRST+7] = '{
        8'hA1, 8'hA2, 8'hFF,                // ports, memory, no card
        8'hA3,                              // no interrupt from released lines
        8'h0A, 8'h0B, 8'h0C, 8'h0D, 8'h0E, 8'h0F,   // IRQ2 to IRQ7
        8'hBB, 8'hBB, 8'hBB, 8'hBB, 8'hBB,  // I/O CH CK from each slot
        8'hD1, 8'hE2, 8'hF3, 8'h04,         // channel 1 to RAM
        8'h31, 8'h42, 8'h53, 8'h64          // channel 2 to the card in slot 5
    };

    int waited = 0;

    task wait_for(input int writes);
        while (port_e0.size() < writes && waited < 4000000) begin @(negedge clock); waited++; end
        check(port_e0.size() == writes, "program did not get this far");
    endtask

    initial begin
        #20000 check(slot_reset_drv, "RESET DRV without POWER GOOD");
        pwr_good = 1;
        @(negedge reset);
        #1 check(!slot_reset_drv, "RESET DRV ends");
        wait_for(FIRST + 2);                // and A4 and A5
        check(port_e0[FIRST] == 8'hA4 && port_e0[FIRST + 1] == 8'hA5, "program order");
        check(holds == 5, "a hold request from each slot");
        port_e0 = port_e0[0:FIRST-1];

        for (int i = 0; i < 16; i++) transfer(0, 8'h00);
        check(refreshes == 16, "refresh cycles on DACK0");
        for (int i = 0; i < 4; i++) transfer(2, 8'(8'h31 + i * 17));
        for (int i = 0; i < 4; i++) transfer(3, 8'h00);
        for (int i = 0; i < 4; i++) transfer(1, 8'(8'hD1 + i * 17));
        wait_for(FIRST + 8);

        for (int i = 0; i < port_e0.size() && i < FIRST + 8; i++)
            if (port_e0[i] != EXPECTED[i]) begin
                $display("  port E0h write %0d: %02h, expected %02h", i, port_e0[i], EXPECTED[i]);
                check(0, "value reported by the program");
            end
        check(g_card[3].u_card.received.size() == 4, "channel 3: number of transfers");
        for (int i = 0; i < g_card[3].u_card.received.size(); i++)
            check(g_card[3].u_card.received[i] == 8'(8'h31 + i * 17), "channel 3: card to card");
        check(g_card[1].u_card.terminal_counts == 1 && g_card[2].u_card.terminal_counts == 1 &&
              g_card[3].u_card.terminal_counts == 1, "T/C on the last transfer of each channel");
        check(osc_edges > 2 * clk_edges && osc_edges < 4 * clk_edges, "OSC is 3 times CLK");
        check(ale_cycles > 1000, "ALE");

        $display("%0d bytes reported, %0d errors", port_e0.size(), errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
