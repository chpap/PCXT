// System board sheet 11 with sheets 3 and 5 and a real 8088 program (sb11_test.S).
//
// The program uses the 8255 as the BIOS does and reports over I/O ports. The
// testbench stands in for the switches, the status lines, the RAM and a keyboard.
`timescale 1ns / 1ps

module sb11_tb;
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

    wire        pclk, reset, iow_n, memw_n, ior_n, memr_n, intr_cs_n, ppi_cs_n;
    wire [19:0] a;
    wire [7:0]  d_out, xd_out;
    wire        xd_oe, irq1, np_instl_sw;
    wire        tim_2_gate_spk, spkr_data, motor_off, enb_ram_pck_n, enable_io_ck_n;
    wire        kbd_clk_low, kbd_data_low, kbd_reset_n;

    logic [8:1] sw1 = 0, sw2 = 0;
    logic [3:0] status = 0;         // PCK, I/O CH CK, T/C 2 OUT, CASS DATA IN
    logic       kbd_clk = 1, kbd_data = 1;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(pclk), .clk88(), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(1'b1), .rdy_n_wait(1'b0),
        .aen_brd(1'b0), .aen_n(1'b1), .s_n(), .lock_n(),
        .nmi(1'b0), .irq({6'b0, irq1, 1'b0}), .np_npi(),
        .intr_cs_n(intr_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa0(a[0]),
        .a(a), .a_oe(), .ale(),
        .d_in(d_in), .d_out(d_out), .d_oe(),
        .iow_n(iow_n), .memw_n(memw_n), .ior_n(ior_n), .memr_n(memr_n)
    );

    sb5 u_sb5 (
        .clock(clock), .xa(a[9:5]), .aen_n(1'b1), .xiow_n(iow_n),
        .dma_cs_n(), .intr_cs_n(intr_cs_n), .tc_cs_n(), .ppi_cs_n(ppi_cs_n),
        .wrt_nmi_reg_n(), .wrt_dma_pg_reg_n(),
        .a(a[19:13]), .xmemr_n(memr_n), .xmemw_n(memw_n),
        .reset_drv_n(~reset), .rom_addr_sel_n(), .ram_addr_sel_n(), .cs_n(),
        .dack0(1'b0), .dack0_brd_n(1'b1), .ras_n(), .cas_n(), .addr_sel()
    );

    sb11 dut (
        .clock(clock), .pclk(pclk), .reset(reset), .reset_drv_n(~reset),
        .ppi_cs_n(ppi_cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa(a[1:0]),
        .xd_in(d_out), .xd_out(xd_out), .xd_oe(xd_oe),
        .pck(status[3]), .io_ch_ck(status[2]), .t_c_2_out(status[1]), .cass_data_in(status[0]),
        .tim_2_gate_spk(tim_2_gate_spk), .spkr_data(spkr_data), .motor_off(motor_off),
        .enb_ram_pck_n(enb_ram_pck_n), .enable_io_ck_n(enable_io_ck_n),
        .irq1(irq1), .np_instl_sw(np_instl_sw), .sw1(sw1), .sw2(sw2),
        .kbd_clk_in(kbd_clk), .kbd_clk_low(kbd_clk_low),
        .kbd_data_in(kbd_data), .kbd_data_low(kbd_data_low), .kbd_reset_n(kbd_reset_n)
    );

    logic [7:0] rom [0:65535];
    logic [7:0] ram [0:1023];

    always_comb begin
        d_in = 8'hFF;
        if (xd_oe)                          d_in = xd_out;
        else if (!memr_n && a >= 20'hF0000) d_in = rom[a[15:0]];
        else if (!memr_n && a < 20'h00400)  d_in = ram[a[9:0]];
    end

    typedef struct packed {
        logic [15:0] port;
        logic [7:0]  data;
    } io_write_t;

    io_write_t  reports [$];
    io_write_t  expected [$];
    logic       last_iow_n = 1, last_memw_n = 1;
    logic [19:0] last_a = 0;
    logic [7:0] last_d = 0;
    logic [7:0] port_61 = 8'hFF;        // port B as the program set it
    logic       keyboard_on = 0;
    int         settings = 0;

    // What port C's low half should read. Each switch joins two points: find what is
    // connected to a pin that pulls low.
    function automatic logic [3:0] sense(input logic [8:1] sw, input logic pb2);
        logic common, five;
        logic [3:0] pin;
        common = pb2;
        five   = !pb2;
        pin    = 0;
        repeat (4) begin
            for (int i = 0; i < 4; i++)
                if (sw[i + 1] && (common || pin[i])) {common, pin[i]} = 2'b11;
            if (sw[5] && (five || pin[0])) {five, pin[0]} = 2'b11;
        end
        return ~pin;
    endfunction

    always @(posedge clock) begin
        last_iow_n  <= iow_n;
        last_memw_n <= memw_n;
        last_a      <= a;
        last_d      <= d_out;
        if (!last_iow_n && iow_n) begin
            if (last_a[15:0] == 16'h0061) port_61 <= last_d;
            if (last_a[15:0] == 16'h0063) port_61 <= 8'h00;     // programming clears it
            if (last_a[15:0] == 16'h0089) keyboard_on <= 1;
            else if (last_a[15:0] == 16'h0088) begin
                logic [8:1] s1, s2;
                logic [3:0] st;
                s1 = 8'($urandom);
                s2 = 8'(settings);              // every setting of switches 1 to 5
                st = 4'($urandom);
                settings++;
                sw1 <= s1;
                sw2 <= s2;
                status <= st;
                expected.push_back({16'h0082, ~s1});
                expected.push_back({16'h0082, st, sense(s2, 1'b1)});
                expected.push_back({16'h0082, st, sense(s2, 1'b0)});
            end
            else if (last_a[15:4] == 12'h008) reports.push_back({last_a[15:0], last_d});
        end
        if (!last_memw_n && memw_n && last_a < 20'h00400) ram[last_a[9:0]] <= last_d;
        check(!xd_oe || (!ior_n && a[9:2] == 8'h18 && a[1:0] != 3),
              "sheet 11 drives XD when it is not being read");
    end

    // The control outputs follow port 61h, a few clocks after the write
    int settled = 0;
    always @(negedge clock) begin
        settled <= (!iow_n || reset) ? 0 : settled + 1;
        if (settled > 5) begin
            check({enable_io_ck_n, enb_ram_pck_n, motor_off} === port_61[5:3] &&
                  {spkr_data, tim_2_gate_spk} === port_61[1:0], "control outputs");
            check(kbd_clk_low === ~port_61[6], "keyboard clock hold");
            check(np_instl_sw === ~sw1[2], "coprocessor switch");
        end
        check(kbd_reset_n === ~reset, "keyboard reset");
        if (!reset) check(kbd_data_low === irq1, "KBD DATA is not held low exactly while IRQ1 is on");
    end

    //
    // Keyboard: a start bit and eight data bits, each valid while the clock is low.
    // It waits while the board holds the data line low.
    //
    localparam logic [7:0] CODES [8] = '{8'hAA, 8'h01, 8'h80, 8'h1E, 8'h9E, 8'hFF, 8'h00, 8'h55};
    int irqs = 0;

    always @(posedge irq1) irqs++;

    task send(input logic [7:0] code);
        logic [8:0] frame;
        frame = {code, 1'b1};
        for (int i = 0; i < 9; i++) begin
            check(!irq1, "interrupt before the last bit");
            @(posedge clock) kbd_data <= frame[i];
            #5_000 @(posedge clock) kbd_clk <= 0;
            #30_000 @(posedge clock) kbd_clk <= 1;
            #5_000;
        end
        @(posedge clock) kbd_data <= 1;
        #10_000;
    endtask

    initial begin
        wait (keyboard_on);
        for (int i = 0; i < 8; i++) begin
            while (kbd_data_low || kbd_clk_low) @(posedge clock);
            send(CODES[i]);
            check(irqs == i + 1, "one interrupt for each scan code");
        end
    end

    int file, bytes, guard;

    initial begin
        file = $fopen("sb11_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb11_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end

        expected.push_back({16'h0080, 8'hFF});              // Port B
        expected.push_back({16'h0080, 8'h00});
        expected.push_back({16'h0080, 8'h5A});
        expected.push_back({16'h0081, 8'hFF});              // Port 63h
        // Port 88h adds the switch and status readings here

        pwr_good = 1;
        guard = 0;
        while ((reports.size() == 0 || reports[$].port != 16'h0084) && guard < 1_000_000) begin
            @(negedge clock);
            guard++;
        end
        repeat (3000) @(negedge clock);

        expected.push_back({16'h0083, 8'h00});              // Shift register
        expected.push_back({16'h0083, 8'h80});
        foreach (CODES[i]) expected.push_back({16'h0085, CODES[i]});
        expected.push_back({16'h0084, 8'hED});

        check(settings == 32, "not all switch settings were tried");
        check(irqs == 8, "wrong number of keyboard interrupts");
        check(reports.size() == expected.size(), "the program did not finish");
        foreach (reports[i])
            if (i < expected.size() && reports[i] !== expected[i]) begin
                errors++;
                $display("FAIL: report %0d is port %h data %h, expected %h %h", i,
                         reports[i].port, reports[i].data, expected[i].port, expected[i].data);
            end

        $display("%0d reports, %0d switch settings, %0d scan codes, %0d errors",
                 reports.size(), settings, irqs, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
