//
// ps2_xt_keyboard
// PS/2 KEYBOARD IN, IBM PC (83-KEY) KEYBOARD OUT
//
// The Nexys A7 presents a USB keyboard as a PS/2 keyboard that sends scan code set 2.
// This module takes the place of the PC's own keyboard: it plugs into J7 on system
// board sheet 11 (boards/sb11.sv).
//
// PC side
//   Sources: IBM 5150 Technical Reference, pages 2-14 to 2-18 and the BIOS listing
//   (KBD_RESET and KB_INT). The timing in microseconds is this module's choice.
//
//   - Each code is a start bit (1) and eight data bits, lowest first, valid while the
//     clock is low. The clock period is 100 us.
//   - The board holds KBD DATA low from the ninth bit until the program has read the
//     code. The next code goes out GAP_US after both lines are free.
//   - If the board pulls the clock low in the middle of a code, the whole code is sent
//     again.
//   - If the board holds the clock low for RESET_US or longer (the BIOS does so for
//     20 ms), the keyboard forgets its buffer and answers AAh, self-test passed, once
//     the clock is let go. Without that answer the BIOS shows error 301.
//   - The buffer holds 20 codes. If it overflows, FFh follows them, which makes the
//     BIOS beep, and further codes are lost until there is room again.
//
// Keys
//   - A key gives its code when pressed and code + 80h when released. Codes repeat
//     while a key is down because the PS/2 side repeats them.
//   - The cursor block, the second Enter, Ctrl and Alt, and the keypad / give the code
//     of the key with the same function on the 83-key keyboard. As there, the cursor
//     keys are the keypad's, so with Num Lock on they type digits.
//   - Pause gives Ctrl + Num Lock and Ctrl + Break gives Ctrl + Scroll Lock, which are
//     the PC's own key combinations for these functions.
//   - F11, F12, the Windows and menu keys and any other key that the PC does not know
//     do nothing.
//   - Keys that are down during a keyboard reset stay silent until they are released.
//     Otherwise letting go of Ctrl + Alt + Del while the BIOS looks for stuck keys
//     would give error 301.
//
// Ports
//   clock runs everything, and reset is synchronous to it. ps2_clk and ps2_data come
//   straight from the pins, which need pull-ups, and are synchronized here. Nothing is
//   ever sent to the keyboard, so its lock lights stay off, as the PC's keyboard has
//   none.
//
//   On the PC side _low is 1 while the board pulls the line to 0, and _in is the level
//   that the keyboard gives it, as on sb11. J7 also has a reset line, which the
//   Technical Reference says the keyboard does not use.
//

`default_nettype none

module ps2_xt_keyboard #(
    parameter   CLOCKS_PER_US   = 50,
    parameter   RESET_US        = 10000,    // clock held low this long is a reset
    parameter   SELF_TEST_US    = 5000,     // from the end of a reset to AAh
    parameter   GAP_US          = 500       // lines free this long before each code
) (
    input   wire            clock,
    input   wire            reset,

    // From the USB port's PS/2 pins
    input   wire            ps2_clk,
    input   wire            ps2_data,

    // To sheet 11, J7
    output  logic           kbd_clk_in,
    input   wire            kbd_clk_low,
    output  logic           kbd_data_in,
    input   wire            kbd_data_low
);

    //
    // One tick every microsecond
    //
    logic   [$clog2(CLOCKS_PER_US)-1:0] tick_count;
    logic                               tick;

    always_ff @(posedge clock) begin
        if (reset) begin
            tick_count <= '0;
            tick       <= 1'b0;
        end
        else begin
            tick       <= (tick_count == CLOCKS_PER_US - 1);
            tick_count <= (tick_count == CLOCKS_PER_US - 1) ? '0 : tick_count + 1'b1;
        end
    end


    //
    // PS/2 pins: synchronize, and ignore pulses shorter than about 3 us
    //
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]   ps2_clk_sync;
    (* ASYNC_REG = "TRUE" *)
    logic   [1:0]   ps2_data_sync;
    logic   [2:0]   ps2_clk_samples;
    logic   [2:0]   ps2_data_samples;
    logic           ps2_clk_clean;
    logic           ps2_data_clean;

    always_ff @(posedge clock) begin
        ps2_clk_sync  <= {ps2_clk_sync[0],  ps2_clk};
        ps2_data_sync <= {ps2_data_sync[0], ps2_data};
        if (reset) begin
            ps2_clk_samples  <= 3'b111;
            ps2_data_samples <= 3'b111;
            ps2_clk_clean    <= 1'b1;
            ps2_data_clean   <= 1'b1;
        end
        else if (tick) begin
            ps2_clk_samples  <= {ps2_clk_samples[1:0],  ps2_clk_sync[1]};
            ps2_data_samples <= {ps2_data_samples[1:0], ps2_data_sync[1]};
            if (&ps2_clk_samples | ~|ps2_clk_samples)
                ps2_clk_clean  <= ps2_clk_samples[0];
            if (&ps2_data_samples | ~|ps2_data_samples)
                ps2_data_clean <= ps2_data_samples[0];
        end
    end

    wire    [7:0]   ps2_code;
    wire            ps2_received;
    wire            ps2_error;

    // Gives up on a frame when no clock edge comes for 1000 ticks
    KFPS2KB_Shift_Register u_ps2_receiver (
        .clock          (clock),
        .peripheral_ce  (tick),
        .reset          (reset),
        .device_clock   (ps2_clk_clean),
        .device_data    (ps2_data_clean),
        .register       (ps2_code),
        .recieved_flag  (ps2_received),
        .error_flag     (ps2_error)
    );


    //
    // Scan code set 2 to the 83-key keyboard's codes. 00h: no such key.
    //
    function automatic logic [6:0] plain_key(input logic [7:0] code);
        case (code)
            8'h76: plain_key = 7'h01;   // Esc
            8'h16: plain_key = 7'h02;   // 1
            8'h1E: plain_key = 7'h03;   // 2
            8'h26: plain_key = 7'h04;   // 3
            8'h25: plain_key = 7'h05;   // 4
            8'h2E: plain_key = 7'h06;   // 5
            8'h36: plain_key = 7'h07;   // 6
            8'h3D: plain_key = 7'h08;   // 7
            8'h3E: plain_key = 7'h09;   // 8
            8'h46: plain_key = 7'h0A;   // 9
            8'h45: plain_key = 7'h0B;   // 0
            8'h4E: plain_key = 7'h0C;   // -
            8'h55: plain_key = 7'h0D;   // =
            8'h66: plain_key = 7'h0E;   // Backspace
            8'h0D: plain_key = 7'h0F;   // Tab
            8'h15: plain_key = 7'h10;   // Q
            8'h1D: plain_key = 7'h11;   // W
            8'h24: plain_key = 7'h12;   // E
            8'h2D: plain_key = 7'h13;   // R
            8'h2C: plain_key = 7'h14;   // T
            8'h35: plain_key = 7'h15;   // Y
            8'h3C: plain_key = 7'h16;   // U
            8'h43: plain_key = 7'h17;   // I
            8'h44: plain_key = 7'h18;   // O
            8'h4D: plain_key = 7'h19;   // P
            8'h54: plain_key = 7'h1A;   // [
            8'h5B: plain_key = 7'h1B;   // ]
            8'h5A: plain_key = 7'h1C;   // Enter
            8'h14: plain_key = 7'h1D;   // Ctrl
            8'h1C: plain_key = 7'h1E;   // A
            8'h1B: plain_key = 7'h1F;   // S
            8'h23: plain_key = 7'h20;   // D
            8'h2B: plain_key = 7'h21;   // F
            8'h34: plain_key = 7'h22;   // G
            8'h33: plain_key = 7'h23;   // H
            8'h3B: plain_key = 7'h24;   // J
            8'h42: plain_key = 7'h25;   // K
            8'h4B: plain_key = 7'h26;   // L
            8'h4C: plain_key = 7'h27;   // ;
            8'h52: plain_key = 7'h28;   // '
            8'h0E: plain_key = 7'h29;   // `
            8'h12: plain_key = 7'h2A;   // Left Shift
            8'h5D: plain_key = 7'h2B;   // Backslash
            8'h61: plain_key = 7'h2B;   // The extra key by the left Shift outside the US
            8'h1A: plain_key = 7'h2C;   // Z
            8'h22: plain_key = 7'h2D;   // X
            8'h21: plain_key = 7'h2E;   // C
            8'h2A: plain_key = 7'h2F;   // V
            8'h32: plain_key = 7'h30;   // B
            8'h31: plain_key = 7'h31;   // N
            8'h3A: plain_key = 7'h32;   // M
            8'h41: plain_key = 7'h33;   // ,
            8'h49: plain_key = 7'h34;   // .
            8'h4A: plain_key = 7'h35;   // /
            8'h59: plain_key = 7'h36;   // Right Shift
            8'h7C: plain_key = 7'h37;   // Keypad *
            8'h11: plain_key = 7'h38;   // Alt
            8'h29: plain_key = 7'h39;   // Space
            8'h58: plain_key = 7'h3A;   // Caps Lock
            8'h05: plain_key = 7'h3B;   // F1
            8'h06: plain_key = 7'h3C;   // F2
            8'h04: plain_key = 7'h3D;   // F3
            8'h0C: plain_key = 7'h3E;   // F4
            8'h03: plain_key = 7'h3F;   // F5
            8'h0B: plain_key = 7'h40;   // F6
            8'h83: plain_key = 7'h41;   // F7
            8'h0A: plain_key = 7'h42;   // F8
            8'h01: plain_key = 7'h43;   // F9
            8'h09: plain_key = 7'h44;   // F10
            8'h77: plain_key = 7'h45;   // Num Lock
            8'h7E: plain_key = 7'h46;   // Scroll Lock
            8'h6C: plain_key = 7'h47;   // Keypad 7, Home
            8'h75: plain_key = 7'h48;   // Keypad 8, up
            8'h7D: plain_key = 7'h49;   // Keypad 9, PgUp
            8'h7B: plain_key = 7'h4A;   // Keypad -
            8'h6B: plain_key = 7'h4B;   // Keypad 4, left
            8'h73: plain_key = 7'h4C;   // Keypad 5
            8'h74: plain_key = 7'h4D;   // Keypad 6, right
            8'h79: plain_key = 7'h4E;   // Keypad +
            8'h69: plain_key = 7'h4F;   // Keypad 1, End
            8'h72: plain_key = 7'h50;   // Keypad 2, down
            8'h7A: plain_key = 7'h51;   // Keypad 3, PgDn
            8'h70: plain_key = 7'h52;   // Keypad 0, Ins
            8'h71: plain_key = 7'h53;   // Keypad ., Del
            default: plain_key = 7'h00;
        endcase
    endfunction

    // The codes that are also keys after E0h. They give the same PC code as without it.
    // E0 12 and E0 59 are not keys: PS/2 keyboards wrap them around the cursor keys to
    // undo Shift or Num Lock. (Do not return plain_key(code) from here: Verilator 5.020
    // gets such a nested call wrong.)
    function automatic logic is_extended_key(input logic [7:0] code);
        case (code)
            8'h11,                      // Right Alt
            8'h14,                      // Right Ctrl
            8'h4A,                      // Keypad /
            8'h5A,                      // Keypad Enter
            8'h69,                      // End
            8'h6B,                      // Left
            8'h6C,                      // Home
            8'h70,                      // Insert
            8'h71,                      // Delete
            8'h72,                      // Down
            8'h74,                      // Right
            8'h75,                      // Up
            8'h7A,                      // Page Down
            8'h7C,                      // Print Screen
            8'h7D,                      // Page Up
            8'h7E:                      // Ctrl + Break
                is_extended_key = 1'b1;
            default:
                is_extended_key = 1'b0;
        endcase
    endfunction


    //
    // Put the PS/2 prefixes together with the code that follows them
    //
    // Pause sends E1 14 77 E1 F0 14 F0 77. Without the E1s that is Ctrl + Num Lock.
    //
    logic           extended;
    logic           released;
    logic           key_event;
    logic           key_released;
    logic   [6:0]   key;
    logic           ps2_restarted;      // AAh: a keyboard was plugged in

    always_ff @(posedge clock) begin
        key_event     <= 1'b0;
        ps2_restarted <= 1'b0;
        if (reset | ps2_error) begin
            extended <= 1'b0;
            released <= 1'b0;
        end
        else if (ps2_received) begin
            if (ps2_code == 8'hE0)
                extended <= 1'b1;
            else if (ps2_code == 8'hF0)
                released <= 1'b1;
            else begin
                extended      <= 1'b0;
                released      <= 1'b0;
                key           <= (extended & ~is_extended_key(ps2_code)) ? 7'h00 : plain_key(ps2_code);
                key_released  <= released;
                key_event     <= 1'b1;
                ps2_restarted <= (ps2_code == 8'hAA);
            end
        end
    end


    //
    // Which keys are down, and which of those the PC must not hear about
    //
    logic           in_reset;           // from the reset until AAh is due
    logic   [127:0] down;
    logic   [127:0] silent;
    logic           push;

    assign  push = key_event & (key != 7'h00) & ~in_reset & ~silent[key] &
                   (~key_released | down[key]);

    always_ff @(posedge clock) begin
        if (reset | ps2_restarted) begin
            down   <= '0;
            silent <= '0;
        end
        else begin
            if (in_reset) begin
                silent <= silent | down;
                down   <= '0;
            end
            if (key_event & key_released) begin
                down[key]   <= 1'b0;
                silent[key] <= 1'b0;
            end
            else if (key_event) begin
                if (in_reset)
                    silent[key] <= 1'b1;
                else if (~silent[key])
                    down[key] <= 1'b1;
            end
        end
    end


    //
    // Buffer: 20 codes, and FFh in the 21st place if there are more
    //
    localparam  BUFFER_CODES = 20;

    logic   [7:0]   buffer [0:31];
    logic   [4:0]   write_pointer;
    logic   [4:0]   read_pointer;
    logic           pop;
    wire    [4:0]   used = write_pointer - read_pointer;
    logic           overrun;            // FFh is the last code in the buffer
    wire            room = (used < BUFFER_CODES);
    wire            write = push & (room | ((used == BUFFER_CODES) & ~overrun));

    always_ff @(posedge clock) begin
        if (write)
            buffer[write_pointer] <= room ? {key_released, key} : 8'hFF;
    end

    always_ff @(posedge clock) begin
        if (reset | in_reset) begin
            write_pointer <= '0;
            read_pointer  <= '0;
            overrun       <= 1'b0;
        end
        else begin
            if (write) write_pointer <= write_pointer + 1'b1;
            if (write) overrun       <= ~room;
            if (pop)   read_pointer  <= read_pointer + 1'b1;
        end
    end


    //
    // The PC's reset: its clock line held low. After power-on the keyboard also tests
    // itself and sends AAh.
    //
    localparam  LONGEST_US = (RESET_US > SELF_TEST_US) ? RESET_US : SELF_TEST_US;

    logic   [$clog2(LONGEST_US+1)-1:0]  reset_count;
    logic                               prev_clk_low;
    logic                               self_test_done;

    // One count serves both: the time the clock has been low, then, after a reset, the
    // time since it was let go. It is stale in the clock in which the line changes.
    assign  self_test_done = in_reset & ~kbd_clk_low & ~prev_clk_low &
                             (reset_count >= SELF_TEST_US);

    always_ff @(posedge clock) begin
        prev_clk_low <= kbd_clk_low;
        if (reset) begin
            in_reset    <= 1'b1;
            reset_count <= '0;
        end
        else begin
            if (kbd_clk_low & prev_clk_low & (reset_count >= RESET_US))
                in_reset <= 1'b1;
            else if (self_test_done)
                in_reset <= 1'b0;

            if (kbd_clk_low != prev_clk_low)
                reset_count <= '0;
            else if (tick & (reset_count < LONGEST_US))
                reset_count <= reset_count + 1'b1;
        end
    end


    //
    // Send to the PC
    //
    // Each bit takes 100 us: 25 us of data before the clock falls, 50 us of clock low,
    // and 25 us of data after it rises.
    //
    localparam  FALL_US = 25;
    localparam  RISE_US = 75;
    localparam  BIT_US  = 100;

    logic                           self_test_due;  // AAh has not been sent yet
    logic                           sending;
    logic   [8:0]                   frame;          // next bit in bit 0
    logic   [3:0]                   bits_left;
    logic   [6:0]                   bit_time;
    logic   [$clog2(GAP_US+1)-1:0]  gap_time;
    wire                            lines_free = ~kbd_clk_low & ~kbd_data_low;
    // The board has the whole code once the last bit's clock has fallen
    wire                            delivered  = (bits_left == 4'd1) & (bit_time >= FALL_US);

    // A code leaves the buffer when it is delivered, so that it can be sent again
    logic                           pop_pending;
    assign  pop = sending & delivered & pop_pending & ~self_test_due & ~in_reset;

    always_ff @(posedge clock) begin
        if (reset | in_reset) begin
            sending       <= 1'b0;
            pop_pending   <= 1'b0;
            self_test_due <= 1'b1;
            gap_time      <= '0;
            bit_time      <= '0;
            bits_left     <= '0;
            frame         <= '1;
        end
        else if (sending) begin
            gap_time <= '0;
            if (delivered & pop_pending) begin
                pop_pending   <= 1'b0;
                self_test_due <= 1'b0;
            end
            if (~delivered & ~lines_free)
                sending <= 1'b0;                    // try again later
            else if (tick) begin
                if (bit_time == BIT_US - 1) begin
                    bit_time  <= '0;
                    frame     <= {1'b1, frame[8:1]};
                    bits_left <= bits_left - 1'b1;
                    sending   <= (bits_left != 4'd1);
                end
                else
                    bit_time <= bit_time + 1'b1;
            end
        end
        else if (~lines_free)
            gap_time <= '0;
        else if (gap_time < GAP_US) begin
            if (tick) gap_time <= gap_time + 1'b1;
        end
        else if (self_test_due | (used != 0)) begin
            sending     <= 1'b1;
            pop_pending <= 1'b1;
            frame       <= {self_test_due ? 8'hAA : buffer[read_pointer], 1'b1};
            bits_left   <= 4'd9;
            bit_time    <= '0;
        end
    end

    // Registered, so that the lines have no glitches. Both rest high.
    always_ff @(posedge clock) begin
        kbd_clk_in  <= reset | ~(sending & (bit_time >= FALL_US) & (bit_time < RISE_US));
        kbd_data_in <= reset | ~sending | frame[0];
    end

endmodule

`default_nettype wire
