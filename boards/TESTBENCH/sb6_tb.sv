// System board sheets 3, 4 and 6 together, running a real 8088 program
// (sb6_test.S) that programs the 8237A.
//
// The testbench stands in for the other sheets: the device decodes of sheet 5, the
// bus drivers of sheet 7, ROM, RAM, and a device on each DMA channel.
`timescale 1ns / 1ps

module sb6_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    logic        pwr_good = 0;
    logic [3:0]  drq = 0;

    wire         clk88, reset, ale, lock_n, np_npi, nmi;
    wire  [2:0]  s_n;
    wire         dclk_posedge, dclk_negedge, reset_drv_n;
    wire         rdy_n_wait, rdy_to_dma, holda, aen_brd, aen_n, dma_wait_n, dma_aen_n;

    wire  [19:0] cpu_a, dma_a;
    wire         cpu_a_oe, dma_a_oe;
    wire  [7:0]  cpu_d;
    wire         cpu_d_oe;
    wire         cpu_iow_n, cpu_memw_n, cpu_ior_n, cpu_memr_n;

    wire         hrq_dma_n, dack0, dack0_brd_n, t_c;
    wire  [3:1]  dack_n;
    wire  [7:0]  xa_out, xd_out;
    wire         xa_oe, xd_oe;
    wire         dma_xior_n, dma_xiow_n, dma_xmemr_n, dma_xmemw_n;

    //
    // Buses. A bus with no driver reads as all ones.
    //
    wire [19:0] a = dma_a_oe ? dma_a : cpu_a_oe ? cpu_a : 20'hFFFFF;

    // Sheet 7, U14: the X commands follow the CPU's, or the reverse during DMA
    wire        xior_n  = dma_xior_n  & (dma_aen_n ? cpu_ior_n  : 1'b1);
    wire        xiow_n  = dma_xiow_n  & (dma_aen_n ? cpu_iow_n  : 1'b1);
    wire        xmemr_n = dma_xmemr_n & (dma_aen_n ? cpu_memr_n : 1'b1);
    wire        xmemw_n = dma_xmemw_n & (dma_aen_n ? cpu_memw_n : 1'b1);
    wire        ior_n   = cpu_ior_n  & (dma_aen_n ? 1'b1 : dma_xior_n);
    wire        iow_n   = cpu_iow_n  & (dma_aen_n ? 1'b1 : dma_xiow_n);
    wire        memr_n  = cpu_memr_n & (dma_aen_n ? 1'b1 : dma_xmemr_n);
    wire        memw_n  = cpu_memw_n & (dma_aen_n ? 1'b1 : dma_xmemw_n);

    // Sheet 7, U16 and U13: off while AEN BRD is high
    wire [7:0]  xa = !aen_brd ? a[7:0] : xa_oe ? xa_out : 8'hFF;
    wire [7:0]  xd = xd_oe ? xd_out : (!aen_brd && cpu_d_oe) ? cpu_d : 8'hFF;

    // Sheet 5, U66 and its gates
    wire        io_decode = aen_n && a[9:8] == 2'b00;
    wire        dma_cs_n         = !(io_decode && a[7:5] == 3'd0);
    wire        wrt_dma_pg_reg_n = !(io_decode && a[7:5] == 3'd4 && !xiow_n);

    logic [7:0] mem_io_data = 0;
    wire  [7:0] d_in = (!dma_cs_n && !cpu_ior_n) ? xd : mem_io_data;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(), .clk88(clk88), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(aen_n), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq(8'h00), .np_npi(np_npi),
        .intr_cs_n(1'b1), .xior_n(xior_n), .xiow_n(xiow_n), .xa0(xa[0]),
        .a(cpu_a), .a_oe(cpu_a_oe), .ale(ale),
        .d_in(d_in), .d_out(cpu_d), .d_oe(cpu_d_oe),
        .iow_n(cpu_iow_n), .memw_n(cpu_memw_n), .ior_n(cpu_ior_n), .memr_n(cpu_memr_n)
    );

    sb4 u_sb4 (
        .clock(clock), .clk88(clk88), .clk(clk88),
        .dclk(), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .reset_drv(), .reset_drv_n(reset_drv_n), .run(),
        .io_ch_rdy(1'b1), .xior_n(xior_n), .xiow_n(xiow_n), .xmemr_n(xmemr_n),
        .dack0_brd_n(dack0_brd_n), .rdy_n_wait(rdy_n_wait), .rdy_to_dma(rdy_to_dma),
        .s_n(s_n), .lock_n(lock_n), .hrq_dma_n(hrq_dma_n), .hrq_io_ch_n(1'b1),
        .holda(holda), .aen_brd(aen_brd), .aen_n(aen_n),
        .dma_wait_n(dma_wait_n), .dma_aen_n(dma_aen_n),
        .np_npi(np_npi), .np_instl_sw(1'b0), .pck_n(1'b1),
        .io_ch_ck_n(1'b1), .enable_io_ck_n(1'b1),
        .xd7(xd[7]), .wrt_nmi_reg_n(1'b1), .io_ch_ck(), .nmi(nmi)
    );

    sb6 dut (
        .clock(clock), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .rdy_to_dma(rdy_to_dma), .holda(holda), .dma_aen_n(dma_aen_n),
        .hrq_dma_n(hrq_dma_n), .drq(drq), .dack0(dack0), .dack0_brd_n(dack0_brd_n),
        .dack_n(dack_n), .t_c(t_c),
        .dma_cs_n(dma_cs_n), .wrt_dma_pg_reg_n(wrt_dma_pg_reg_n),
        .xa_in(xa[3:0]), .xa_out(xa_out), .xa_oe(xa_oe),
        .xd_in(xd), .xd_out(xd_out), .xd_oe(xd_oe),
        .xior_n_in(xior_n), .xiow_n_in(xiow_n),
        .xior_n_out(dma_xior_n), .xiow_n_out(dma_xiow_n),
        .xmemr_n(dma_xmemr_n), .xmemw_n(dma_xmemw_n),
        .a(dma_a), .a_oe(dma_a_oe)
    );

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            if (errors < 30) $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Memory, CPU I/O and the DMA devices
    //
    logic [7:0] rom [0:65535];
    logic [7:0] ram [0:1048575];
    logic [7:0] port_60 = 0;
    logic [7:0] device_out = 0;             // from the device to memory
    logic [7:0] device_got [$];             // from memory to the device
    logic [7:0] status_got [$];             // 8237A status read by the program

    wire dma_io_read = &dack_n ? 1'b0 : !ior_n;

    always @(posedge core_clock)
        if (dma_io_read)  mem_io_data <= device_out;
        else if (!memr_n) mem_io_data <= (a[19:16] == 4'hF) ? rom[a[15:0]] : ram[a];
        else if (!ior_n)  mem_io_data <= port_60;
        else              mem_io_data <= 8'hEE;

    wire  [7:0]  d_bus = cpu_d_oe ? cpu_d : mem_io_data;
    logic        last_memw_n = 1, last_iow_n = 1, last_memr_n = 1;
    logic [19:0] last_a = 0;
    logic [7:0]  last_d = 0;
    int          step = 0, passes = 0;

    // Log of the DMA cycles
    typedef struct packed { logic [19:0] addr; logic [3:0] dack_n; logic write; logic tc; } cycle_t;
    cycle_t      log [$];
    logic        tc_seen = 0;

    always @(posedge clock) begin
        last_memw_n <= memw_n;
        last_iow_n  <= iow_n;
        last_memr_n <= memr_n;
        last_a      <= a;
        last_d      <= d_bus;
        tc_seen     <= (aen_brd && (tc_seen || t_c));
        if (!last_memw_n && memw_n) ram[last_a] <= last_d;
        if (aen_brd) begin
            if (!last_memw_n && memw_n)
                log.push_back({last_a, {dack_n, dack0_brd_n}, 1'b1, tc_seen | t_c});
            if (!last_memr_n && memr_n) begin
                log.push_back({last_a, {dack_n, dack0_brd_n}, 1'b0, tc_seen | t_c});
                if (!(&dack_n)) device_got.push_back(last_d);
            end
        end
        else if (!last_iow_n && iow_n)
            case (last_a[15:0])
                16'h00E0: step <= int'(last_d);
                16'h00E1: passes <= passes + 1;
                16'h00E2: status_got.push_back(last_d);
                16'h00EF: check(0, "program read back wrong data");
                default:  ;                 // 8237A and page registers
            endcase
    end

    //
    // Standing checks
    //
    always @(negedge clock)
        if (!reset) begin
            check(!(dma_a_oe && cpu_a_oe), "two drivers on the address bus");
            check(!(xa_oe && !aen_brd), "two drivers on XA");
            check(!(xd_oe && !aen_brd && cpu_d_oe), "two drivers on XD");
            check(dack0 == !dack0_brd_n, "DACK0 and its inverse disagree");
            check($countones(~{dack_n, dack0_brd_n}) <= 1, "two DACKs at once");
            check(&{dack_n, dack0_brd_n} || aen_brd, "DACK without AEN");
            check(&{dma_xior_n, dma_xiow_n, dma_xmemr_n, dma_xmemw_n} || !dma_aen_n,
                  "8237A command without DMA AEN");
            check(ior_n || iow_n, "IOR and IOW together");
            check(memr_n || memw_n, "MEMR and MEMW together");
        end

    // The address must hold still while a command is active
    logic [19:0] held_a;
    logic        held = 0;
    always @(negedge clock) begin
        if (held && !(memr_n && memw_n))
            check(a == held_a, "address changed during a memory command");
        held   <= !(memr_n && memw_n);
        held_a <= a;
    end

    //
    // Sequence
    //
    task wait_for_step(input int n);
        int guard;
        guard = 0;
        while (step != n) begin
            @(negedge clock);
            guard++;
            if (guard > 400000) begin
                $display("FAIL: TIMEOUT waiting for step %0d", n);
                $display("RESULT: FAIL");
                $finish;
            end
        end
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
        while (!(&{dack_n, dack0_brd_n}) && waited < 4000) begin @(negedge clock); waited++; end
        while (aen_brd && waited < 4000) begin @(negedge clock); waited++; end
        check(waited < 4000, "bus not returned");
        repeat (3 + ($urandom & 63)) @(negedge clock);
    endtask

    task check_log(input int i, input logic [19:0] addr, input int ch,
                   input logic write, input logic tc);
        if (i >= log.size()) check(0, "DMA cycle missing");
        else begin
            if (log[i].addr != addr)
                $display("  cycle %0d of channel %0d: address %05h, expected %05h", i, ch, log[i].addr, addr);
            check(log[i].addr == addr, "DMA address");
            check(log[i].dack_n == ~(4'b0001 << ch), "DMA channel");
            check(log[i].write == write, "DMA direction");
            check(log[i].tc == tc, "terminal count");
        end
    endtask

    int      file, bytes, saved, refreshes;
    realtime t0;

    // CPU clocks, in all and with AEN BRD high
    int clk_count = 0, aen_count = 0;
    always @(negedge clk88) begin clk_count++; if (aen_brd) aen_count++; end

    initial begin
        file = $fopen("sb6_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb6_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end
        for (int i = 0; i < 1048576; i++) ram[i] = 8'(i * 7 + (i >> 8));

        #20000 pwr_good = 1;
        @(negedge reset);
        #100;
        check(hrq_dma_n && &dack_n && dack0_brd_n && !t_c, "DMA not idle after reset");
        check(!dma_a_oe && !xa_oe && !xd_oe, "sheet drives a bus after reset");

        // A masked channel must not get the bus
        wait_for_step(1);
        drq = 4'b1111;
        #20000 check(hrq_dma_n, "hold request from a masked channel");
        drq = 0;
        #1000;

        // Channel 2, device to memory, page 1, across a 256-byte boundary
        port_60 = 1;
        #30000;
        log = {};
        for (int i = 0; i < 8; i++) transfer(2, 8'(8'hA0 + i));
        check(log.size() == 8, "channel 2: number of cycles");
        for (int i = 0; i < 8; i++) begin
            check_log(i, 20'h112FC + 20'(i), 2, 1'b1, i == 7);
            check(ram[20'h112FC + i] == 8'(8'hA0 + i), "channel 2: data in memory");
        end
        // The channel masked itself at terminal count (no autoinitialize)
        drq[2] = 1;
        #20000 check(hrq_dma_n, "channel 2 still running after terminal count");
        drq[2] = 0;
        port_60 = 2;

        // Channel 3, memory to device, page 2
        wait_for_step(2);
        #30000;
        log = {};
        device_got = {};
        #60000;
        for (int i = 0; i < 4; i++) transfer(3, 8'h00);
        check(log.size() == 4 && device_got.size() == 4, "channel 3: number of cycles");
        for (int i = 0; i < 4; i++) begin
            check_log(i, 20'h212FE + 20'(i), 3, 1'b0, i == 3);
            check(device_got[i] == ram[20'h212FE + i], "channel 3: data at the device");
        end
        port_60 = 3;

        // Channel 1, device to memory, page 5
        wait_for_step(3);
        #60000;
        log = {};
        for (int i = 0; i < 5; i++) transfer(1, 8'(8'h30 + i));
        check(log.size() == 5, "channel 1: number of cycles");
        for (int i = 0; i < 5; i++) begin
            check_log(i, 20'h59ABC + 20'(i), 1, 1'b1, i == 4);
            check(ram[20'h59ABC + i] == 8'(8'h30 + i), "channel 1: data in memory");
        end
        port_60 = 4;
        wait_for_step(4);

        // Channel 0, refresh every 15 us for a while
        #60000;
        check(status_got.size() == 2, "status reads");
        check(status_got[0][3:0] == 4'b0100, "status after channel 2");
        check(status_got[1][3:0] == 4'b1010, "status after channels 1 and 3");
        log = {};
        saved = passes;
        aen_count = 0;
        for (int i = 0; i < 300; i++) begin
            t0 = $realtime;
            transfer(0, 8'h00);
            while ($realtime - t0 < 15000) @(negedge clock);
        end
        refreshes = log.size();
        check(refreshes == 300, "number of refresh cycles");
        for (int i = 0; i < 300; i++) check_log(i, 20'h50000 + 20'(i), 0, 1'b0, 1'b0);
        check(passes > saved + 3, "program did not go on during refresh");
        check(aen_count == 6 * refreshes, "refresh is not 6 CPU clocks");
        $display("refresh: the CPU is off the bus for %0.1f CPU clocks each time",
                 real'(aen_count) / refreshes);

        $display("%0d CPU clocks, %0d program passes, %0d errors", clk_count, passes, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
