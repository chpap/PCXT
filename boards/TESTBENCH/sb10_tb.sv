// System board sheet 10 with sheets 3 and 5 and a real 8088 program (sb10_test.S).
//
// The program uses the timer as the BIOS does and reports over I/O ports. The
// testbench stands in for the PPI (port 61h), the DMA controller and the RAM, and
// measures the timer outputs in periods of the 1.19318 MHz timer clock.
`timescale 1ns / 1ps

module sb10_tb;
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

    logic       pwr_good = 0;
    logic [7:0] d_in;

    wire        pclk, reset, iow_n, memw_n, ior_n, memr_n, intr_cs_n, tc_cs_n;
    wire [19:0] a;
    wire [7:0]  d_out, cs_n, xd_out;
    wire        xd_oe, irq0, t_c_2_out, drq0, cass_data_in;
    wire        speaker, cassette_data_out, cassette_motor_on;

    logic [7:0] port_61 = 8'h00;
    logic       dack0_brd_n = 1;
    logic       tape = 0;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(pclk), .clk88(), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(1'b1), .rdy_n_wait(1'b0),
        .aen_brd(1'b0), .aen_n(1'b1), .s_n(), .lock_n(),
        .nmi(1'b0), .irq({7'b0, irq0}), .np_npi(),
        .intr_cs_n(intr_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa0(a[0]),
        .a(a), .a_oe(), .ale(),
        .d_in(d_in), .d_out(d_out), .d_oe(),
        .iow_n(iow_n), .memw_n(memw_n), .ior_n(ior_n), .memr_n(memr_n)
    );

    sb5 u_sb5 (
        .clock(clock), .xa(a[9:5]), .aen_n(1'b1), .xiow_n(iow_n),
        .dma_cs_n(), .intr_cs_n(intr_cs_n), .tc_cs_n(tc_cs_n), .ppi_cs_n(),
        .wrt_nmi_reg_n(), .wrt_dma_pg_reg_n(),
        .a(a[19:13]), .xmemr_n(memr_n), .xmemw_n(memw_n),
        .reset_drv_n(~reset), .rom_addr_sel_n(), .ram_addr_sel_n(), .cs_n(cs_n),
        .dack0(1'b0), .dack0_brd_n(1'b1), .ras_n(), .cas_n(), .addr_sel()
    );

    sb10 dut (
        .clock(clock), .pclk(pclk), .reset_drv_n(~reset),
        .tc_cs_n(tc_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa(a[1:0]),
        .xd_in(d_out), .xd_out(xd_out), .xd_oe(xd_oe),
        .irq0(irq0), .t_c_2_out(t_c_2_out),
        .dack0_brd_n(dack0_brd_n), .drq0(drq0),
        .tim_2_gate_spk(port_61[0]), .spkr_data(port_61[1]), .motor_off(port_61[3]),
        .cass_data_in(cass_data_in), .speaker(speaker),
        .cassette_data_in(tape), .cassette_data_out(cassette_data_out),
        .cassette_motor_on(cassette_motor_on)
    );

    logic [7:0] rom [0:65535];
    logic [7:0] ram [0:1023];

    always_comb begin
        d_in = 8'hFF;
        if (xd_oe)                         d_in = xd_out;
        else if (!memr_n && a >= 20'hF0000) d_in = rom[a[15:0]];
        else if (!memr_n && a < 20'h00400)  d_in = ram[a[9:0]];
    end

    //
    // I/O writes, port 61h and the RAM. All act when the command ends.
    //
    typedef struct packed {
        logic [15:0] port;
        logic [7:0]  data;
    } io_write_t;

    io_write_t  reports [$];
    io_write_t  expected [$];
    logic       last_iow_n = 1, last_memw_n = 1;
    logic [19:0] last_a = 0;
    logic [7:0] last_d = 0;

    always @(posedge clock) begin
        last_iow_n  <= iow_n;
        last_memw_n <= memw_n;
        last_a      <= a;
        last_d      <= d_out;
        if (!last_iow_n && iow_n) begin
            if (last_a[15:4] == 12'h008) reports.push_back({last_a[15:0], last_d});
            if (last_a[15:0] == 16'h0061) port_61 <= last_d;
        end
        if (!last_memw_n && memw_n && last_a < 20'h00400) ram[last_a[9:0]] <= last_d;
        check(!xd_oe || (!ior_n && a[9:2] == 8'h10 && a[1:0] != 3),
              "sheet 10 drives XD when it is not being read");
    end

    //
    // The outputs that are plain gates, checked all the time, and a tape signal
    //
    always #7_770 tape = ~tape;

    always @(negedge clock) if (!reset) begin
        check(speaker === (port_61[1] & t_c_2_out), "speaker");
        check(cassette_data_out === ~t_c_2_out, "cassette data out");
        check(cassette_motor_on === ~port_61[3], "cassette motor");
        check(cass_data_in === (port_61[3] ? ~t_c_2_out : tape), "cassette data in");
    end

    //
    // Rates. PCLK is 14.31818 MHz / 6, so the timer clock is 838.1 ns.
    //
    localparam real TICK = 12_000.0 / 14.31818;

    function automatic logic near(input realtime t, input real ticks);
        real difference = t / TICK - ticks;
        return difference > -0.1 && difference < 0.1;
    endfunction

    // DRQ0: acknowledged 1 us later, as the 8237A does. It must fall at once.
    realtime    drq_at = 0;
    int         refreshes = 0;

    always @(posedge drq0) begin
        // The first ones come from the counter test at the start of the program
        if (dut.u34_8253.u_KF8253_Counter_1.count_preset[7:0] == 18 && drq_at != 0) begin
            refreshes++;
            if (refreshes > 2)
                check(near($realtime - drq_at, 18), "refresh requests are not 18 timer clocks apart");
        end
        drq_at = $realtime;
        #1000 @(posedge clock) #1 dack0_brd_n = 0;
        repeat (2) @(posedge clock);
        #1 check(!drq0, "DACK0 does not clear DRQ0");
        #500 @(posedge clock) #1 dack0_brd_n = 1;
    end

    // Counter 2: 20 clocks high and 20 low while the gate is on
    realtime    out2_at = 0, gate_at = 0;
    int         half_waves = 0;

    always @(posedge port_61[0]) gate_at = $realtime;

    always @(t_c_2_out) begin
        if (port_61[0] && out2_at > gate_at && gate_at != 0) begin
            half_waves++;
            check(near($realtime - out2_at, 20), "counter 2 half wave is not 20 timer clocks");
        end
        out2_at = $realtime;
    end

    // Counter 0: 300 clocks from one interrupt request to the next
    realtime    irq_at = 0;
    int         irqs = 0;

    always @(posedge irq0) if (!reset) begin
        irqs++;
        if (irqs > 2)
            check(near($realtime - irq_at, 300), "IRQ0 is not every 300 timer clocks");
        irq_at = $realtime;
    end

    int file, bytes, guard;

    initial begin
        file = $fopen("sb10_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb10_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end

        expected.push_back({16'h0080, 8'hFF});              // Counter 1 test
        expected.push_back({16'h0080, 8'h00});
        expected.push_back({16'h0081, 8'h00});              // Counter 2 gated off
        expected.push_back({16'h0081, 8'h00});
        expected.push_back({16'h0082, 8'hFF});              // Port 43h
        for (int i = 1; i < 6; i++)                         // Timer interrupts
            expected.push_back({16'h0085, 8'(i)});
        expected.push_back({16'h0083, 8'h05});
        expected.push_back({16'h0084, 8'hED});

        pwr_good = 1;
        guard = 0;
        while (reports.size() < expected.size() && guard < 1_000_000) begin
            @(negedge clock);
            guard++;
        end
        check(reports.size() == expected.size(), "the program did not finish");
        foreach (reports[i])
            if (i < expected.size() && reports[i] !== expected[i]) begin
                errors++;
                $display("FAIL: report %0d is port %h data %h, expected %h %h", i,
                         reports[i].port, reports[i].data, expected[i].port, expected[i].data);
            end
        check(refreshes > 50, "too few refresh requests");
        check(half_waves > 20, "too few waves from counter 2");
        check(irqs >= 5, "too few timer interrupts");

        $display("%0d reports, %0d refresh requests, %0d half waves, %0d timer interrupts, %0d errors",
                 reports.size(), refreshes, half_waves, irqs, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
