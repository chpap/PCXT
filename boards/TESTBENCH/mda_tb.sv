//
// mda regression: the monochrome display and printer adapter on its own, driven by
// bus cycles like those of the 8088 at 4.77 MHz.
//
//   bash run_mda_tb.sh
//
// The picture is checked dot by dot, against a model that draws the screen from the
// same characters and attributes. It is checked for every frame from the moment the
// video is switched on, over a whole blink period.
//
//   +blink       does the blink period and nothing else. Without it, everything but
//                that is done, so two runs side by side take half the time
//   +frame=FILE  writes the last checked frame as a PGM image
//

`timescale 1ns/1ps

module mda_tb;

    parameter   FONT = "mda_font.mem";

    logic           clock = 1'b0;
    always #10 clock = ~clock;

    integer         errors = 0;

    task automatic check(input logic [31:0] actual, input logic [31:0] expected, input string what);
        if (actual !== expected) begin
            errors++;
            if (errors <= 20)
                $display("FAIL: %s - expected %h, got %h", what, expected, actual);
        end
    endtask


    //
    // The card
    //
    logic   [19:0]  a = '1;
    logic   [7:0]   d_in = 8'hFF;
    logic           aen = 1'b0;
    logic           ior_n = 1'b1;
    logic           iow_n = 1'b1;
    logic           memr_n = 1'b1;
    logic           memw_n = 1'b1;
    logic           clk = 1'b0;
    logic           reset_drv = 1'b1;
    logic           lpen_input = 1'b0;
    logic           lpen_sw = 1'b0;
    logic           ack_n = 1'b1;
    logic           busy = 1'b0;
    logic           pe = 1'b0;
    logic           slct = 1'b0;
    logic           error_n = 1'b1;
    wire    [7:0]   d_out, data;
    wire            d_oe, io_ch_rdy, irq7, irq7_oe;
    wire            red, green, blue, high_light, video, horiz_drive, vert_drive_n, dotclk;
    wire            strobe_n, auto_fd_xt_n, init_n, slct_in_n;

    mda #(.U33_FILE(FONT)) dut (.*);

    logic   [7:0]   font [0:8191];
    initial $readmemh(FONT, font);


    //
    // Bus cycles. CLK is 2 clocks high and 8 low, or 3 high now and then, close to
    // the 4.77 MHz of the 8284A
    //
    integer clk_count = 0;
    always @(posedge clock) begin
        clk_count <= (clk_count == 20) ? 0 : clk_count + 1;
        clk       <= (clk_count inside {0, 1, 2, 10, 11, 12});
    end

    // The bus changes on the falling edges of clock, so nothing races with the card
    task automatic clk_falls;
        while (~clk) @(negedge clock);
        while (clk)  @(negedge clock);
    endtask

    integer wait_states;

    // Returns after T4. A cycle that gets no READY for 100 CLKs is given up
    task automatic bus_cycle(input logic memory, input logic write, input logic [19:0] address,
                             input logic [7:0] write_data, output logic [7:0] read_data);
        clk_falls();                                    // T1
        a = address;
        clk_falls();                                    // T2
        if (write)
            d_in = write_data;
        {ior_n, iow_n, memr_n, memw_n} = ~(4'b1000 >> {memory, write});
        clk_falls();                                    // T3
        // The system board adds one wait state to I/O
        if (~memory)
            clk_falls();
        wait_states = 0;
        while (~io_ch_rdy && wait_states < 100) begin
            clk_falls();
            wait_states++;
        end
        clk_falls();                                    // T4
        read_data = d_oe ? d_out : 8'hFF;
        if (~write)
            check(d_oe, wait_states < 100 ? 1'b1 : d_oe, $sformatf("card drives a read of %h", address));
        {ior_n, iow_n, memr_n, memw_n} = 4'b1111;
        @(negedge clock);
        d_in = 8'hFF;
        @(negedge clock);
        a = '1;
    endtask

    logic   [7:0]   ignored;

    task automatic outb(input logic [15:0] port, input logic [7:0] value);
        bus_cycle(1'b0, 1'b1, {4'h0, port}, value, ignored);
    endtask

    task automatic inb(input logic [15:0] port, output logic [7:0] value);
        bus_cycle(1'b0, 1'b0, {4'h0, port}, 8'h00, value);
    endtask

    task automatic poke(input logic [19:0] address, input logic [7:0] value);
        bus_cycle(1'b1, 1'b1, address, value, ignored);
    endtask

    task automatic peek(input logic [19:0] address, output logic [7:0] value);
        bus_cycle(1'b1, 1'b0, address, 8'h00, value);
    endtask

    task automatic expect_in(input logic [15:0] port, input logic [7:0] expected, input string what);
        logic [7:0] value;
        inb(port, value);
        check(value, expected, what);
    endtask

    // The BIOS values for the monochrome adapter, from its VIDEO_PARMS table
    logic   [7:0]   crtc_values [0:15] = '{8'h61, 8'h50, 8'h52, 8'h0F, 8'h19, 8'h06, 8'h19, 8'h19,
                                           8'h02, 8'h0D, 8'h0B, 8'h0C, 8'h00, 8'h00, 8'h00, 8'h00};

    task automatic crtc(input logic [7:0] index, input logic [7:0] value);
        outb(16'h3B4, index);
        outb(16'h3B5, value);
    endtask


    //
    // What the screen should show
    //
    localparam int  COLUMNS = 80;
    localparam int  ROWS    = 25;
    localparam int  DOTS    = 98 * 9;                   // Per line, with blanking
    localparam int  LINES   = 26 * 14 + 6;

    logic   [7:0]   vram [0:4095];
    integer         start_address = 0;
    integer         cursor_address = 0;
    logic           blink_enabled = 1'b1;
    logic           video_enabled = 1'b1;

    // The two outputs for one dot, {high_light, video}
    function automatic logic [1:0] model(input int x, input int y, input int frames);
        automatic int          line    = y % 14;
        automatic int          dot     = x % 9;
        automatic int          address = ((y / 14) * COLUMNS + x / 9 + start_address) % 2048;
        automatic logic [7:0]  code    = vram[address * 2];
        automatic logic [7:0]  attr    = video_enabled ? vram[address * 2 + 1] : 8'h00;
        automatic logic [7:0]  bits    = font[(line >= 8 ? 2048 : 0) + code * 8 + line % 8];
        automatic logic        on_cursor = (address == cursor_address) && (line == 11 || line == 12);
        automatic logic        lit;

        // The ninth dot repeats the eighth in C0 to DF
        lit = (dot < 8) ? bits[7 - dot] : (code[7:5] == 3'b110 && bits[0]);
        if (attr[2:0] == 3'd1 && line == 12)
            lit = 1'b1;
        if (attr[2:0] == 3'd0 && attr[6:4] == 3'd0)
            lit = 1'b0;
        // The characters blink every 32 frames, and the cursor every 16
        if (attr[7] && blink_enabled && (frames / 16) % 2 == 1 && !on_cursor)
            lit = 1'b0;
        if (on_cursor && (frames / 8) % 2 == 1)
            lit = 1'b1;

        model[1] = lit ? attr[3] : (attr[7] & ~blink_enabled);
        model[0] = lit ^ (attr[2:0] == 3'd0 && attr[6:4] == 3'd7);
    endfunction

    //
    // The picture. A line starts with the horizontal sync. The 6845 raises that at
    // character 82 of 98 and U55 delays it by one character, and the display by two:
    // 17 characters, and one more dot in U101. The vertical sync starts at line 350 of 370
    //
    localparam int  FIRST_DOT  = 17 * 9 + 1;
    localparam int  FIRST_LINE = 20;

    logic           prev_dotclk = 1'b0;
    logic           prev_hsync = 1'b0;
    logic           prev_vsync_n = 1'b1;
    logic           next_high_light;
    logic           take_dot = 1'b0;
    integer         dot = 0;
    integer         line = 0;
    integer         frames = 0;                 // Vertical syncs since the reset
    integer         hsync_dots = 0;
    logic           checking = 1'b0;            // Set at any time, starts with a frame
    logic           check_frame = 1'b0;
    logic           check_syncs = 1'b0;
    integer         frames_checked = 0;
    integer         bad_dots = 0;
    logic   [1:0]   picture [0:LINES*DOTS-1];

    always @(posedge clock) begin
        automatic int x = dot - FIRST_DOT;
        automatic int y = line - FIRST_LINE;

        prev_dotclk <= dotclk;
        take_dot    <= dotclk & ~prev_dotclk;

        // The colors are for the dot that video shows after this edge
        if (dotclk & ~prev_dotclk)
            next_high_light <= high_light;

        if (take_dot) begin
            if (x >= 0 && x < COLUMNS * 9 && y >= 0 && y < ROWS * 14) begin
                picture[y * DOTS + x] <= {next_high_light, video};
                if (check_frame && {next_high_light, video} !== model(x, y, frames)) begin
                    bad_dots++;
                    if (bad_dots <= 10)
                        $display("FAIL: frame %0d, dot %0d,%0d (character %h, attribute %h) - expected %b, got %b",
                                 frames, x, y, vram[(y / 14 * COLUMNS + x / 9) * 2],
                                 vram[(y / 14 * COLUMNS + x / 9) * 2 + 1], model(x, y, frames),
                                 {next_high_light, video});
                end
            end
            else if (check_frame && {next_high_light, video} !== 2'b00)
                bad_dots++;

            prev_hsync   <= horiz_drive;
            prev_vsync_n <= vert_drive_n;
            hsync_dots   <= horiz_drive ? hsync_dots + 1 : 0;
            dot          <= dot + 1;

            if (check_syncs & ~horiz_drive & prev_hsync)
                check(hsync_dots, 15 * 9, "dots in a horizontal sync");

            if (horiz_drive & ~prev_hsync) begin
                // The sync comes just after an edge of dotclk, so this is already dot 1
                if (check_syncs)
                    check(dot - 1, DOTS, "dots in a line");
                dot  <= 2;
                line <= line + 1;
            end

            // The vertical sync changes 16 characters after the horizontal one,
            // so the line it starts in has begun already
            if (~vert_drive_n & prev_vsync_n) begin
                if (check_syncs)
                    check(line, LINES, "lines in a frame");
                line <= 0;
                if (check_frame)
                    frames_checked++;
                check_frame <= checking;
            end
            if (vert_drive_n & ~prev_vsync_n) begin
                frames <= frames + 1;
                if (check_syncs)
                    check(line, 16, "lines in a vertical sync");
            end
        end

        if (reset_drv)
            frames <= 0;
    end

    // Check so many whole frames
    task automatic check_frames(input int count, input string what);
        automatic int bad_before = bad_dots;
        automatic int checked_before = frames_checked;
        checking = 1'b1;
        wait (frames_checked >= checked_before + count);
        checking = 1'b0;
        check_frame = 1'b0;
        check(bad_dots - bad_before, 0, $sformatf("wrong dots, %s", what));
        $display("%0d frames checked, %s", count, what);
    endtask


    //
    // The test
    //
    logic   [7:0]   value;
    integer         most_wait_states = 0;
    integer         seen_0, seen_1;
    string          frame_file;
    integer         file;

    task automatic test_ports;
        //
        // Printer port, which needs no dot clock
        //
        check({strobe_n, auto_fd_xt_n, init_n, slct_in_n}, 4'b1101, "control lines after reset");
        check(irq7_oe, 1'b0, "IRQ7 released after reset");
        for (int i = 0; i < 256; i++) begin
            outb(16'h3BC, i[7:0]);
            check(data, i[7:0], "printer data");
            expect_in(16'h3BC, i[7:0], "printer data readback");
        end
        for (int i = 0; i < 32; i++) begin
            outb(16'h3BE, i[7:0]);
            check({slct_in_n, init_n, auto_fd_xt_n, strobe_n}, i[3:0] ^ 4'b1011, "printer control lines");
            check(irq7_oe, i[4], "IRQ7 enable");
            expect_in(16'h3BE, {3'b111, i[4:0]}, "printer control readback");
            check(data, 8'hFF, "control writes leave the data alone");
        end
        for (int i = 0; i < 32; i++) begin
            {busy, ack_n, pe, slct, error_n} = i[4:0];
            expect_in(16'h3BD, {~i[4], i[3:0], 3'b111}, "printer status");
            check(irq7, !i[3], "IRQ7 follows -ACK");
        end
        {busy, ack_n, pe, slct, error_n} = 5'b01001;
        check(wait_states, 0, "no wait states on the printer port");

        // Other addresses, and DMA cycles, leave the card alone
        aen = 1'b1;
        outb(16'h3BC, 8'h00);
        aen = 1'b0;
        outb(16'h2BC, 8'h00);
        outb(16'h37C, 8'h00);
        outb(16'h3DC, 8'h00);
        outb(16'h3FC, 8'h00);
        check(data, 8'hFF, "only 3BC writes the printer data");

        //
        // Light pen latch and switch
        //
        outb(16'h3BB, 8'h00);
        expect_in(16'h3BA, 8'hF0, "status with the light pen latch clear");
        outb(16'h3B9, 8'h00);
        expect_in(16'h3BA, 8'hF2, "3B9 sets the light pen latch");
        outb(16'h3BB, 8'h00);
        lpen_sw = 1'b1;
        expect_in(16'h3BA, 8'hF4, "light pen switch, and 3BB clears the latch");
        lpen_sw = 1'b0;
        lpen_input = 1'b1;
        repeat (4) @(posedge clock);
        lpen_input = 1'b0;
        expect_in(16'h3BA, 8'hF2, "the light pen sets the latch");
        outb(16'h3BB, 8'h00);

        //
        // Without the high resolution bit there is no dot clock and no READY
        //
        bus_cycle(1'b1, 1'b0, 20'hB0000, 8'h00, value);
        check(wait_states, 100, "video RAM waits forever before 3B8 is written");
        check(io_ch_rdy, 1'b1, "I/O CH RDY released after the cycle");
    endtask

    task automatic start_display;
        //
        // Start the display as the BIOS does
        //
        outb(16'h3B8, 8'h01);
        for (int i = 0; i < 16; i++)
            crtc(i[7:0], crtc_values[i]);
        for (int i = 14; i < 16; i++) begin
            crtc(i[7:0], 8'h25);
            expect_in(16'h3B5, 8'h25, "6845 cursor register readback");
            crtc(i[7:0], 8'h00);
        end
    endtask

    task automatic test_video_ram;
        //
        // Video RAM, with random data, while the 6845 reads it too
        //
        for (int i = 0; i < 4096; i++) begin
            vram[i] = 8'($urandom);
            poke(20'hB0000 + i, vram[i]);
            if (wait_states > most_wait_states) most_wait_states = wait_states;
        end
        for (int i = 0; i < 4096; i++) begin
            peek(20'hB0000 + i, value);
            check(value, vram[i], $sformatf("video RAM byte %h", i));
            if (wait_states > most_wait_states) most_wait_states = wait_states;
        end
        $display("video RAM: at most %0d wait states", most_wait_states);
        check(most_wait_states < 10, 1'b1, "video RAM wait states");

        // It repeats every 4 KB up to B7FFF, and no further
        for (int i = 0; i < 8; i++) begin
            peek(20'hB0123 + i * 4096, value);
            check(value, vram['h123], "video RAM repeats");
        end
        poke(20'hB8000, ~vram[0]);
        poke(20'hA0000, ~vram[0]);
        poke(20'h30000, ~vram[0]);
        peek(20'hB0000, value);
        check(value, vram[0], "addresses outside B0000-B7FFF do not write");
    endtask

    task automatic show_attributes;
        //
        // Every attribute, with characters that change along the screen. The cursor
        // is on a blinking character
        //
        for (int i = 0; i < 2048; i++) begin
            vram[i * 2]     = 8'(i + i / 256 * 7);
            vram[i * 2 + 1] = 8'(i);
            poke(20'hB0000 + i * 2, vram[i * 2]);
            poke(20'hB0001 + i * 2, vram[i * 2 + 1]);
        end
        cursor_address = 'h187;
        crtc(8'h0E, 8'h01);
        crtc(8'h0F, 8'h87);
        outb(16'h3B8, 8'h29);

        wait (frames >= 6);
        check_syncs = 1'b1;
    endtask

    task automatic test_picture;
        // The CPU must not disturb the picture
        fork
            check_frames(2, "with the CPU reading and writing");
            for (int i = 0; checking; i++) begin
                peek(20'hB0000 + (i * 7) % 4096, value);
                check(value, vram[(i * 7) % 4096], "video RAM read during the display");
                poke(20'hB0000 + (i * 7) % 4096, vram[(i * 7) % 4096]);
            end
        join

        // Status bits 0 and 3 follow the horizontal sync and the video
        seen_0 = 0;
        seen_1 = 0;
        for (int i = 0; i < 20000; i++) begin
            inb(16'h3BA, value);
            seen_0 |= 32'(~value);
            seen_1 |= 32'(value);
        end
        check(seen_0[3:0] & 4'b1001, 4'b1001, "status bits 0 and 3 are 0 at times");
        check(seen_1[3:0] & 4'b1001, 4'b1001, "status bits 0 and 3 are 1 at times");

        outb(16'h3B8, 8'h09);
        blink_enabled = 1'b0;
        check_frames(2, "bright backgrounds instead of blinking");

        outb(16'h3B8, 8'h21);
        video_enabled = 1'b0;
        blink_enabled = 1'b1;
        check_frames(9, "video off");

        outb(16'h3B8, 8'h29);
        video_enabled = 1'b1;
        crtc(8'h0C, 8'h00);
        crtc(8'h0D, 8'h50);
        start_address = 80;
        check_frames(1, "scrolled by one row");
    endtask

    initial begin
        repeat (200) @(posedge clock);
        reset_drv = 1'b0;
        repeat (20) @(posedge clock);

        if ($test$plusargs("blink")) begin
            start_display();
            show_attributes();
            check_frames(32, "all attributes, over a whole blink period");
        end
        else begin
            test_ports();
            start_display();
            test_video_ram();
            show_attributes();
            test_picture();
        end

        if ($value$plusargs("frame=%s", frame_file)) begin
            file = $fopen(frame_file, "w");
            $fwrite(file, "P2\n%0d %0d\n3\n", COLUMNS * 9, ROWS * 14);
            for (int y = 0; y < ROWS * 14; y++) begin
                for (int x = 0; x < COLUMNS * 9; x++)
                    $fwrite(file, "%0d ", picture[y * DOTS + x][0] ? 2 + 32'(picture[y * DOTS + x][1]) : 0);
                $fwrite(file, "\n");
            end
            $fclose(file);
        end

        if (errors == 0)
            $display("RESULT: PASS (%0d frames checked)", frames_checked);
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
