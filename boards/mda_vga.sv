//
// mda_vga
// SCAN CONVERTER: MONOCHROME DISPLAY ADAPTER TO VGA
//
// The adapter (mda.v) makes the signal of the IBM 5151 display: 720 x 350 dots at
// 18.4 kHz and 50 Hz. VGA monitors start at 31 kHz, so this module does what the
// 5151 did, finding the picture from the syncs, but writes it into a memory. The
// VGA side reads that memory at its own rate.
//
// The output is the VGA text mode, 720 x 400 at 70 Hz, which monitors know from the
// PC's own BIOS screens. Every dot is one pixel, with 25 black lines above and below.
//
//                    visible   front porch   sync   back porch   total
//   pixels             720         18         108       54        900   sync is low
//   lines              400         12           2       35        449   sync is high
//
// Clocks
//   clock      50 MHz, the clock of mda.v. All the card's signals are synchronous
//              to it
//   vga_clock  28.322 MHz, one pixel. It may have any phase to clock. The MMCM of the
//              Nexys A7 top level gives 1000 MHz / 35.25 = 28.369 MHz, 0.2% more
//
//   The two sides share only the memory and one synchronized bit, so the paths
//   between the clocks need no timing: declare them asynchronous in the constraints.
//
// Behavior
//   - The position of the picture after the syncs is fixed, as on the 5151. It is
//     right for the 6845 values that the BIOS uses. With others the picture shifts
//     or is cut off.
//   - The card sends high_light one dot ahead of video. Here they are lined up again.
//     A dot is black, normal or bright: high_light alone does not light it.
//   - The screen is black until a whole frame has come in, and again 42 ms after the
//     vertical syncs stop, which happens when a reset stops the card's dot clock.
//   - There is one frame of memory, and VGA reads 7 frames while the card writes 5.
//     When the picture changes, a VGA frame can show part of the old one.
//
// The memory is 252000 x 2 bits, 16 block RAMs of 36 Kbit.
//
// Bench: boards/TESTBENCH/mda_vga_tb.sv
//

module mda_vga #(
    // Colors as {red, green, blue}: full green, and a paler green for bright text. For a
    // white screen use 12'hAAA and 12'hFFF
    parameter   [11:0]  NORMAL_COLOR = 12'h0F0,
    parameter   [11:0]  BRIGHT_COLOR = 12'hAFA
) (
    input   logic           clock,

    // From mda.v
    input   logic           dotclk,
    input   logic           video,
    input   logic           high_light,
    input   logic           horiz_drive,
    input   logic           vert_drive_n,

    // To the monitor, through 4-bit converters
    input   logic           vga_clock,
    output  logic   [3:0]   vga_r,
    output  logic   [3:0]   vga_g,
    output  logic   [3:0]   vga_b,
    output  logic           vga_hs,
    output  logic           vga_vs
);

    localparam int  WIDTH  = 720;
    localparam int  HEIGHT = 350;

    // Bit 0: the dot is lit. Bit 1: it is bright
    (* ram_style = "block" *)
    logic   [1:0]   frame [0:WIDTH*HEIGHT-1];


    // ------------------------------------------------------------------------
    // The card's side
    // ------------------------------------------------------------------------

    //
    // From the dot where the horizontal sync starts to the first one of the picture:
    // 16 characters of the 6845, and one more because the card delays the sync by one
    // character and the picture by two. From the vertical sync to the first line there
    // are 20 horizontal syncs
    //
    localparam int  FIRST_DOT  = 17 * 9;
    localparam int  FIRST_LINE = 20;

    //
    // One clock after dotclk rises the card has the new dot on video. high_light is
    // taken with the edge, when it still belongs to that dot
    //
    logic           prev_dotclk = 1'b0;
    logic           take_dot = 1'b0;
    logic           dot_high_light = 1'b0;

    always_ff @(posedge clock) begin
        prev_dotclk <= dotclk;
        take_dot    <= dotclk & ~prev_dotclk;
        if (dotclk & ~prev_dotclk)
            dot_high_light <= high_light;
    end

    //
    // Position. Both counters stop at their highest value if a sync does not come
    //
    logic           prev_horiz_drive = 1'b0;
    logic           prev_vert_drive_n = 1'b1;
    logic   [9:0]   dot = '1;                   // Since the horizontal sync
    logic   [8:0]   line = '1;                  // Since the vertical sync
    logic   [17:0]  write_address = '0;

    wire            hsync_starts = take_dot & horiz_drive   & ~prev_horiz_drive;
    wire            vsync_starts = take_dot & ~vert_drive_n & prev_vert_drive_n;

    wire            in_picture = dot  >= 10'(FIRST_DOT)  && dot  < 10'(FIRST_DOT + WIDTH) &&
                                 line >= 9'(FIRST_LINE)  && line < 9'(FIRST_LINE + HEIGHT);

    always_ff @(posedge clock) begin
        if (take_dot) begin
            prev_horiz_drive  <= horiz_drive;
            prev_vert_drive_n <= vert_drive_n;

            // dot is the number of the dot on video now, and the sync's own is 0
            if (hsync_starts)
                dot <= 10'd1;
            else if (~&dot)
                dot <= dot + 1'b1;

            if (vsync_starts)
                line <= '0;
            else if (hsync_starts & ~&line)
                line <= line + 1'b1;

            if (vsync_starts)
                write_address <= '0;
            else if (in_picture)
                write_address <= write_address + 1'b1;
        end
    end

    always_ff @(posedge clock) begin
        if (take_dot & in_picture)
            frame[write_address] <= {dot_high_light & video, video};
    end

    //
    // Is there a picture? The second vertical sync in a row ends a whole frame
    //
    logic   [20:0]  sync_timer = '1;
    logic           picture = 1'b0;

    always_ff @(posedge clock) begin
        if (vsync_starts) begin
            sync_timer <= '0;
            picture    <= ~&sync_timer;
        end
        else if (&sync_timer)
            picture    <= 1'b0;
        else
            sync_timer <= sync_timer + 1'b1;
    end


    // ------------------------------------------------------------------------
    // The VGA side
    // ------------------------------------------------------------------------

    localparam int  H_SYNC_START = WIDTH + 18;
    localparam int  H_SYNC_END   = H_SYNC_START + 108;
    localparam int  H_TOTAL      = 900;
    localparam int  V_VISIBLE    = 400;
    localparam int  V_SYNC_START = V_VISIBLE + 12;
    localparam int  V_SYNC_END   = V_SYNC_START + 2;
    localparam int  V_TOTAL      = 449;
    localparam int  BORDER       = (V_VISIBLE - HEIGHT) / 2;

    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]   picture_sync = 2'b00;

    always_ff @(posedge vga_clock)
        picture_sync <= {picture_sync[0], picture};

    logic   [9:0]   h = '0;
    logic   [8:0]   v = '0;
    logic   [17:0]  read_address = '0;

    wire            h_last  = (h == 10'(H_TOTAL - 1));
    wire            v_last  = (v == 9'(V_TOTAL - 1));
    wire            visible = h < 10'(WIDTH) && v >= 9'(BORDER) && v < 9'(BORDER + HEIGHT);

    always_ff @(posedge vga_clock) begin
        h <= h_last ? '0 : h + 1'b1;
        if (h_last)
            v <= v_last ? '0 : v + 1'b1;

        if (v == '0)
            read_address <= '0;
        else if (visible)
            read_address <= read_address + 1'b1;
    end

    //
    // The memory takes two clocks, the second in its output register. The syncs and
    // the blanking wait for it
    //
    logic   [1:0]   memory_out;
    logic   [1:0]   pixel;
    logic   [1:0]   visible_dly = '0;
    logic   [1:0]   hs_dly = '1;
    logic   [1:0]   vs_dly = '0;

    always_ff @(posedge vga_clock) begin
        memory_out <= frame[read_address];
        pixel      <= memory_out;
    end

    always_ff @(posedge vga_clock) begin
        visible_dly <= {visible_dly[0], visible & picture_sync[1]};
        hs_dly      <= {hs_dly[0], ~(h >= 10'(H_SYNC_START) && h < 10'(H_SYNC_END))};
        vs_dly      <= {vs_dly[0], v >= 9'(V_SYNC_START) && v < 9'(V_SYNC_END)};
    end

    initial begin
        {vga_r, vga_g, vga_b} = '0;
        vga_hs = 1'b1;
        vga_vs = 1'b0;
    end

    always_ff @(posedge vga_clock) begin
        {vga_r, vga_g, vga_b} <= ~(visible_dly[1] & pixel[0]) ? 12'h000 :
                                 pixel[1] ? BRIGHT_COLOR : NORMAL_COLOR;
        vga_hs <= hs_dly[1];
        vga_vs <= vs_dly[1];
    end

endmodule
