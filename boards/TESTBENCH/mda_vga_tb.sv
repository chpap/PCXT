//
// mda_vga regression: the monochrome adapter with the scan converter behind it. The
// card is programmed over its bus as the BIOS does it.
//
//   bash run_mda_vga_tb.sh
//
// The bench is a monitor: it finds the picture from the VGA syncs alone, and checks
// every sync and every pixel, borders and blanking included. What the screen should
// show comes from a model that draws it from the characters and attributes.
//
//   +frame=FILE  writes the first checked frame as a PPM image
//

`timescale 1ns/1ps

module mda_vga_tb;

    parameter   FONT = "mda_font.mem";

    logic           clock = 1'b0;
    always #10 clock = ~clock;

    // 1000 MHz / 35.25, as in the top level. The clocks drift past each other
    logic           vga_clock = 1'b0;
    always #17.625 vga_clock = ~vga_clock;

    integer         errors = 0;

    task automatic check(input logic [31:0] actual, input logic [31:0] expected, input string what);
        if (actual !== expected) begin
            errors++;
            if (errors <= 20)
                $display("FAIL: %s - expected %0d, got %0d", what, expected, actual);
        end
    endtask


    //
    // The card and the converter
    //
    logic   [19:0]  a = '1;
    logic   [7:0]   d_in = 8'hFF;
    logic           iow_n = 1'b1;
    logic           memw_n = 1'b1;
    logic           clk = 1'b0;
    logic           reset_drv = 1'b1;
    wire            io_ch_rdy;
    wire            dotclk, video, high_light, horiz_drive, vert_drive_n;
    wire    [3:0]   vga_r, vga_g, vga_b;
    wire            vga_hs, vga_vs;

    mda #(.U33_FILE(FONT)) u_mda (
        .clock, .a, .d_in, .d_out(), .d_oe(), .aen(1'b0), .ior_n(1'b1), .iow_n,
        .memr_n(1'b1), .memw_n, .clk, .reset_drv, .io_ch_rdy, .irq7(), .irq7_oe(),
        .red(), .green(), .blue(), .high_light, .video, .horiz_drive, .vert_drive_n, .dotclk,
        .lpen_input(1'b0), .lpen_sw(1'b0),
        .strobe_n(), .data(), .ack_n(1'b1), .busy(1'b0), .pe(1'b0), .slct(1'b0),
        .auto_fd_xt_n(), .error_n(1'b1), .init_n(), .slct_in_n()
    );

    localparam logic [11:0] NORMAL = 12'h0F0;
    localparam logic [11:0] BRIGHT = 12'hAFA;

    mda_vga dut (.*);

    logic   [7:0]   font [0:8191];
    initial $readmemh(FONT, font);


    //
    // Bus writes
    //
    integer clk_count = 0;
    always @(posedge clock) begin
        clk_count <= (clk_count == 20) ? 0 : clk_count + 1;
        clk       <= (clk_count inside {0, 1, 2, 10, 11, 12});
    end

    task automatic clk_falls;
        while (~clk) @(negedge clock);
        while (clk)  @(negedge clock);
    endtask

    task automatic write(input logic memory, input logic [19:0] address, input logic [7:0] value);
        clk_falls();
        a = address;
        clk_falls();
        d_in = value;
        {iow_n, memw_n} = memory ? 2'b10 : 2'b01;
        clk_falls();
        clk_falls();
        while (~io_ch_rdy) clk_falls();
        clk_falls();
        {iow_n, memw_n} = 2'b11;
        repeat (2) @(negedge clock);
        d_in = 8'hFF;
        a = '1;
    endtask

    task automatic crtc(input logic [7:0] index, input logic [7:0] value);
        write(1'b0, 20'h003B4, index);
        write(1'b0, 20'h003B5, value);
    endtask

    // The BIOS values for the monochrome adapter, but with the cursor off
    logic   [7:0]   crtc_values [0:15] = '{8'h61, 8'h50, 8'h52, 8'h0F, 8'h19, 8'h06, 8'h19, 8'h19,
                                           8'h02, 8'h0D, 8'h2B, 8'h0C, 8'h00, 8'h00, 8'h00, 8'h00};


    //
    // What the screen should show. Nothing blinks: bit 7 of the attributes is 0
    //
    logic   [7:0]   vram [0:3999];
    logic           blank = 1'b1;

    function automatic logic [11:0] model(input int x, input int y);
        automatic int          line = y % 14;
        automatic int          dot  = x % 9;
        automatic int          cell_ = (y / 14) * 80 + x / 9;
        automatic logic [7:0]  code = vram[cell_ * 2];
        automatic logic [7:0]  attr = vram[cell_ * 2 + 1];
        automatic logic [7:0]  bits = font[(line >= 8 ? 2048 : 0) + code * 8 + line % 8];
        automatic logic        lit  = (dot < 8) ? bits[7 - dot] : (code[7:5] == 3'b110 && bits[0]);

        if (attr[2:0] == 3'd1 && line == 12)
            lit = 1'b1;
        if (attr[2:0] == 3'd0 && attr[6:4] == 3'd0)
            return 12'h000;
        if (attr[2:0] == 3'd0 && attr[6:4] == 3'd7)
            return lit ? 12'h000 : NORMAL;          // Reverse video is never bright
        return ~lit ? 12'h000 : attr[3] ? BRIGHT : NORMAL;
    endfunction


    //
    // The monitor. The visible part starts 54 pixels after the horizontal sync ends
    // and 35 lines after the vertical sync ends
    //
    logic           prev_hs = 1'b1;
    logic           prev_vs = 1'b0;
    integer         h = 0;                          // Pixels since the hsync ended
    integer         v = 0;                          // Lines since the vsync ended
    integer         vsyncs = 0;
    integer         hs_low = 0;
    integer         vs_high = 0;
    logic           checking = 1'b0;                // Set at any time
    logic           check_frame = 1'b0;
    integer         frames_checked = 0;
    integer         bad_pixels = 0;
    integer         lit_pixels = 0;
    logic   [11:0]  screen [0:720*400-1];

    always @(posedge vga_clock) begin
        automatic int x, y;
        automatic logic [11:0] expected;

        prev_hs <= vga_hs;
        prev_vs <= vga_vs;

        if (vga_hs & ~prev_hs)
            h = 0;
        else
            h++;
        if (~vga_vs & prev_vs) begin
            v = 0;
            // The vertical sync changes with the first visible pixel, 54 later
            if (vsyncs >= 2)
                check(h, 54, "where in the line the vsync ends");
        end
        else if (h == 54)
            v++;

        if (vsyncs >= 2) begin
            if (~vga_hs & prev_hs)
                check(h, 54 + 720 + 18, "pixels from hsync to hsync");
            if (vga_hs & ~prev_hs)
                check(hs_low, 108, "pixels in a hsync");
            if (vga_vs & ~prev_vs)
                check(v, 35 + 400 + 12, "lines from vsync to vsync");
            if (~vga_vs & prev_vs)
                check(vs_high, 2 * 900, "pixels in a vsync");
        end
        hs_low  = vga_hs ? 0 : hs_low + 1;
        vs_high = vga_vs ? vs_high + 1 : 0;

        // Whole frames, from vsync to vsync
        if (vga_vs & ~prev_vs) begin
            vsyncs++;
            if (check_frame) frames_checked++;
            check_frame = checking;
        end

        if (check_frame) begin
            x = h - 54;
            y = v - 35;
            expected = 12'h000;
            if (x >= 0 && x < 720 && y >= 25 && y < 375 && ~blank)
                expected = model(x, y - 25);
            if ({vga_r, vga_g, vga_b} !== expected) begin
                bad_pixels++;
                if (bad_pixels <= 10)
                    $display("FAIL: pixel %0d,%0d - expected %h, got %h", x, y, expected,
                             {vga_r, vga_g, vga_b});
            end
            if (expected != 12'h000)
                lit_pixels++;
            if (x >= 0 && x < 720 && y >= 0 && y < 400)
                screen[y * 720 + x] = {vga_r, vga_g, vga_b};
        end
    end

    task automatic check_frames(input int count, input string what);
        automatic int bad_before = bad_pixels;
        automatic int lit_before = lit_pixels;
        automatic int frames_before = frames_checked;
        checking = 1'b1;
        wait (frames_checked >= frames_before + count);
        checking = 1'b0;
        check_frame = 1'b0;
        check(bad_pixels - bad_before, 0, $sformatf("wrong pixels, %s", what));
        $display("%0d frames checked, %0d lit pixels, %s", count, lit_pixels - lit_before, what);
    endtask

    // Until the card has drawn everything again and VGA has started a new frame
    task automatic settle;
        repeat (2) @(negedge vert_drive_n);
    endtask


    //
    // The test
    //
    string  frame_file;
    integer file;

    // Every character, and every attribute that does not blink
    task automatic fill(input int seed);
        for (int i = 0; i < 2000; i++) begin
            vram[i * 2]     = 8'(i * (2 * seed + 1) + seed);
            vram[i * 2 + 1] = 8'((i / 80 + i * 5 + seed) % 128);
        end
        for (int i = 0; i < 4000; i++)
            write(1'b1, 20'hB0000 + i, vram[i]);
    endtask

    // A full screen of text, with a double frame around it
    task automatic text_screen;
        automatic string text;
        for (int row = 0; row < 25; row++)
            for (int column = 0; column < 80; column++) begin
                automatic int         i = row * 80 + column;
                automatic logic [7:0] code = 8'h20;
                automatic logic [7:0] attr = 8'h07;
                if (row == 0 || row == 24)
                    code = 8'hCD;
                if (column == 0 || column == 79)
                    code = 8'hBA;
                if (row == 0  && column == 0)  code = 8'hC9;
                if (row == 0  && column == 79) code = 8'hBB;
                if (row == 24 && column == 0)  code = 8'hC8;
                if (row == 24 && column == 79) code = 8'hBC;
                case (row)
                    2:  begin text = "The IBM Personal Computer"; attr = 8'h0F; end
                    4:  text = "Normal text, 80 columns by 25 rows";
                    5:  begin text = "Bright text"; attr = 8'h0F; end
                    6:  begin text = "Underlined text"; attr = 8'h01; end
                    7:  begin text = "Reverse video"; attr = 8'h70; end
                    default: text = "";
                endcase
                if (column >= 3 && column < 3 + text.len())
                    code = text[column - 3];
                else
                    attr = 8'h07;
                if (row >= 10 && row < 18 && column >= 8 && column < 72)
                    if (column % 2 == 0)
                        code = 8'((row - 10) * 32 + (column - 8) / 2);
                vram[i * 2]     = code;
                vram[i * 2 + 1] = attr;
            end
        for (int i = 0; i < 4000; i++)
            write(1'b1, 20'hB0000 + i, vram[i]);
    endtask

    initial begin
        repeat (200) @(posedge clock);
        reset_drv = 1'b0;

        // The card has no dot clock yet, but the monitor gets its syncs
        check_frames(1, "black before the card starts");

        write(1'b0, 20'h003B8, 8'h01);
        for (int i = 0; i < 16; i++)
            crtc(i[7:0], crtc_values[i]);

        text_screen();
        write(1'b0, 20'h003B8, 8'h29);
        settle();
        blank = 1'b0;
        check_frames(1, "text");

        if ($value$plusargs("frame=%s", frame_file)) begin
            file = $fopen(frame_file, "w");
            $fwrite(file, "P3\n720 400\n15\n");
            for (int i = 0; i < 720 * 400; i++)
                $fwrite(file, "%0d %0d %0d\n", screen[i][11:8], screen[i][7:4], screen[i][3:0]);
            $fclose(file);
        end

        for (int seed = 0; seed < 2; seed++) begin
            fill(seed);
            settle();
            check_frames(3, "all characters and attributes");
        end

        write(1'b0, 20'h003B8, 8'h21);
        settle();
        blank = 1'b1;
        check_frames(1, "video off");

        // The card holds its last frame in the converter's memory when it stops
        write(1'b0, 20'h003B8, 8'h29);
        settle();
        blank = 1'b0;
        check_frames(1, "video on again");
        reset_drv = 1'b1;
        #1000 reset_drv = 1'b0;
        #43ms;
        blank = 1'b1;
        check_frames(1, "black after a reset");

        // The 6845 and the video RAM keep their contents
        write(1'b0, 20'h003B8, 8'h29);
        @(negedge vert_drive_n);
        check({31'd0, dut.picture}, 0, "still black after the first vertical sync");
        settle();
        blank = 1'b0;
        check_frames(2, "after the restart");

        if (errors == 0)
            $display("RESULT: PASS (%0d frames checked)", frames_checked);
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
