// System board sheet 5, in two parts:
//   - u_decode gets every combination of its inputs, and is compared with the
//     5150's memory and I/O maps
//   - u_board runs with sheet 3 and a real 8088 program (sb5_test.S), with models
//     of the ROMs and dynamic RAMs that see only the signals sheet 5 gives them
`timescale 1ns / 1ps

module sb5_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            if (errors < 30) $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Part 1: the decodes on their own
    //
    logic [9:5]   t_xa = 0;
    logic [19:13] t_a = 0;
    logic         t_aen_n = 1, t_xiow_n = 1, t_xmemr_n = 1, t_xmemw_n = 1;
    logic         t_reset_drv_n = 1, t_dack0 = 0;

    wire          t_dma_cs_n, t_intr_cs_n, t_tc_cs_n, t_ppi_cs_n;
    wire          t_wrt_nmi_reg_n, t_wrt_dma_pg_reg_n;
    wire          t_rom_addr_sel_n, t_ram_addr_sel_n, t_addr_sel;
    wire [7:0]    t_cs_n;
    wire [3:0]    t_ras_n, t_cas_n;

    sb5 u_decode (
        .clock(clock), .xa(t_xa), .aen_n(t_aen_n), .xiow_n(t_xiow_n),
        .dma_cs_n(t_dma_cs_n), .intr_cs_n(t_intr_cs_n), .tc_cs_n(t_tc_cs_n),
        .ppi_cs_n(t_ppi_cs_n), .wrt_nmi_reg_n(t_wrt_nmi_reg_n),
        .wrt_dma_pg_reg_n(t_wrt_dma_pg_reg_n),
        .a(t_a), .xmemr_n(t_xmemr_n), .xmemw_n(t_xmemw_n),
        .reset_drv_n(t_reset_drv_n), .rom_addr_sel_n(t_rom_addr_sel_n),
        .ram_addr_sel_n(t_ram_addr_sel_n), .cs_n(t_cs_n),
        .dack0(t_dack0), .dack0_brd_n(~t_dack0),
        .ras_n(t_ras_n), .cas_n(t_cas_n), .addr_sel(t_addr_sel)
    );

    task test_io;
        int         port;
        logic [5:0] expected_n;
        for (int i = 0; i < 128; i++) begin
            {t_aen_n, t_xiow_n, t_xa} = i[6:0];
            port = int'(t_xa) * 32;
            expected_n = 6'b111111;
            if (t_aen_n) begin
                if (port == 'h000)              expected_n[0] = 0;
                if (port == 'h020)              expected_n[1] = 0;
                if (port == 'h040)              expected_n[2] = 0;
                if (port == 'h060)              expected_n[3] = 0;
                if (port == 'h080 && !t_xiow_n) expected_n[4] = 0;
                if (port == 'h0A0 && !t_xiow_n) expected_n[5] = 0;
            end
            #1;
            check({t_wrt_nmi_reg_n, t_wrt_dma_pg_reg_n, t_ppi_cs_n, t_tc_cs_n,
                   t_intr_cs_n, t_dma_cs_n} === expected_n,
                  $sformatf("I/O decode of port %h, aen_n=%b xiow_n=%b",
                            port, t_aen_n, t_xiow_n));
        end
        {t_aen_n, t_xiow_n} = 2'b11;
    endtask

    task test_selects;
        int         address;
        logic [7:0] expected_cs_n;
        for (int i = 0; i < 1024; i++) begin
            {t_dack0, t_reset_drv_n, t_xmemr_n, t_a} = i[9:0];
            address = int'(t_a) * 'h2000;
            expected_cs_n = 8'hFF;
            if (address >= 'hF0000 && t_reset_drv_n && !t_xmemr_n)
                expected_cs_n[(address - 'hF0000) / 'h2000] = 0;
            #1;
            check(t_cs_n === expected_cs_n, $sformatf("ROM chip selects at %h", address));
            check(t_rom_addr_sel_n === !(address >= 'hF0000),
                  $sformatf("ROM ADDR SEL at %h", address));
            check(t_ram_addr_sel_n === !(address < 'h10000 && !t_dack0),
                  $sformatf("RAM ADDR SEL at %h, dack0=%b", address, t_dack0));
        end
        {t_dack0, t_reset_drv_n, t_xmemr_n} = 3'b011;
        repeat (10) @(negedge clock);
    endtask

    // One command of ten clock periods at every address, as a read, a write and a
    // refresh. Checked every 20 ns, half way between the clock edges.
    task test_ram_timing;
        int         address;
        logic [3:0] bank_n;
        logic       ras, cas, column;
        for (int kind = 0; kind < 3; kind++)
            for (int i = 0; i < 128; i++) begin
                t_a     = i[6:0];
                t_dack0 = (kind == 2);
                address = i * 'h2000;
                bank_n  = 4'b1111;
                if (address < 'h10000) bank_n[address / 'h4000] = 0;

                @(posedge clock);
                #1;
                if (kind == 1) t_xmemw_n = 0; else t_xmemr_n = 0;
                for (int ns = 10; ns < 400; ns += 20) begin
                    @(negedge clock);
                    ras    = ns < 200;
                    column = ns > 60 && ns < 260;
                    cas    = ns > 100 && ns < 220;
                    check(t_ras_n === (!ras ? 4'b1111 : t_dack0 ? 4'b0000 : bank_n),
                          $sformatf("RAS at %h, %0d ns, kind %0d", address, ns, kind));
                    check(t_cas_n === (!cas || t_dack0 ? 4'b1111 : bank_n),
                          $sformatf("CAS at %h, %0d ns, kind %0d", address, ns, kind));
                    check(t_addr_sel === column,
                          $sformatf("ADDR SEL at %h, %0d ns, kind %0d", address, ns, kind));
                    if (ns == 190) begin
                        @(posedge clock);
                        #1 {t_xmemw_n, t_xmemr_n} = 2'b11;
                    end
                end
            end
        t_dack0 = 0;
    endtask

    //
    // Part 2: with sheet 3
    //
    logic       pwr_good = 0;
    logic [7:0] d_in;

    wire        reset, d_oe, iow_n, memw_n, ior_n, memr_n;
    wire [19:0] a;
    wire [7:0]  d_out;
    wire        dma_cs_n, intr_cs_n, tc_cs_n, ppi_cs_n, wrt_nmi_reg_n, wrt_dma_pg_reg_n;
    wire        rom_addr_sel_n, ram_addr_sel_n, addr_sel;
    wire [7:0]  cs_n;
    wire [3:0]  ras_n, cas_n;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(), .clk88(), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(1'b1), .rdy_n_wait(1'b0),
        .aen_brd(1'b0), .aen_n(1'b1), .s_n(), .lock_n(),
        .nmi(1'b0), .irq(8'h00), .np_npi(),
        .intr_cs_n(intr_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa0(a[0]),
        .a(a), .a_oe(), .ale(),
        .d_in(d_in), .d_out(d_out), .d_oe(d_oe),
        .iow_n(iow_n), .memw_n(memw_n), .ior_n(ior_n), .memr_n(memr_n)
    );

    sb5 u_board (
        .clock(clock), .xa(a[9:5]), .aen_n(1'b1), .xiow_n(iow_n),
        .dma_cs_n(dma_cs_n), .intr_cs_n(intr_cs_n), .tc_cs_n(tc_cs_n),
        .ppi_cs_n(ppi_cs_n), .wrt_nmi_reg_n(wrt_nmi_reg_n),
        .wrt_dma_pg_reg_n(wrt_dma_pg_reg_n),
        .a(a[19:13]), .xmemr_n(memr_n), .xmemw_n(memw_n),
        .reset_drv_n(~reset), .rom_addr_sel_n(rom_addr_sel_n),
        .ram_addr_sel_n(ram_addr_sel_n), .cs_n(cs_n),
        .dack0(1'b0), .dack0_brd_n(1'b1),
        .ras_n(ras_n), .cas_n(cas_n), .addr_sel(addr_sel)
    );

    logic [7:0] rom [0:65535];

    // Four banks of 16 KB, each addressed by 7 bits of row, then 7 of column. A
    // write happens when CAS starts, as on the real chips (early write).
    logic [7:0]  ram [0:3][0:16383];
    wire  [6:0]  ma = addr_sel ? a[13:7] : a[6:0];
    logic [6:0]  row [0:3];
    logic [13:0] cell_address [0:3];
    logic [3:0]  last_ras_n = 4'b1111, last_cas_n = 4'b1111;

    always @(posedge clock) begin
        for (int i = 0; i < 4; i++) begin
            if (last_ras_n[i] && !ras_n[i]) row[i] <= ma;
            if (last_cas_n[i] && !cas_n[i]) begin
                check(!ras_n[i], "CAS without RAS");
                cell_address[i] <= {ma, row[i]};
                if (!memw_n) begin
                    check(d_oe, "no write data when CAS starts");
                    ram[i][{ma, row[i]}] <= d_out;
                end
            end
        end
        last_ras_n <= ras_n;
        last_cas_n <= cas_n;
    end

    // Sheet 7 puts only the selected chip on the data bus
    always_comb begin
        d_in = 8'hEE;
        for (int i = 0; i < 8; i++)
            if (!cs_n[i]) d_in = rom[i * 8192 + int'(a[12:0])];
        for (int i = 0; i < 4; i++)
            if (!memr_n && !cas_n[i]) d_in = ram[i][cell_address[i]];
    end

    // Every I/O write, with the selects seen just before it ended:
    // {wrt nmi, wrt page, ppi, t/c, intr, dma}, 1 = active
    typedef struct packed {
        logic [15:0] port;
        logic [7:0]  data;
        logic [5:0]  selects;
    } io_write_t;

    io_write_t  io_writes [$];
    io_write_t  last_io = '0;
    logic       last_iow_n = 1;

    always @(posedge clock) begin
        if (!last_iow_n && iow_n) io_writes.push_back(last_io);
        last_iow_n <= iow_n;
        last_io    <= '{a[15:0], d_out, ~{wrt_nmi_reg_n, wrt_dma_pg_reg_n, ppi_cs_n,
                                          tc_cs_n, intr_cs_n, dma_cs_n}};
        if (!reset && iow_n)
            check(wrt_nmi_reg_n && wrt_dma_pg_reg_n, "register strobe without a write");
    end

    io_write_t  expected [$];
    logic [15:0] value;
    int         file, bytes, guard;

    task expect_io(input logic [15:0] port, input logic [7:0] data,
                   input logic [5:0] selects);
        expected.push_back({port, data, selects});
    endtask

    initial begin
        file = $fopen("sb5_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb5_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end

        test_io;
        test_selects;
        test_ram_timing;
        $display("decodes checked, %0d errors", errors);

        for (int i = 2; i < 8; i++)                         // ROM parts
            expect_io(16'h0080, 8'hC0 + 8'(i), 6'b010000);
        value = 16'h1110;                                   // RAM
        repeat (8) begin
            expect_io(16'h0081, value[7:0],  6'b010000);
            expect_io(16'h0081, value[15:8], 6'b010000);
            value += 16'h2222;
        end
        expect_io(16'h0082, 8'h10, 6'b010000);              // Bank 0 unchanged
        expect_io(16'h0020, 8'h13, 6'b000010);              // 8259A
        expect_io(16'h0021, 8'h08, 6'b000010);
        expect_io(16'h0021, 8'h09, 6'b000010);
        expect_io(16'h0021, 8'hB5, 6'b000010);
        expect_io(16'h0083, 8'hB5, 6'b010000);
        expect_io(16'h000F, 8'hB5, 6'b000001);              // The other devices
        expect_io(16'h0043, 8'hB5, 6'b000100);
        expect_io(16'h0061, 8'hB5, 6'b001000);
        expect_io(16'h00A0, 8'hB5, 6'b100000);
        expect_io(16'h00C0, 8'hB5, 6'b000000);
        expect_io(16'h03A0, 8'hB5, 6'b000000);
        expect_io(16'h0084, 8'hED, 6'b010000);

        pwr_good = 1;
        guard = 0;
        while (io_writes.size() < expected.size() && guard < 100000) begin
            @(negedge clock);
            guard++;
        end
        check(io_writes.size() == expected.size(), "the program did not finish");
        foreach (io_writes[i])
            if (i < expected.size() && io_writes[i] !== expected[i]) begin
                errors++;
                $display("FAIL: I/O write %0d is port %h data %h selects %b, expected %h %h %b",
                         i, io_writes[i].port, io_writes[i].data, io_writes[i].selects,
                         expected[i].port, expected[i].data, expected[i].selects);
            end

        $display("%0d I/O writes, %0d errors", io_writes.size(), errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
