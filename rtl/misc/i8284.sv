//
// i8284
// 8284A-LIKE CLOCK GENERATOR AND READY/RESET SYNCHRONIZER
//
// CLK is the oscillator divided by three, high for one oscillator period in
// three. PCLK is CLK divided by two with a 50% duty cycle, and toggles as CLK
// falls. With the PC's 14.31818 MHz crystal that is 4.77 MHz and 2.39 MHz.
//
// The oscillator is a signal here, not a clock: x1 (or efi) is sampled by
// clock and its rising edges are counted, so clock must run at more than twice
// its frequency and all inputs must be synchronous to clock. The levels on clk
// and pclk are for logic that wants to see the pins. Logic clocked by clock
// should use the enables instead: clk_ce_posedge and clk_ce_negedge are high
// for one clock, the first one in which clk shows its new level, which is how
// XT_CE_Generator feeds the KFPC-XT cores.
//
// READY and RESET change one clock after clk falls. Anything that samples them
// on clk_ce_negedge therefore sees the value from before that edge, as a CPU
// does with the output delay of the real part.
//
// The real part powers up in an arbitrary state. Here the dividers start from
// zero and RESET starts active. csync parks CLK and PCLK low, which is a choice
// made here: the datasheet text only says that it resets the counters.
//

module i8284 (
    input   logic           clock,

    // Oscillator
    input   logic           x1,             // pin 17, crystal
    input   logic           efi,            // pin 14, external frequency
    input   logic           f_c,            // pin 13, F/C#: low = x1, high = efi
    input   logic           csync,          // pin 1,  holds the dividers in reset
    output  logic           osc,            // pin 12, follows x1 whatever f_c is

    // Clocks
    output  logic           clk,            // pin 8
    output  logic           pclk,           // pin 2
    output  logic           clk_ce_posedge,
    output  logic           clk_ce_negedge,

    // Reset
    input   logic           res_n,          // pin 11
    output  logic           reset,          // pin 10

    // Ready
    input   logic           rdy1,           // pin 4
    input   logic           aen1_n,         // pin 3,  qualifies rdy1
    input   logic           rdy2,           // pin 6
    input   logic           aen2_n,         // pin 7,  qualifies rdy2
    input   logic           async_n,        // pin 15, low = two-stage READY
    output  logic           ready           // pin 5
);

    //
    // Oscillator
    //
    wire    source = f_c ? efi : x1;
    logic   prev_source = 1'b0;

    always_ff @(posedge clock)
        prev_source <= source;

    wire    tick = source & ~prev_source;

    assign  osc = x1;


    //
    // Divide by three, then by two
    //
    logic   [1:0]   phase = 2'd0;

    initial begin
        clk            = 1'b0;
        pclk           = 1'b0;
        clk_ce_posedge = 1'b0;
        clk_ce_negedge = 1'b0;
    end

    always_ff @(posedge clock) begin
        clk_ce_posedge <= 1'b0;
        clk_ce_negedge <= 1'b0;

        if (csync) begin
            phase          <= 2'd0;
            clk            <= 1'b0;
            pclk           <= 1'b0;
            clk_ce_negedge <= clk;
        end
        else if (tick) begin
            case (phase)
                2'd0: begin
                    phase          <= 2'd1;
                    clk            <= 1'b1;
                    clk_ce_posedge <= 1'b1;
                end
                2'd1: begin
                    phase          <= 2'd2;
                    clk            <= 1'b0;
                    pclk           <= ~pclk;
                    clk_ce_negedge <= 1'b1;
                end
                default:
                    phase          <= 2'd0;
            endcase
        end
    end


    //
    // RESET, synchronized to the falling edge of CLK
    //
    initial reset = 1'b1;

    always_ff @(posedge clock) begin
        if (clk_ce_negedge)
            reset <= ~res_n;
    end


    //
    // READY
    //
    // With async_n low, going ready takes two stages: a rising edge of CLK,
    // then the falling edge after it. Going not ready takes only the falling
    // edge in either mode.
    //
    wire    bus_ready = (rdy1 & ~aen1_n) | (rdy2 & ~aen2_n);
    logic   bus_ready_ff = 1'b0;

    initial ready = 1'b0;

    always_ff @(posedge clock) begin
        if (clk_ce_posedge)
            bus_ready_ff <= bus_ready;
    end

    always_ff @(posedge clock) begin
        if (clk_ce_negedge)
            ready <= bus_ready & (async_n | bus_ready_ff);
    end

endmodule
