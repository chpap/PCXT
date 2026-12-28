//
// DRAM16KX1
// 16K X 1 DYNAMIC RAM, LIKE THE 4116 CHIPS OF THE IBM 5150
//
// The 14 address bits come in two halves on the same seven pins: the row when
// ras_n falls, and the column when cas_n falls while ras_n is low.
//
//   Read          we_n high when cas_n falls. The bit is on dout until cas_n rises,
//                 even if ras_n rises first.
//   Early write   we_n low when cas_n falls. din is taken at that moment, and dout
//                 stays off.
//   Late write    we_n falls after cas_n. din is taken when we_n falls, and dout
//                 keeps the bit read before.
//   Refresh       ras_n falls and rises without cas_n. It does nothing here.
//
// The 3-state output is split into dout and dout_oe, since FPGAs have no internal
// 3-state buses: where the real output would float, dout_oe is low and whatever
// merges the bus must ignore dout.
//
// ras_n, cas_n and we_n are signals here, not FPGA clocks: clock samples them and
// their edges are detected, so each of their levels must last at least one period
// of clock, and all inputs must be synchronous to clock. dout is valid from the
// clock edge that first sees cas_n low.
//
// The bits are in block RAM, which does not forget: a board that never refreshes
// still works here, and would not with real chips. One chip is one 18 Kb block RAM.
//

module dram16kx1 (
    input   logic           clock,
    input   logic           ras_n,      // pin 4
    input   logic           cas_n,      // pin 15
    input   logic           we_n,       // pin 3
    input   logic   [6:0]   a,          // A6..A0
    input   logic           din,        // pin 2
    output  logic           dout,       // pin 14
    output  logic           dout_oe     // dout is driving
);

    (* ram_style = "block" *)
    logic           mem [0:16383];

    logic           prev_ras_n = 1'b1;
    logic           prev_we_n  = 1'b1;
    logic           selected   = 1'b0;  // cas_n fell while ras_n was low
    logic           reading    = 1'b0;
    logic   [6:0]   row;
    logic   [6:0]   column;

    logic           cas_falls;
    logic           write;
    logic   [13:0]  address;

    assign cas_falls = ~cas_n & ~ras_n & ~selected & ~prev_ras_n;
    assign write     = ~we_n & (cas_falls | (selected & ~cas_n & ~ras_n & prev_we_n));
    assign address   = {row, selected ? column : a};

    always_ff @(posedge clock) begin
        prev_ras_n <= ras_n;
        prev_we_n  <= we_n;

        if (~ras_n & prev_ras_n)
            row <= a;

        if (cas_n) begin
            selected <= 1'b0;
            reading  <= 1'b0;
        end
        else if (cas_falls) begin
            selected <= 1'b1;
            reading  <= we_n;
            column   <= a;
        end
    end

    always_ff @(posedge clock) begin
        if (write)
            mem[address] <= din;
        if (cas_falls)
            dout <= mem[address];
    end

    assign dout_oe = reading & ~cas_n;

endmodule
