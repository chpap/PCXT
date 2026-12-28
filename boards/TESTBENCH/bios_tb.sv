//
// Nexys A7 top level running the IBM BIOS from the ROMs on sheet 7.
//
//   ./run_bios_tb.sh
//
// Prints every I/O access and memory write the BIOS makes, and says where it ends
// up. "near" is the last ROM read, which the 8088's prefetch puts a few bytes past
// the instruction. A loop of repeated accesses is printed once with a count.
//
// The self-test polls the 8253 for 65,536 rounds before it gives up, which is 0.8 s
// of PC time and minutes of simulation. After POLL_LIMIT rounds this bench sets the
// 8088's loop counter to 1, so that the BIOS gives up at once. +full turns that off.
//

`timescale 1ns/1ps

module bios_tb #(
    parameter   XU33_FILE = "5700051.u33.mem"   // run_bios_tb.sh can change it
);

    localparam  POLL_LIMIT = 100;

    logic       clk100 = 1'b0;
    wire [3:0]  led;

    nexys_a7_top #(
        .PWR_GOOD_BITS  (6),
        .XU33_FILE      (XU33_FILE)
    ) dut (
        .CLK100MHZ  (clk100),
        .CPU_RESETN (1'b1),
        .LED        (led)
    );

    always #5 clk100 = ~clk100;

    // The BIOS and BASIC images as one, to check every ROM read
    logic [7:0] rom [0:65535];

    initial begin
        for (int i = 0; i < 65536; i++) rom[i] = 8'hFF;
        $readmemh(dut.XU29_FILE, rom, 16'h6000, 16'h7FFF);
        $readmemh(dut.XU30_FILE, rom, 16'h8000, 16'h9FFF);
        $readmemh(dut.XU31_FILE, rom, 16'hA000, 16'hBFFF);
        $readmemh(dut.XU32_FILE, rom, 16'hC000, 16'hDFFF);
        $readmemh(XU33_FILE, rom, 16'hE000, 16'hFFFF);
    end

    int             errors = 0;
    int             clk_count = 0;      // 4.77 MHz clocks since RESET
    int             rom_reads = 0;
    int             polls = 0;
    logic           in_ram = 0;         // ended at a memory write, not at a halt
    logic [19:0]    fetch_a = 0;        // last ROM read
    logic           p_memr_n = 1, p_memw_n = 1, p_ior_n = 1, p_iow_n = 1, p_clk88 = 0;
    logic [19:0]    p_a = 0;
    logic [7:0]     p_d_in = 0, p_d_out = 0;

    // BIOS bytes read so far. The checksum reads all of them.
    logic [8191:0]  bios_seen = '0;

    string          history [$];        // lines of the last three accesses
    int             repeats = 0;

    task flush();
        if (repeats > 0)
            $display("              ... and %0d more accesses that repeat the last %0d lines", repeats, history.size());
        repeats = 0;
    endtask

    task access(input string kind, input logic [15:0] port, input logic [7:0] data);
        string line;
        line = $sformatf("%s %03Xh %s %02Xh", kind, port, kind == "OUT" ? "<-" : "->", data);
        for (int i = 0; i < history.size(); i++)
            if (history[i] == line) begin
                repeats++;
                return;
            end
        flush();
        $display("%9.1f us  %s   near %05Xh", clk_count * 0.2095238, line, fetch_a);
        history.push_back(line);
        if (history.size() > 3) void'(history.pop_front());
    endtask

    always @(posedge dut.clock) begin
        p_clk88 <= dut.clk88;
        if (dut.pc_reset) begin
            clk_count <= 0;
            {p_memr_n, p_memw_n, p_ior_n, p_iow_n} <= 4'hF;
        end
        else begin
            if (dut.clk88 && !p_clk88) clk_count <= clk_count + 1;

            {p_memr_n, p_memw_n, p_ior_n, p_iow_n} <=
                {dut.sb3_memr_n, dut.sb3_memw_n, dut.sb3_ior_n, dut.sb3_iow_n};
            p_a     <= dut.a;
            p_d_in  <= dut.u_sb3.d_in;
            p_d_out <= dut.sb3_d;

            if (!p_memr_n && dut.sb3_memr_n && p_a[19:16] == 4'hF) begin
                rom_reads <= rom_reads + 1;
                fetch_a   <= p_a;
                if (p_a[15:13] == 3'b111) bios_seen[p_a[12:0]] <= 1'b1;
                if (p_d_in !== rom[p_a[15:0]]) begin
                    errors++;
                    if (errors < 10)
                        $display("FAIL: ROM read at %05Xh gave %02Xh, expected %02Xh",
                                 p_a, p_d_in, rom[p_a[15:0]]);
                end
            end
            if (!p_memw_n && dut.sb3_memw_n && errors < 10)
                $display("%9.1f us  memory write %05Xh <- %02Xh", clk_count * 0.2095238, p_a, p_d_out);
            if (!p_iow_n && dut.sb3_iow_n) access("OUT", p_a[15:0], p_d_out);
            if (!p_ior_n && dut.sb3_ior_n) begin
                access("IN ", p_a[15:0], p_d_in);
                polls <= polls + 1;
                if (polls == POLL_LIMIT && !$test$plusargs("full")) begin
                    flush();
                    $display("              bench: ending the poll loop early (CX = 1)");
                    dut.u_sb3.u3_8088.u_eu_core.eu_register_cx <= 16'd1;
                end
            end
        end
    end

    initial begin
        wait (dut.pwr_good);
        wait (dut.pc_reset);
        wait (!dut.pc_reset);
        // Halt status on S2-S0, or the first memory write: the BIOS turns to the RAM
        // once the CPU, ROM, timer and DMA register tests have passed
        wait (dut.s_n == 3'b011 || !dut.sb3_memw_n);
        in_ram = !dut.sb3_memw_n;
        repeat (100) @(posedge dut.clock);
        flush();
        $display("%9.1f us  %s, last ROM read %05Xh", clk_count * 0.2095238,
                 in_ram ? "first memory write" : "8088 halted", fetch_a);
        $display("%0d ROM reads, %0d wrong; %0d of the 8192 BIOS bytes were read",
                 rom_reads, errors, $countones(bios_seen));
        if (errors == 0 && &bios_seen && in_ram)
            $display("RESULT: PASS (the BIOS passed its tests up to the RAM)");
        else
            $display("RESULT: FAIL");
        $finish;
    end

    initial begin
        #2_000_000_000;
        flush();
        $display("RESULT: FAIL, the BIOS neither halted nor wrote to memory in 2 s, last ROM read %05Xh", fetch_a);
        $finish;
    end

endmodule
