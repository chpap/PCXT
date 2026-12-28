// System board sheet 3 running a real 8088 program (sb3_test.S).
//
// The testbench stands in for the other sheets: ROM, RAM, one input port, the
// 8259A chip select, the wait and DMA lines from sheet 4, and the interrupts.
`timescale 1ns / 1ps

module sb3_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    logic       pwr_good = 0, dma_wait_n = 1, rdy_n_wait = 0, aen_brd = 0, nmi = 0;
    logic [7:0] irq = 0, d_in = 0;

    wire        osc, pclk, clk88, clk88_posedge, clk88_negedge, reset;
    wire [2:0]  s_n;
    wire        lock_n, np_npi, a_oe, ale, d_oe, iow_n, memw_n, ior_n, memr_n;
    wire [19:0] a;
    wire [7:0]  d_out;

    // Ports 20h-3Fh, as sheet 5 decodes them
    wire intr_cs_n = aen_brd | (a[9:5] != 5'b00001);

    sb3 dut (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(osc), .pclk(pclk), .clk88(clk88),
        .clk88_posedge(clk88_posedge), .clk88_negedge(clk88_negedge),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(~aen_brd), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq(irq), .np_npi(np_npi),
        .intr_cs_n(intr_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa0(a[0]),
        .a(a), .a_oe(a_oe), .ale(ale),
        .d_in(d_in), .d_out(d_out), .d_oe(d_oe),
        .iow_n(iow_n), .memw_n(memw_n), .ior_n(ior_n), .memr_n(memr_n)
    );

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Memory and I/O
    //
    logic [7:0] rom [0:65535];
    logic [7:0] ram [0:4095];

    always @(posedge core_clock) begin
        if (!memr_n)
            d_in <= (a[19:16] == 4'hF) ? rom[a[15:0]] : ram[a[11:0]];
        else if (!ior_n && a[15:0] == 16'h0061)
            d_in <= 8'h5C;
        else
            d_in <= 8'hEE;
    end

    // Writes take effect when the command ends, with the values just before
    logic        last_memw_n = 1, last_iow_n = 1, last_d_oe = 0;
    logic [19:0] last_a = 0;
    logic [7:0]  last_d = 0;

    int          io_count = 0;
    logic [23:0] io_writes [0:63];      // {port, data}
    logic [19:0] high_write = 0;        // Last memory write above 64 KB

    always @(posedge clock) begin
        last_memw_n <= memw_n;
        last_iow_n  <= iow_n;
        last_a      <= a;
        last_d      <= d_out;
        last_d_oe   <= d_oe;
        if (!last_memw_n && memw_n) begin
            check(last_d_oe, "data bus not driven at the end of a memory write");
            if (last_a[19:16] == 4'h0) ram[last_a[11:0]] <= last_d;
            else                       high_write <= last_a;
        end
        if (!last_iow_n && iow_n) begin
            check(last_d_oe, "data bus not driven at the end of an I/O write");
            if (io_count < 64) io_writes[io_count] <= {last_a[15:0], last_d};
            io_count <= io_count + 1;
        end
    end

    //
    // Counters and standing checks
    //
    int clk_count = 0, osc_count = 0, pclk_count = 0;
    int lock_count = 0, inta_count = 0, u2_drive_count = 0;
    int last_ale = -1, shortest_cycle = 1000;

    always @(posedge clk88)       clk_count++;
    always @(posedge osc)         osc_count++;
    always @(posedge pclk)        pclk_count++;
    always @(negedge lock_n)      lock_count++;
    always @(negedge dut.inta_n)  inta_count++;

    always @(posedge ale) begin
        if (last_ale >= 0 && clk_count - last_ale < shortest_cycle)
            shortest_cycle = clk_count - last_ale;
        last_ale = clk_count;
    end

    // The program sets buffered mode before anything reads the 8259A
    always @(posedge clock)
        if (!reset && !dut.u2_data_oe_n) begin
            u2_drive_count++;
            check(dut.u8_g_n, "U8 enabled while the 8259A drives AD7-AD0");
        end

    //
    // Sequence
    //
    task wait_io(input int count);
        int guard;
        guard = 0;
        while (io_count < count) begin
            @(posedge clock);
            guard = guard + 1;
            if (guard > 50000) begin
                $display("FAIL: TIMEOUT waiting for I/O write %0d", count);
                $display("RESULT: FAIL");
                $finish;
            end
        end
    endtask

    // A passing run ends well before 1 ms
    initial begin
        #1000000;
        $display("FAIL: TIMEOUT, the bus stopped");
        $display("RESULT: FAIL");
        $finish;
    end

    localparam int EXPECTED = 13;
    logic [23:0] expected [0:EXPECTED-1];
    int file, bytes, start_clk, start_osc, start_pclk, start, width, saved_ale;

    initial begin
        expected[0]  = 24'h0020_13;     // 8259A setup
        expected[1]  = 24'h0021_08;
        expected[2]  = 24'h0021_09;
        expected[3]  = 24'h0021_FE;
        expected[4]  = 24'h0080_FE;     // 8259A mask read back
        expected[5]  = 24'h0081_A5;     // RAM word read back
        expected[6]  = 24'h0081_5A;
        expected[7]  = 24'h0082_5C;     // port 61h
        expected[8]  = 24'h0084_33;     // IRQ0 handler
        expected[9]  = 24'h0020_20;
        expected[10] = 24'h0085_44;     // NMI handler
        expected[11] = 24'h0083_77;     // back in the main program
        expected[12] = 24'h3A5C_77;     // 16-bit port address

        file = $fopen("sb3_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb3_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end
        for (int i = 0; i < 4096; i++) ram[i] = 8'h00;

        // Reset, held by PWR GOOD
        #20000;
        check(reset, "RESET not active while PWR GOOD is low");
        check(ale === 1'b0 && memr_n === 1'b1, "bus active during reset");
        pwr_good  = 1;
        @(negedge reset);
        start_clk = clk_count; start_osc = osc_count; start_pclk = pclk_count;

        // Interrupts
        wait_io(8);
        check(inta_count == 0, "interrupt acknowledged before one was requested");
        irq[0] = 1;
        wait_io(9);
        irq[0] = 0;
        wait_io(10);
        check(inta_count == 2, "IRQ0 did not take two INTA cycles");
        nmi = 1;
        wait_io(11);
        nmi = 0;
        wait_io(EXPECTED);
        check(inta_count == 2, "NMI caused an INTA cycle");
        check(u2_drive_count > 0, "the 8259A never drove the bus");
        #30000;                         // The 5A3C7h write and the LOCK XCHG
        check(high_write == 20'h5A3C7, "wrong address for the write to 5A3C7h");
        check(lock_count == 2, "LOCK not seen once for INTA and once for XCHG");
        check(shortest_cycle == 4, "shortest bus cycle is not 4 clocks");

        // Wait states: hold one read for 10 clocks
        @(negedge memr_n);
        rdy_n_wait = 1;
        start = clk_count;
        while (clk_count - start < 10) begin
            @(posedge clock);
            check(!memr_n, "read ended during a wait");
        end
        rdy_n_wait = 0;
        @(posedge memr_n);
        width = clk_count - start;
        check(width <= 14, "read did not end after a wait");

        // AEN releases everything at once, even in the middle of a write. Sheet 4
        // never does this, but it shows what each of the two AEN lines controls.
        @(negedge memw_n);
        rdy_n_wait = 1;
        repeat (4) @(posedge clock);
        check(d_oe && a_oe, "write is not driving the bus");
        aen_brd = 1;
        repeat (2) @(posedge clock);
        check(!d_oe, "data bus not released by AEN");
        check(!a_oe, "address bus not released by AEN BRD");
        check(memw_n, "MEMW not released by AEN");
        aen_brd = 0;
        repeat (2) @(posedge clock);
        rdy_n_wait = 0;
        @(posedge memw_n);

        // DMA: sheet 4 stops the CPU, then takes the bus
        dma_wait_n = 0;
        #3000;
        aen_brd = 1;
        #100;
        saved_ale = last_ale;
        repeat (200) begin
            @(posedge clock);
            check(!a_oe && !d_oe, "address or data bus driven during DMA");
            check(iow_n && ior_n && memw_n && memr_n, "command line driven during DMA");
        end
        check(last_ale == saved_ale, "DMA WAIT did not stop the CPU");
        aen_brd = 0;
        #500;
        dma_wait_n = 1;
        start = clk_count;
        repeat (4) @(posedge memr_n);
        check(clk_count - start < 60, "CPU did not resume after DMA");
        check(last_ale > saved_ale, "no new bus cycle after DMA");

        // Clock ratios. One count either way is where the window happened to fall.
        clk_count  -= start_clk;
        osc_count  -= start_osc;
        pclk_count -= start_pclk;
        check(osc_count  - 3 * clk_count >= -3 && osc_count  - 3 * clk_count <= 3,
              "CLK is not OSC / 3");
        check(clk_count - 2 * pclk_count >= -2 && clk_count - 2 * pclk_count <= 2,
              "PCLK is not CLK / 2");

        // Everything the program reported
        check(io_count == EXPECTED, "wrong number of I/O writes");
        for (int i = 0; i < EXPECTED; i++)
            if (io_writes[i] !== expected[i]) begin
                errors++;
                $display("FAIL: I/O write %0d is %h, expected %h",
                         i, io_writes[i], expected[i]);
            end

        $display("%0d CPU clocks, %0d errors", clk_count, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
