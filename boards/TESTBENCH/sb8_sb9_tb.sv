// System board sheets 3 to 9 together, running a real 8088 program (sb8_sb9_test.S)
// from the ROMs on sheet 7 with the RAM on sheets 8 and 9.
//
// The testbench stands in for the other sheets: the parity control bit of port 61h,
// and the devices that use DMA. It also damages bits in the RAM chips.
`timescale 1ns / 1ps

module sb8_sb9_tb;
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

    wire  [3:0]  ras_n, cas_n;
    wire         addr_sel, ram_addr_sel_n;
    wire  [7:0]  sb8_d, sb8_md, sb9_md;
    wire         sb8_d_oe, sb8_md_oe, sb9_md_oe, sb8_mdp, sb8_mdp_oe, sb9_mdp;
    wire  [6:0]  ma;
    wire         we_n, pck, pck_n;
    logic        enb_memory_pck_n = 1;      // bit 4 of port 61h

    // The device on DMA channel 2 drives D
    logic [7:0] device_out = 0;
    wire        device_oe = !ior_n && !dack_n[2];

    // D as seen by each sheet, without what it drives itself
    wire [7:0]  d_to_sb3 = sb7_d_oe ? sb7_d : sb8_d_oe ? sb8_d : device_oe ? device_out : 8'hFF;
    wire [7:0]  d_to_sb7 = cpu_d_oe ? cpu_d : sb8_d_oe ? sb8_d : device_oe ? device_out : 8'hFF;
    wire [7:0]  d_to_sb8 = cpu_d_oe ? cpu_d : sb7_d_oe ? sb7_d : device_oe ? device_out : 8'hFF;
    wire [7:0]  d        = cpu_d_oe ? cpu_d : d_to_sb3;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(), .clk88(clk88), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(aen_n), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq(8'h00), .np_npi(np_npi),
        .intr_cs_n(intr_cs_n), .xior_n(xior_n), .xiow_n(xiow_n), .xa0(xa[0]),
        .a(cpu_a), .a_oe(cpu_a_oe), .ale(ale),
        .d_in(d_to_sb3), .d_out(cpu_d), .d_oe(cpu_d_oe),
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
        .np_npi(np_npi), .np_instl_sw(1'b0), .pck_n(pck_n),
        .io_ch_ck_n(1'b1), .enable_io_ck_n(1'b1),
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
        .XU28_FILE("sb8_sb9_test.2.mem"), .XU29_FILE("sb8_sb9_test.3.mem"),
        .XU30_FILE("sb8_sb9_test.4.mem"), .XU31_FILE("sb8_sb9_test.5.mem"),
        .XU32_FILE("sb8_sb9_test.6.mem"), .XU33_FILE("sb8_sb9_test.7.mem")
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
        .enb_memory_pck_n(enb_memory_pck_n), .pck(pck), .pck_n(pck_n)
    );

    sb9 u_sb9 (
        .clock(clock), .ras_n(ras_n[3:2]), .cas_n(cas_n[3:2]), .we_n(we_n), .ma(ma),
        .md_in(sb8_md_oe ? sb8_md : 8'hFF), .md_out(sb9_md),
        .mdp_in(sb8_mdp_oe ? sb8_mdp : 1'b1), .mdp_out(sb9_mdp), .md_oe(sb9_md_oe)
    );

    // A board with only bank 0 installed, listening to the same signals
    wire  [7:0]  small_d, small8_md, small9_md;
    wire         small_d_oe, small8_md_oe, small9_md_oe, small8_mdp, small8_mdp_oe, small9_mdp;
    wire  [6:0]  small_ma;
    wire         small_we_n, small_pck, small_pck_n;

    sb8 #(.BANK1_INSTALLED(0)) small_sb8 (
        .clock(clock), .a(a[13:0]), .d_in(d_to_sb8), .d_out(small_d), .d_oe(small_d_oe),
        .xmemr_n(xmemr_n), .xmemw_n(xmemw_n),
        .ram_addr_sel_n(ram_addr_sel_n), .addr_sel(addr_sel), .ras_n(ras_n[1:0]), .cas_n(cas_n[1:0]),
        .we_n(small_we_n), .ma(small_ma),
        .md_in(small9_md_oe ? small9_md : 8'hFF), .md_out(small8_md), .md_oe(small8_md_oe),
        .mdp_in(small9_md_oe ? small9_mdp : 1'b1), .mdp_out(small8_mdp), .mdp_oe(small8_mdp_oe),
        .enb_memory_pck_n(enb_memory_pck_n), .pck(small_pck), .pck_n(small_pck_n)
    );

    sb9 #(.BANK2_INSTALLED(0), .BANK3_INSTALLED(0)) small_sb9 (
        .clock(clock), .ras_n(ras_n[3:2]), .cas_n(cas_n[3:2]), .we_n(small_we_n), .ma(small_ma),
        .md_in(small8_md_oe ? small8_md : 8'hFF), .md_out(small9_md),
        .mdp_in(small8_mdp_oe ? small8_mdp : 1'b1), .mdp_out(small9_mdp), .md_oe(small9_md_oe)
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
            check($countones({cpu_d_oe, sb7_d_oe, sb8_d_oe, device_oe}) <= 1, "two drivers on D");
            check($countones(~cas_n) <= 1, "CAS to two banks");
            // Both are 1 for a moment when the check is turned off after an error
            check(pck == ~pck_n || (pck && enb_memory_pck_n), "PCK outputs");
        end

    //
    // Checks at the end of each command, with the values from just before it
    //
    logic [7:0]  image [0:65535];
    logic [7:0]  model [0:65535];           // what the RAM should hold
    logic        known [0:65535];
    logic [7:0]  port_e0 [$];
    logic [7:0]  device_got [$];
    logic [3:0]  banks_read = 0;
    logic [127:0] rows_refreshed = 0;
    logic [3:0]  l_ras_n = '1, l_cas_n = '1;
    int          ram_reads = 0, ram_writes = 0, refreshes = 0;

    logic        l_memr_n = 1, l_memw_n = 1, l_iow_n = 1, l_aen = 0, l_dack3_n = 1, l_dack0_n = 1;
    logic        l_small_d_oe = 0;
    logic [19:0] l_a = 0;
    logic [7:0]  l_d = 0, l_small_d = 0;

    initial for (int i = 0; i < 65536; i++) known[i] = 0;

    always @(posedge clock) begin
        {l_memr_n, l_memw_n, l_iow_n, l_aen} <= {memr_n, memw_n, iow_n, aen_brd};
        {l_dack3_n, l_dack0_n} <= {dack_n[3], dack0_brd_n};
        {l_ras_n, l_cas_n} <= {ras_n, cas_n};
        {l_small_d_oe, l_small_d} <= {small_d_oe, small_d};
        l_a <= a;
        l_d <= d;
        if (!reset && !l_memr_n && memr_n) begin
            if (!l_dack0_n) begin
                check(l_ras_n == 4'b0000 && l_cas_n == 4'b1111, "a refresh is RAS alone, to all banks");
                refreshes <= refreshes + 1;
                rows_refreshed[l_a[6:0]] <= 1'b1;
            end
            else if (l_a[19:16] == 0) begin
                check(known[l_a[15:0]], "the program read RAM it did not write");
                if (l_d != model[l_a[15:0]] && errors < 30)
                    $display("  RAM %05h: %02h, expected %02h", l_a, l_d, model[l_a[15:0]]);
                check(l_d == model[l_a[15:0]], "RAM data");
                check(l_small_d_oe && l_small_d == (l_a[15:14] == 0 ? l_d : 8'hFF), "RAM data with empty banks");
                ram_reads <= ram_reads + 1;
                banks_read[l_a[15:14]] <= 1'b1;
                if (!l_dack3_n) device_got.push_back(l_d);
            end
            else check(l_ras_n == 4'b1111 && l_cas_n == 4'b1111, "RAM selected outside its addresses");
        end
        if (!reset && !l_memw_n && memw_n && l_a[19:16] == 0) begin
            model[l_a[15:0]] <= l_d;
            known[l_a[15:0]] <= 1;
            ram_writes <= ram_writes + 1;
        end
        if (!reset && !l_iow_n && iow_n && !l_aen) begin
            if (l_a[15:0] == 16'h0061) begin
                enb_memory_pck_n <= l_d[4];
                // The NMI program turns the check off only after many good reads
                if (port_e0.size() > 0 && port_e0[$] == 8'hBB && l_d[4])
                    check(pck, "a parity error stays until it is cleared");
            end
            if (l_a[15:0] == 16'h00E0) port_e0.push_back(l_d);
            // Damage one bit of a byte, on request from the program
            if (l_a[15:0] == 16'h00E2) damage(l_d);
        end
    end

    // Where a byte ends up in the chips: row A6-A0, column A13-A7, both inverted
    function automatic logic [13:0] cell_of(input logic [15:0] address);
        return ~{address[6:0], address[13:7]};
    endfunction

    task damage(input logic [7:0] which);
        case (which)
            8'd1: begin     // data bit 3 of 5678h, in bank 1
                u_sb8.g_bank[1].g_bit[3].g_chip.u_dram.mem[cell_of(16'h5678)] ^= 1'b1;
                model[16'h5678] ^= 8'h08;
            end
            8'd2:           // the parity bit of DEF1h, in bank 3
                u_sb9.g_bank[3].g_bit[8].g_chip.u_dram.mem[cell_of(16'hDEF1)] ^= 1'b1;
            default: check(0, "unknown damage request");
        endcase
    endtask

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

    localparam logic [7:0] EXPECTED [0:9] = '{
        8'hA1, 8'hA2,       // pattern and address lines, no parity error
        8'hBB, 8'h3F,       // parity error from a data bit, and the byte read
        8'h37,              // the same byte after it was written again
        8'hBB, 8'hC4,       // parity error from a parity bit
        8'hC4, 8'hC4,       // no error with the check off, nor after it is back on
        8'hA3               // DMA programmed
    };

    int file, bytes, waited = 0;

    initial begin
        file = $fopen("sb8_sb9_test.bin", "rb");
        bytes = (file != 0) ? $fread(image, file) : 0;
        check(bytes == 65536, "cannot read sb8_sb9_test.bin");

        #20000 pwr_good = 1;
        @(negedge reset);
        while (port_e0.size() < 10 && waited < 4000000) begin @(negedge clock); waited++; end
        check(port_e0.size() == 10, "program did not finish");
        for (int i = 0; i < port_e0.size() && i < 10; i++)
            if (port_e0[i] != EXPECTED[i]) begin
                $display("  port E0h write %0d: %02h, expected %02h", i, port_e0[i], EXPECTED[i]);
                check(0, "value read by the program");
            end
        check(&banks_read, "a bank was not read");

        // Channel 2 writes RAM across the border between banks 2 and 3, and
        // channel 3 reads it back
        for (int i = 0; i < 4; i++) transfer(2, 8'(8'hD1 + i * 17));
        for (int i = 0; i < 4; i++)
            check(known[16'hBFFE + i] && model[16'hBFFE + i] == 8'(8'hD1 + i * 17), "DMA from a device to RAM");
        for (int i = 0; i < 4; i++) transfer(3, 8'h00);
        check(device_got.size() == 4, "DMA from RAM: number of cycles");
        for (int i = 0; i < device_got.size(); i++)
            check(device_got[i] == 8'(8'hD1 + i * 17), "DMA from RAM to a device");
        for (int i = 0; i < 128; i++) transfer(0, 8'h00);
        check(refreshes == 128 && &rows_refreshed, "128 refreshes reach every row");
        check(pck == 0 && small_pck == 0, "no parity error at the end");

        $display("%0d RAM writes, %0d RAM reads, %0d errors", ram_writes, ram_reads, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
