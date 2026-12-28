//
// post_card
// POST CODE CARD FOR AN EXPANSION SLOT, SHOWN ON THE NEXYS A7'S 7-SEGMENT DISPLAY
//
// A BIOS or a diagnostic ROM can write a number to an I/O port before each step of its
// power-on self-test. If the PC stops, the last number says where. This card keeps the
// last two bytes written to PORT and shows them in hex:
//
//   digit    7  6  5  4  3  2  1  0
//                     2  A     2  B
//                     |        the last code
//                     the code before it
//
// After a reset it shows "--" in both places, until something writes to the port.
//
// This is not an IBM card, so there is no drawing of it to follow.
//
// The port
//   80h is the usual one. On the 5150 the DMA page registers answer there too (80h to
//   83h, sheet 6), but no DMA channel uses the one at 80h, so writing it does no harm.
//   The card only listens and never drives the bus: IN gives FF.
//
//   None of IBM's three 5150 BIOSes writes codes, so with them the display stays at "--".
//   It takes another BIOS or a diagnostic ROM in U33, such as the GLaBIOS that
//   scripts/build_glabios.sh makes. For one that uses another port, set PORT.
//
// Display
//   Eight common-anode digits that share their segments, so they are lit one at a time.
//   Everything is active low: an_n[0] is the rightmost digit, and seg_n is {DP, G, F, E,
//   D, C, B, A}. With SCAN_BITS at 16 a digit is lit for 1.3 ms, and the whole display is
//   redrawn 95 times a second. All digits are off for the first 1/16 of each turn, so
//   that the last one goes dark before the segments change.
//
// clock is 50 MHz, and the slot's signals must be synchronous to it.
//
// Bench: boards/TESTBENCH/post_card_tb.sv
//

`default_nettype none

module post_card #(
    parameter   logic   [9:0]   PORT      = 10'h080,
    parameter   int             SCAN_BITS = 16      // 2^SCAN_BITS clocks a digit, 4 or more
) (
    input   wire            clock,

    // I/O slot. As on most cards, only A0 to A9 are decoded
    input   wire    [9:0]   a,
    input   wire    [7:0]   d_in,
    input   wire            aen,                // 1 = DMA owns the bus
    input   wire            iow_n,
    input   wire            reset_drv,

    // Display
    output  logic   [7:0]   an_n  = 8'hFF,
    output  logic   [7:0]   seg_n = 8'hFF
);

    //
    // The codes. The data is good at the end of IOW, not at its start: follow it while
    // the write lasts, and take over the last value when it ends.
    //
    wire            write = ~iow_n & ~aen & (a == PORT);

    logic           prev_write = 1'b0;
    logic   [7:0]   data       = 8'h00;
    logic   [7:0]   code       = 8'h00;
    logic   [7:0]   prev_code  = 8'h00;
    logic           code_valid      = 1'b0;
    logic           prev_code_valid = 1'b0;

    always_ff @(posedge clock) begin
        if (reset_drv) begin
            prev_write      <= 1'b0;
            code_valid      <= 1'b0;
            prev_code_valid <= 1'b0;
        end
        else begin
            prev_write <= write;
            if (write)
                data <= d_in;
            if (prev_write & ~write) begin
                code            <= data;
                code_valid      <= 1'b1;
                prev_code       <= code;
                prev_code_valid <= code_valid;
            end
        end
    end


    //
    // The display
    //
    function automatic logic [6:0] segments(input logic [3:0] digit);
        case (digit)                    // GFEDCBA, 1 = lit
            4'h0: segments = 7'b0111111;
            4'h1: segments = 7'b0000110;
            4'h2: segments = 7'b1011011;
            4'h3: segments = 7'b1001111;
            4'h4: segments = 7'b1100110;
            4'h5: segments = 7'b1101101;
            4'h6: segments = 7'b1111101;
            4'h7: segments = 7'b0000111;
            4'h8: segments = 7'b1111111;
            4'h9: segments = 7'b1101111;
            4'hA: segments = 7'b1110111;
            4'hB: segments = 7'b1111100;
            4'hC: segments = 7'b0111001;
            4'hD: segments = 7'b1011110;
            4'hE: segments = 7'b1111001;
            4'hF: segments = 7'b1110001;
        endcase
    endfunction

    localparam  logic   [6:0]   DASH = 7'b1000000;

    logic   [SCAN_BITS+2:0]     scan = '0;

    wire    [2:0]   digit = scan[SCAN_BITS+2:SCAN_BITS];
    wire            dark  = scan[SCAN_BITS-1:SCAN_BITS-4] == 4'd0;

    logic           lit;                // this digit is in use
    logic   [6:0]   pattern;

    always_comb begin
        lit     = 1'b1;
        pattern = DASH;
        case (digit)
            3'd0: if (code_valid)      pattern = segments(code[3:0]);
            3'd1: if (code_valid)      pattern = segments(code[7:4]);
            3'd3: if (prev_code_valid) pattern = segments(prev_code[3:0]);
            3'd4: if (prev_code_valid) pattern = segments(prev_code[7:4]);
            default: lit = 1'b0;
        endcase
    end

    always_ff @(posedge clock) begin
        scan  <= scan + 1'b1;
        an_n  <= (lit & ~dark) ? ~(8'd1 << digit) : 8'hFF;
        seg_n <= {1'b1, ~pattern};
    end

endmodule

`default_nettype wire
