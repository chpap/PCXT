// PS/2 keyboard converter with the real system board sheet 11.
//
// The bench is a PS/2 keyboard on one side. On the other it is the 8088: it resets
// the keyboard, answers IRQ1 and checks for stuck keys with the same port accesses as
// the BIOS (KBD_RESET, KB_INT and TST12 in Appendix A of the Technical Reference).
`timescale 1ns / 1ps

module ps2_xt_keyboard_tb;
    // 10 MHz in place of the board's 50 MHz, to simulate five times faster. All the
    // times in microseconds and milliseconds are the real ones.
    logic clock = 0;
    always #50 clock = ~clock;

    int errors = 0;
    task fail(input string what);
        errors++;
        if (errors < 30) $display("FAIL: %s (at %0d us)", what, $time / 1000);
    endtask

    // PCLK, about 2.5 MHz
    logic [1:0] pclk_count = 0;
    wire        pclk = pclk_count[1];
    always @(posedge clock) pclk_count <= pclk_count + 1'b1;

    logic       reset = 1;
    logic       cs_n = 1, ior_n = 1, iow_n = 1;
    logic [1:0] xa = 0;
    logic [7:0] xd = 0;
    wire  [7:0] xd_out;
    wire        irq1, clk_in, clk_low, data_in, data_low;
    logic       ps2_clk = 1, ps2_data = 1;

    ps2_xt_keyboard #(.CLOCKS_PER_US(10)) dut (
        .clock(clock), .reset(reset), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .kbd_clk_in(clk_in), .kbd_clk_low(clk_low),
        .kbd_data_in(data_in), .kbd_data_low(data_low)
    );

    sb11 u_sb11 (
        .clock(clock), .pclk(pclk), .reset(reset), .reset_drv_n(~reset),
        .ppi_cs_n(cs_n), .xior_n(ior_n), .xiow_n(iow_n), .xa(xa),
        .xd_in(xd), .xd_out(xd_out), .xd_oe(),
        .pck(1'b0), .io_ch_ck(1'b0), .t_c_2_out(1'b0), .cass_data_in(1'b0),
        .tim_2_gate_spk(), .spkr_data(), .motor_off(), .enb_ram_pck_n(), .enable_io_ck_n(),
        .irq1(irq1), .np_instl_sw(), .sw1(8'h00), .sw2(8'h00),
        .kbd_clk_in(clk_in), .kbd_clk_low(clk_low),
        .kbd_data_in(data_in), .kbd_data_low(data_low), .kbd_reset_n()
    );

    // The clock must be low long enough for any PC, with the data steady around it
    realtime    fell = 0, changed = 0;
    always @(data_in) begin
        changed = $realtime;
        if (!reset && !clk_in) fail("data changes while the clock is low");
    end
    always @(negedge clk_in) begin
        fell = $realtime;
        if ($realtime - changed < 5_000) fail("data is too late for the clock");
    end
    always @(posedge clk_in)
        if (!reset && !clk_low && $realtime - fell < 25_000) fail("short clock pulse");

    //
    // The 8088's side
    //
    task out(input logic [1:0] port, input logic [7:0] value);
        @(posedge clock) begin xa <= port; xd <= value; cs_n <= 0; end
        repeat (2)  @(posedge clock);
        iow_n <= 0;
        repeat (5)  @(posedge clock);
        iow_n <= 1;
        repeat (2)  @(posedge clock);
        cs_n <= 1;
        repeat (8)  @(posedge clock);
    endtask

    task in(input logic [1:0] port, output logic [7:0] value);
        @(posedge clock) begin xa <= port; cs_n <= 0; end
        repeat (2)  @(posedge clock);
        ior_n <= 0;
        repeat (5)  @(posedge clock);
        value = xd_out;
        ior_n <= 1;
        repeat (2)  @(posedge clock);
        cs_n <= 1;
        repeat (8)  @(posedge clock);
    endtask

    logic       interrupts_on = 0;
    logic       in_service = 0;
    logic [7:0] codes [$];
    logic [7:0] NOTHING [$];

    // KB_INT
    initial forever begin
        logic [7:0] value;
        @(posedge clock);
        if (irq1 && interrupts_on) begin
            in_service = 1;
            #20_000;
            in(0, value);
            codes.push_back(value);
            out(1, 8'hCC);
            out(1, 8'h4C);
            in_service = 0;
        end
    end

    // Wait until no code has come for 5 ms, then compare
    task expect_codes(input logic [7:0] want [$], input string what);
        int count = -1;
        while (count != codes.size()) begin
            count = codes.size();
            #5_000_000;
        end
        if (codes != want) begin
            fail(what);
            $display("      expected %p", want);
            $display("      got      %p", codes);
        end
        codes = {};
    endtask

    // KBD_RESET. Fails, as error 301 does, if AAh does not come.
    task bios_reset(input string what);
        logic [7:0] value;
        int         waited = 0;
        interrupts_on = 0;
        wait (!in_service);
        out(1, 8'h0C);
        #20_000_000;
        out(1, 8'hCC);
        out(1, 8'h4C);
        while (!irq1 && waited < 200_000) begin
            #1_000;
            waited++;
        end
        in(0, value);
        if (!irq1 || value != 8'hAA) begin
            fail({what, ": no self-test reply"});
            $display("      IRQ1 %b, port 60h %h", irq1, value);
        end
        out(1, 8'hCC);
    endtask

    // TST12's check for stuck keys, right after KBD_RESET
    // The BIOS waits about 230 ms before it looks
    task bios_stuck_key(input string what, input int wait_ms = 30);
        logic [7:0] value;
        out(1, 8'h4D);
        out(1, 8'hCC);
        out(1, 8'h4C);
        repeat (wait_ms) #1_000_000;
        in(0, value);
        if (value != 0 || irq1) begin
            fail({what, ": the BIOS would see a stuck key"});
            $display("      port 60h %h", value);
        end
    endtask

    //
    // The PS/2 side, at 25 kHz
    //
    task ps2_bit(input logic value);
        ps2_data = value;
        #10_000 ps2_clk = 0;
        #20_000 ps2_clk = 1;
        #10_000;
    endtask

    task ps2(input logic [7:0] value);
        ps2_bit(0);
        for (int i = 0; i < 8; i++) ps2_bit(value[i]);
        ps2_bit(~^value);
        ps2_bit(1);
        #20_000;
    endtask

    task press(input logic [7:0] code);
        ps2(code);
    endtask

    task release_key(input logic [7:0] code);
        ps2(8'hF0);
        ps2(code);
    endtask

    // Set 2 code of each PC key, 01h to 53h
    localparam logic [7:0] SET2 [1:83] = '{
        8'h76, 8'h16, 8'h1E, 8'h26, 8'h25, 8'h2E, 8'h36, 8'h3D, 8'h3E, 8'h46, 8'h45, 8'h4E,
        8'h55, 8'h66, 8'h0D,
        8'h15, 8'h1D, 8'h24, 8'h2D, 8'h2C, 8'h35, 8'h3C, 8'h43, 8'h44, 8'h4D, 8'h54, 8'h5B,
        8'h5A, 8'h14,
        8'h1C, 8'h1B, 8'h23, 8'h2B, 8'h34, 8'h33, 8'h3B, 8'h42, 8'h4B, 8'h4C, 8'h52, 8'h0E,
        8'h12, 8'h5D,
        8'h1A, 8'h22, 8'h21, 8'h2A, 8'h32, 8'h31, 8'h3A, 8'h41, 8'h49, 8'h4A, 8'h59, 8'h7C,
        8'h11, 8'h29, 8'h58,
        8'h05, 8'h06, 8'h04, 8'h0C, 8'h03, 8'h0B, 8'h83, 8'h0A, 8'h01, 8'h09, 8'h77, 8'h7E,
        8'h6C, 8'h75, 8'h7D, 8'h7B, 8'h6B, 8'h73, 8'h74, 8'h79, 8'h69, 8'h72, 8'h7A, 8'h70,
        8'h71};

    // Keys that follow E0h, and the PC key each should give
    localparam logic [15:0] EXTENDED [16] = '{
        16'h1138, 16'h141D, 16'h4A35, 16'h5A1C, 16'h694F, 16'h6B4B, 16'h6C47, 16'h7052,
        16'h7153, 16'h7250, 16'h744D, 16'h7548, 16'h7A51, 16'h7C37, 16'h7D49, 16'h7E46};

    // Which bytes the tables above do not have
    function automatic logic known(input logic [7:0] code, input logic extended);
        if (extended) begin
            foreach (EXTENDED[i]) if (EXTENDED[i][15:8] == code) return 1;
        end
        else
            foreach (SET2[i]) if (SET2[i] == code) return 1;
        return code == 8'hE0 || code == 8'hE1 || code == 8'hF0 || code == 8'h61;
    endfunction

    logic [7:0] want [$];
    logic [7:0] value;

    initial begin
        repeat (20) @(posedge clock);
        reset <= 0;

        // Power-on: the BIOS programs the 8255 well before it looks at the keyboard
        #1_000_000;
        out(3, 8'h99);
        out(1, 8'hFC);
        #30_000_000;
        bios_reset("power-on");
        bios_reset("second reset");             // TST12 resets it again
        bios_stuck_key("no key down");
        interrupts_on = 1;
        expect_codes(NOTHING, "a code out of nowhere");

        // Every key of the 83, pressed and released
        want = {};
        for (int i = 1; i <= 83; i++) begin
            press(SET2[i]);
            release_key(SET2[i]);
            #2_000_000;                         // slower than the PC takes them
            want.push_back(8'(i));
            want.push_back(8'(i) | 8'h80);
        end
        expect_codes(want, "the 83 keys");

        want = {};
        foreach (EXTENDED[i]) begin
            ps2(8'hE0); press(EXTENDED[i][15:8]);
            ps2(8'hE0); release_key(EXTENDED[i][15:8]);
            #2_000_000;
            want.push_back(EXTENDED[i][7:0]);
            want.push_back(EXTENDED[i][7:0] | 8'h80);
        end
        expect_codes(want, "keys with E0");

        press(8'h61);
        release_key(8'h61);
        expect_codes({8'h2B, 8'hAB}, "the key by the left Shift");

        // Everything else is silent
        for (int i = 0; i < 256; i++) begin
            if (!known(8'(i), 0)) begin press(8'(i)); release_key(8'(i)); end
            if (!known(8'(i), 1)) begin
                ps2(8'hE0); press(8'(i));
                ps2(8'hE0); release_key(8'(i));
            end
        end
        expect_codes(NOTHING, "keys that the PC does not have");

        // Pause is Ctrl + Num Lock
        ps2(8'hE1); ps2(8'h14); ps2(8'h77);
        ps2(8'hE1); ps2(8'hF0); ps2(8'h14); ps2(8'hF0); ps2(8'h77);
        expect_codes({8'h1D, 8'h45, 8'h9D, 8'hC5}, "Pause");

        // Repeats, with Shift down
        press(8'h12);
        repeat (5) begin press(8'h1C); #10_000_000; end
        release_key(8'h1C);
        release_key(8'h12);
        expect_codes({8'h2A, 8'h1E, 8'h1E, 8'h1E, 8'h1E, 8'h1E, 8'h9E, 8'hAA}, "repeats");

        // Line noise: a glitch on the clock, a bad parity bit, a frame cut short
        ps2_data = 0;
        #5_000 ps2_clk = 0;
        #1_000 ps2_clk = 1;
        #5_000 ps2_data = 1;
        press(8'h15);
        ps2_bit(0);
        for (int i = 0; i < 8; i++) ps2_bit(1'(8'h1D >> i));
        ps2_bit(^8'h1D);
        ps2_bit(1);
        #100_000;
        release_key(8'h15);
        repeat (4) ps2_bit(0);
        ps2_data = 1;
        #3_000_000;
        press(8'h24);
        release_key(8'h24);
        expect_codes({8'h10, 8'h90, 8'h12, 8'h92}, "noise on the PS/2 lines");

        // The PC does not answer for a while. The first code waits in sheet 11, 20 in
        // the buffer, and then comes the overrun code.
        interrupts_on = 0;
        want = {};
        for (int i = 1; i <= 25; i++) begin
            press(SET2[i]);
            if (i <= 21) want.push_back(8'(i));
        end
        want.push_back(8'hFF);
        interrupts_on = 1;
        #10_000_000;                            // some room again
        release_key(SET2[1]);
        want.push_back(8'h81);
        expect_codes(want, "a full buffer");
        for (int i = 2; i <= 25; i++) begin release_key(SET2[i]); #1_000_000; end
        #5_000_000;
        codes = {};

        // The PC stops the clock in the middle of a code, at every bit
        for (int i = 1; i <= 9; i++) begin
            fork
                press(8'h1C);
                begin
                    repeat (i) @(negedge clk_in);
                    #3_000;
                    if (i < 9) begin
                        interrupts_on = 0;
                        out(1, 8'h8C);
                        out(1, 8'h0C);
                        #2_000_000;
                        out(1, 8'h4C);
                        interrupts_on = 1;
                    end
                end
            join
            #10_000_000;
            release_key(8'h1C);
            expect_codes({8'h1E, 8'h9E}, $sformatf("clock stopped after bit %0d", i));
        end

        // Ctrl + Alt + Del: the BIOS resets the keyboard while the keys are down. They
        // repeat, and are let go while it looks for stuck keys.
        press(8'h14); press(8'h11); press(8'h71);
        expect_codes({8'h1D, 8'h38, 8'h53}, "Ctrl + Alt + Del");
        fork
            begin
                bios_reset("after Ctrl + Alt + Del");
                bios_stuck_key("after Ctrl + Alt + Del", 230);
            end
            begin
                repeat (12) #10_000_000 press(8'h71);
                release_key(8'h71);
                release_key(8'h11);
                release_key(8'h14);
            end
        join
        interrupts_on = 1;
        press(8'h14); release_key(8'h14);
        press(8'h71); release_key(8'h71);
        expect_codes({8'h1D, 8'h9D, 8'h53, 8'hD3}, "keys after a restart");

        // Codes waiting in the buffer do not survive a reset
        interrupts_on = 0;
        press(8'h1C); press(8'h1B); press(8'h23);
        release_key(8'h1C); release_key(8'h1B); release_key(8'h23);
        bios_reset("with a full buffer");
        bios_stuck_key("with a full buffer");
        interrupts_on = 1;
        expect_codes(NOTHING, "codes from before the reset");

        // Unplugged with a key down, and plugged in again
        press(8'h1C);
        ps2(8'hAA);
        press(8'h1B); release_key(8'h1B);
        expect_codes({8'h1E, 8'h1F, 8'h9F}, "plugging the keyboard in");

        $display("%0d errors", errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
