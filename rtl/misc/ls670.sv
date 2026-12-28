//
// LS670
// 74LS670-LIKE 4-BY-4 REGISTER FILE, 3-STATE OUTPUTS
//
// Four words of four bits, with separate write and read addresses that can be
// used at the same time.
//
//   gw_n low    word {wb, wa} follows d, and keeps it when gw_n rises
//   gr_n low    q drives word {rb, ra}
//
// The real part has no clock. Here the words live in flip-flops instead of
// inferred latches, so they time cleanly on an FPGA. Reading the word being
// written still passes d through to q combinationally, as on the real part. All
// inputs must be synchronous to clock, and gw_n must be low across at least one
// rising edge. If d or the write address changes on the same edge that raises
// gw_n, the values from before the edge are the ones used.
//
// The 3-state outputs are split into q and q_oe, since FPGAs have no internal
// 3-state buses: where the real outputs would float, q_oe is low and whatever
// merges the bus must ignore q.
//
// There is no reset, as on the real part: a word is unknown until written.
//

module ls670 (
    input   logic           clock,

    // Write port
    input   logic           gw_n,       // pin 12, write enable
    input   logic           wa,         // pin 14, write address, least significant
    input   logic           wb,         // pin 13, write address, most significant
    input   logic   [3:0]   d,          // D4..D1

    // Read port
    input   logic           gr_n,       // pin 11, read enable
    input   logic           ra,         // pin 5,  read address, least significant
    input   logic           rb,         // pin 4,  read address, most significant
    output  logic   [3:0]   q,          // Q4..Q1
    output  logic           q_oe        // q is driving the bus
);

    logic   [3:0]   words [0:3];

    always_ff @(posedge clock) begin
        if (~gw_n)
            words[{wb, wa}] <= d;
    end

    wire    pass_through = ~gw_n & ({wb, wa} == {rb, ra});

    assign q    = pass_through ? d : words[{rb, ra}];
    assign q_oe = ~gr_n;

endmodule
