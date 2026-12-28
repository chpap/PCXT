// System board sheets 3 to 7 together, running a real 8088 program (sb7_test.S)
// from the ROMs on sheet 7.
//
// The testbench stands in for the other sheets: RAM, an adapter card with one I/O
// port, and the devices that use DMA.
`timescale 1ns / 1ps

module sb7_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    logic        pwr_good = 0;
    logic [3:0]  drq = 0;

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

    // RAM, the card at port 300h and the device on DMA channel 2 drive D
    logic [7:0] ram [0:131071];
    logic [7:0] ram_q = 0;
    logic [7:0] device_out = 0;
    wire        ram_oe    = !memr_n && a[19:17] == 0;
    wire        card_oe   = !cpu_ior_n && a[15:0] == 16'h0300;
    wire        device_oe = !ior_n && !dack_n[2];
    wire        ext_d_oe  = ram_oe | card_oe | device_oe;
    wire [7:0]  ext_d     = ram_oe ? ram_q : card_oe ? 8'h6B : device_out;
    always @(posedge clock) ram_q <= ram[a[16:0]];

    wire [7:0]  d_others = cpu_d_oe ? cpu_d : ext_d_oe ? ext_d : 8'hFF;
    wire [7:0]  d        = sb7_d_oe ? sb7_d : d_others;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(), .clk88(clk88), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(aen_n), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq(8'h00), .np_npi(np_npi),
        .intr_cs_n(intr_cs_n), .xior_n(xior_n), .xiow_n(xiow_n), .xa0(xa[0]),
        .a(cpu_a), .a_oe(cpu_a_oe), .ale(ale),
        .d_in(sb7_d_oe ? sb7_d : ext_d_oe ? ext_d : 8'hFF), .d_out(cpu_d), .d_oe(cpu_d_oe),
        .iow_n(cpu_iow_n), .memw_n(cpu_memw_n), .ior_n(cpu_ior_n), .memr_n(cpu_memr_n)
    );

    sb4 u_sb4 (
        .clock(clock), .clk88(clk88), .clk(clk),
        .dclk(), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .reset_drv(), .reset_drv_n(reset_drv_n), .run(),
        .io_ch_rdy(1'b1), .xior_n(xior_n), .xiow_n(xiow_n), .xmemr_n(xmemr_n),
        .dack0_brd_n(dack0_brd_n), .rdy_n_wait(rdy_n_wait), .rdy_to_dma(rdy_to_dma),
        .s_n(s_n), .lock_n(lock_n), .hrq_dma_n(hrq_dma_n), .hrq_io_ch_n(1'b1),
        .holda(holda), .aen_brd(aen_brd), .aen_n(aen_n),
        .dma_wait_n(dma_wait_n), .dma_aen_n(dma_aen_n),
        .np_npi(np_npi), .np_instl_sw(1'b0), .pck_n(1'b1),
        .io_ch_ck_n(1'b1), .enable_io_ck_n(1'b1),
        .xd7(xd[7]), .wrt_nmi_reg_n(wrt_nmi_reg_n), .io_ch_ck(), .nmi(nmi)
    );

    sb5 u_sb5 (
        .clock(clock), .xa(xa[9:5]), .aen_n(aen_n), .xiow_n(xiow_n),
        .dma_cs_n(dma_cs_n), .intr_cs_n(intr_cs_n), .tc_cs_n(), .ppi_cs_n(),
        .wrt_nmi_reg_n(wrt_nmi_reg_n), .wrt_dma_pg_reg_n(wrt_dma_pg_reg_n),
        .a(a[19:13]), .xmemr_n(xmemr_n), .xmemw_n(xmemw_n), .reset_drv_n(reset_drv_n),
        .rom_addr_sel_n(rom_addr_sel_n), .ram_addr_sel_n(), .cs_n(cs_n),
        .dack0(dack0), .dack0_brd_n(dack0_brd_n), .ras_n(), .cas_n(), .addr_sel()
    );

    sb6 u_sb6 (
        .clock(clock), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .rdy_to_dma(rdy_to_dma), .holda(holda), .dma_aen_n(dma_aen_n),
        .hrq_dma_n(hrq_dma_n), .drq(drq), .dack0(dack0), .dack0_brd_n(dack0_brd_n),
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
        .XU28_FILE("sb7_test.2.mem"), .XU29_FILE("sb7_test.3.mem"),
        .XU30_FILE("sb7_test.4.mem"), .XU31_FILE("sb7_test.5.mem"),
        .XU32_FILE("sb7_test.6.mem"), .XU33_FILE("sb7_test.7.mem")
    ) dut (
        .clock(clock), .clk88(clk88), .aen_brd(aen_brd), .dack0_brd_n(dack0_brd_n),
        .clk(clk), .aen(aen), .dack0_n(dack0_n),
        .a(a[12:0]), .xa_in(dma_xa_oe ? dma_xa : 8'hFF), .xa_out(sb7_xa), .xa_oe(sb7_xa_oe),
        .d_in(d_others), .d_out(sb7_d), .d_oe(sb7_d_oe),
        .xd_in(dma_xd_oe ? dma_xd : 8'hFF), .xd_out(sb7_xd), .xd_oe(sb7_xd_oe),
        .dma_aen_n(dma_aen_n),
        .ior_n_in(cpu_ior_n), .iow_n_in(cpu_iow_n), .memr_n_in(cpu_memr_n), .memw_n_in(cpu_memw_n),
        .ior_n_out(sb7_ior_n), .iow_n_out(sb7_iow_n), .memr_n_out(sb7_memr_n), .memw_n_out(sb7_memw_n),
        .xior_n_in(dma_xior_n), .xiow_n_in(dma_xiow_n), .xmemr_n_in(dma_xmemr_n), .xmemw_n_in(dma_xmemw_n),
        .xior_n_out(sb7_xior_n), .xiow_n_out(sb7_xiow_n), .xmemr_n_out(sb7_xmemr_n), .xmemw_n_out(sb7_xmemw_n),
        .rom_addr_sel_n(rom_addr_sel_n), .cs_n(cs_n[7:2])
    );

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            if (errors < 30) $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Standing checks
    //
    always @(negedge clock)
        if (!reset) begin
            check($countones({cpu_d_oe, ext_d_oe, sb7_d_oe}) <= 1, "two drivers on D");
            // The 8237A core holds A15-A8 on XD for half a DCLK after its MEMR starts, so
            // it overlaps the ROM. Nothing uses XD then: the end of the read counts.
            check(!(sb7_xd_oe && dma_xd_oe) || !dma_xmemr_n, "two drivers on XD");
            check(!(sb7_xa_oe && dma_xa_oe), "two drivers on XA");
            check({xior_n, xiow_n, xmemr_n, xmemw_n} == {ior_n, iow_n, memr_n, memw_n},
                  "X commands differ from the system commands");
            check(xa[12:0] == a[12:0] || aen_brd, "XA differs from A");
            check(!dma_xa_oe || dma_aen_n || xa[7:0] == a[7:0], "XA differs from A in DMA");
            check(!sb7_d_oe || !aen_brd, "U13 on during DMA");
            check(clk == clk88 && aen == aen_brd && dack0_n == dack0_brd_n, "U15 buffers");
        end

    //
    // Checks at the end of each command, with the values from just before it
    //
    logic [7:0]  image [0:65535];
    logic [7:0]  port_e0 [$];
    logic [7:0]  device_got [$];
    logic [5:0]  roms_read = 0;             // CPU reads, by socket
    logic [12:0] rom_a_seen0 = 0, rom_a_seen1 = 0;
    int          rom_reads = 0, refreshes = 0;

    logic        l_memr_n = 1, l_memw_n = 1, l_iow_n = 1, l_aen = 0, l_dack3_n = 1, l_dack0_n = 1;
    logic [19:0] l_a = 0;
    logic [7:0]  l_d = 0, l_xd = 0;

    always @(posedge clock) begin
        {l_memr_n, l_memw_n, l_iow_n, l_aen} <= {memr_n, memw_n, iow_n, aen_brd};
        {l_dack3_n, l_dack0_n} <= {dack_n[3], dack0_brd_n};
        l_a  <= a;
        l_d  <= d;
        l_xd <= xd;
        if (!reset && !l_memr_n && memr_n && l_a[19:16] == 4'hF) begin
            check(l_xd == image[l_a[15:0]], "ROM data on XD");
            if (!l_aen) begin
                check(l_d == image[l_a[15:0]], "ROM data on D");
                rom_reads   <= rom_reads + 1;
                roms_read   <= roms_read | 6'(8'(1 << l_a[15:13]) >> 2);
                rom_a_seen0 <= rom_a_seen0 | ~l_a[12:0];
                rom_a_seen1 <= rom_a_seen1 | l_a[12:0];
            end
            else if (!l_dack3_n) device_got.push_back(l_xd);
        end
        if (!l_memr_n && memr_n && !l_dack0_n) refreshes <= refreshes + 1;
        if (!l_memw_n && memw_n && l_a[19:17] == 0) ram[l_a[16:0]] <= l_d;
        if (!l_iow_n && iow_n && !l_aen) begin
            check(l_xd == l_d, "write data on XD");
            if (l_a[15:0] == 16'h00E0) port_e0.push_back(l_d);
        end
    end

    // Request one transfer on a channel and drop the request at its DACK
    task transfer(input int ch, input logic [7:0] data);
        int waited;
        device_out = data;
        @(negedge clock) drq[ch] = 1;
        waited = 0;
        while ({dack_n, dack0_brd_n}[ch] && waited < 2000) begin @(negedge clock); waited++; end
        check(waited < 2000, "no DACK");
        drq[ch] = 0;
        while (aen_brd && waited < 4000) begin @(negedge clock); waited++; end
        check(waited < 4000, "bus not returned");
        repeat (3 + ($urandom & 63)) @(negedge clock);
    endtask

    localparam logic [7:0] EXPECTED [0:7] = '{
        8'hA1,              // ROMs read
        8'hC3, 8'h5A,       // RAM
        8'h96, 8'h3C,       // 8237A
        8'h6B, 8'hFF,       // the card, and a port with nothing there
        8'hA2               // DMA programmed
    };

    int file, bytes, waited = 0;

    initial begin
        file = $fopen("sb7_test.bin", "rb");
        bytes = (file != 0) ? $fread(image, file) : 0;
        check(bytes == 65536, "cannot read sb7_test.bin");

        #20000 pwr_good = 1;
        @(negedge reset);
        while (port_e0.size() < 8 && waited < 1000000) begin @(negedge clock); waited++; end
        check(port_e0.size() == 8, "program did not finish");
        for (int i = 0; i < port_e0.size() && i < 8; i++)
            if (port_e0[i] != EXPECTED[i]) begin
                $display("  port E0h write %0d: %02h, expected %02h", i, port_e0[i], EXPECTED[i]);
                check(0, "value read by the program");
            end
        check(&roms_read, "a ROM socket was not read");
        check(&rom_a_seen0 && &rom_a_seen1, "a ROM address line did not toggle");

        for (int i = 0; i < 4; i++) transfer(2, 8'(8'hD1 + i * 17));
        for (int i = 0; i < 4; i++)
            check(ram[17'h112FE + i] == 8'(8'hD1 + i * 17), "DMA from a device to RAM");
        for (int i = 0; i < 4; i++) transfer(3, 8'h00);
        check(device_got.size() == 4, "DMA from ROM: number of cycles");
        for (int i = 0; i < 20; i++) transfer(0, 8'h00);
        check(refreshes == 20, "refresh commands on the system side");

        $display("%0d ROM reads, %0d errors", rom_reads, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
