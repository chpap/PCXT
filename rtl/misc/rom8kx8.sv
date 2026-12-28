//
// ROM8KX8
// 8K X 8 MASK ROM, AS IN THE 24-PIN ROM SOCKETS OF THE IBM 5150
//
// The 3-state outputs are split into d and d_oe, since FPGAs have no internal
// 3-state buses: where the real outputs would float, d_oe is low and whatever
// merges the bus must ignore d.
//
// The FPGA's block RAM can only read on a clock edge, so d follows a after one
// period of clock. The enable is combinational, as on the real part. The address
// has to be stable one clock before the data is used, which is far less than the
// 250 ns access time of a real chip.
//
// MEM_FILE is a text file for $readmemh with 8192 bytes, one per line. Make it
// from a binary image with scripts/rom_to_mem.sh. An empty name leaves the
// socket empty: the outputs never drive.
//

module rom8kx8 #(
    parameter               MEM_FILE = ""
) (
    input   logic           clock,
    input   logic           cs_n,       // pin 20
    input   logic   [12:0]  a,
    output  logic   [7:0]   d,
    output  logic           d_oe        // d is driving
);

    generate
        if (MEM_FILE == "") begin : g_empty
            assign d    = 8'hFF;
            assign d_oe = 1'b0;
        end
        else begin : g_rom
            (* rom_style = "block" *)
            logic   [7:0]   mem [0:8191];

            initial $readmemh(MEM_FILE, mem);

            always_ff @(posedge clock)
                d <= mem[a];

            assign d_oe = ~cs_n;
        end
    endgenerate

endmodule
