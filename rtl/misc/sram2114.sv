//
// SRAM2114
// 1K X 4 STATIC RAM, LIKE THE 2114
//
//   cs_n   we_n   io
//   L      H      drives the word at a
//   L      L      takes the word to write
//   H      X      off
//
// The bidirectional data pins are split into the level seen on the bus (io_in),
// the word the RAM puts on it (io_out) and whether it is driving (io_oe), since
// FPGAs have no internal 3-state buses. Where the real pins would float, io_oe is
// low and whatever merges the bus must ignore io_out.
//
// The FPGA's block RAM can only read on a clock edge, so io_out follows a after
// one period of clock. io_oe follows cs_n and we_n after one clock too: like the
// real outputs, the bus holds for a while after the address or cs_n changes, and
// logic that samples it at that moment gets the right word. Whatever drives the
// bus for a write must therefore win over io_oe.
//
// A write happens on every clock that sees cs_n and we_n low, so a and io_in have
// to be stable during all of it, as the real part requires. All inputs must be
// synchronous to clock.
//
// As on the real part, the words are unknown at power-up.
//

module sram2114 (
    input   logic           clock,
    input   logic           cs_n,       // pin 8
    input   logic           we_n,       // pin 10
    input   logic   [9:0]   a,          // A9..A0
    input   logic   [3:0]   io_in,      // I/O4..I/O1
    output  logic   [3:0]   io_out,
    output  logic           io_oe       // io_out is driving
);

    (* ram_style = "block" *)
    logic   [3:0]   mem [0:1023];

    always_ff @(posedge clock) begin
        if (~cs_n & ~we_n)
            mem[a] <= io_in;
        io_out <= mem[a];
        io_oe  <= ~cs_n & we_n;
    end

endmodule
