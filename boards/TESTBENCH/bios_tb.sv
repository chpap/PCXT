//
// Nexys A7 top level running the IBM BIOS from the ROMs on sheet 7.
//
//   ./run_bios_tb.sh
//
// Prints every I/O access the BIOS makes, and says where it ends up. "near" is the
// last ROM read, which the 8088's prefetch puts a few bytes past the instruction. A
// loop of repeated accesses is printed once with a count. Memory accesses between two
// lines are printed as a total for each area. Every read from ROM and RAM is checked.
//
// The bench keeps what the BIOS writes to the two display buffers, and prints the text at
// the end. It also saves the last whole picture on the VGA pins as vga.ppm in the build
// directory.
//
// +ms=N stops after N ms of PC time (default 20000).
//
// +sw=XXXX sets the slide switches, in hex: the low byte is DIP switch block 1 and the
// high byte is block 2, with 1 for ON. The default, 1FC3, is a board with 64 KB of RAM,
// a monochrome display, no diskette drives and no RAM in the slots. There is no keyboard.
//

`timescale 1ns/1ps

module bios_tb #(
    parameter   XU33_FILE = "5700051.u33.mem"   // run_bios_tb.sh can change it
);

    logic       clk100 = 1'b0;
    wire [3:0]  led;
    logic [15:0] sw = 16'h1FC3;
    wire [3:0]  vga_r, vga_g, vga_b;
    wire        vga_hs, vga_vs;

    initial void'($value$plusargs("sw=%h", sw));

    nexys_a7_top #(
        .PWR_GOOD_BITS  (6),
        .XU33_FILE      (XU33_FILE)
    ) dut (
        .CLK100MHZ  (clk100),
        .CPU_RESETN (1'b1),
        .SW         (sw),
        .LED        (led),
        .VGA_R      (vga_r),
        .VGA_G      (vga_g),
        .VGA_B      (vga_b),
        .VGA_HS     (vga_hs),
        .VGA_VS     (vga_vs),
        .AUD_PWM    (),
        .AUD_SD     ()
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
    logic [19:0]    fetch_a = 0;        // last ROM read
    logic           p_memr_n = 1, p_memw_n = 1, p_ior_n = 1, p_iow_n = 1, p_clk88 = 0;
    logic [19:0]    p_a = 0;
    logic [7:0]     p_d_in = 0, p_d_out = 0;

    // BIOS bytes read so far. The checksum reads all of them.
    logic [8191:0]  bios_seen = '0;

    string          history [$];        // lines of the last three accesses
    int             repeats = 0;

    // Memory accesses since the last printed line: writes, then reads
    //   0 to 3  RAM banks, 4  other RAM (none here), 5 and 6  display buffers
    int             mem_count [0:1][0:6];
    logic [19:0]    mem_first [0:1][0:6];
    logic [19:0]    mem_last  [0:1][0:6];
    int             ram_writes = 0, ram_reads = 0;
    logic [7:0]     ram [0:65535];          // what the RAM should hold
    logic [65535:0] ram_known = '0;
    logic [65535:0] ram_read_back = '0;     // read since it was written
    logic [7:0]     screen [0:1][0:3999];   // B0000 and B8000

    initial begin
        for (int i = 0; i < 7; i++) begin mem_count[0][i] = 0; mem_count[1][i] = 0; end
        for (int i = 0; i < 4000; i++) begin screen[0][i] = 0; screen[1][i] = 0; end
    end

    task memory(input logic is_read, input logic [19:0] address);
        int i;
        i = address[19:16] == 0 ? int'(address[15:14]) :
            address[19:15] == 5'b10110 ? 5 : address[19:15] == 5'b10111 ? 6 : 4;
        if (mem_count[is_read][i] == 0) begin
            mem_first[is_read][i] = address;
            mem_last[is_read][i]  = address;
        end
        if (address < mem_first[is_read][i]) mem_first[is_read][i] = address;
        if (address > mem_last[is_read][i])  mem_last[is_read][i]  = address;
        mem_count[is_read][i]++;
    endtask

    task flush();
        if (repeats > 0)
            $display("              ... and %0d more accesses that repeat the last %0d lines", repeats, history.size());
        repeats = 0;
        for (int i = 0; i < 7; i++)
            for (int k = 0; k < 2; k++) begin
                // Only the big ones. The stack and the BIOS's variables would fill pages.
                if (mem_count[k][i] >= 1000)
                    $display("              %0d memory %s in %05Xh-%05Xh", mem_count[k][i],
                             k == 0 ? "writes" : "reads", mem_first[k][i], mem_last[k][i]);
                mem_count[k][i] = 0;
            end
    endtask

    task print_screen(input int which);
        string line;
        logic [7:0] c;
        for (int row = 0; row < 25; row++) begin
            line = "";
            for (int col = 0; col < 80; col++) begin
                c = screen[which][(row * 80 + col) * 2];
                line = {line, c > 8'h20 && c < 8'h7F ? string'(c) : " "};
            end
            for (int i = line.len() - 1; i >= 0 && line[i] == " "; i--) line = line.substr(0, i - 1);
            if (line.len() > 0) $display("  screen %s, line %0d: %s", which == 0 ? "B0000h" : "B8000h", row, line);
        end
    endtask

    //
    // The monitor: 720 x 400, found from the syncs like a real one does. The picture
    // starts 162 pixels after the start of a horizontal sync, and 37 lines after the
    // start of a vertical one.
    //
    logic [11:0]    drawing [0:720*400-1];
    logic [11:0]    picture [0:720*400-1];
    int             pixel = 0, line = 0, pictures = 0;
    logic           p_vga_hs = 1, p_vga_vs = 0;

    always @(posedge dut.vga_clock) begin
        p_vga_hs <= vga_hs;
        p_vga_vs <= vga_vs;
        pixel    <= pixel + 1;
        if (!vga_hs && p_vga_hs) begin
            pixel <= 1;
            line  <= line + 1;
        end
        if (vga_vs && !p_vga_vs) begin
            line     <= 0;
            picture  <= drawing;
            pictures <= pictures + 1;
        end
        if (pixel >= 162 && pixel < 882 && line >= 37 && line < 437)
            drawing[(line - 37) * 720 + pixel - 162] <= {vga_r, vga_g, vga_b};
    end

    task save_picture();
        int file;
        file = $fopen("vga.ppm", "w");
        $fdisplay(file, "P3 720 400 15");
        for (int i = 0; i < 720 * 400; i++)
            $fdisplay(file, "%0d %0d %0d", picture[i][11:8], picture[i][7:4], picture[i][3:0]);
        $fclose(file);
        $display("%0d pictures on the VGA pins, the last one is in vga.ppm", pictures);
    endtask

    task finish(input string how);
        flush();
        $display("%9.1f us  %s, last ROM read %05Xh", clk_count * 0.2095238, how, fetch_a);
        print_screen(0);
        print_screen(1);
        save_picture();
        $display("%0d ROM reads, %0d RAM writes and %0d RAM reads, %0d of the reads wrong",
                 rom_reads, ram_writes, ram_reads, errors);
        $display("%0d of the 8192 BIOS bytes and %0d of the 65536 RAM bytes were read",
                 $countones(bios_seen), $countones(ram_read_back));
        if (errors == 0 && &bios_seen)
            $display("RESULT: PASS (every ROM and RAM read was right)");
        else
            $display("RESULT: FAIL");
        $finish;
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
            p_d_in  <= dut.u_sb3.ad;       // the CPU's own pins: the 8259A is not on D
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
            if (!p_memr_n && dut.sb3_memr_n && p_a[19:16] != 4'hF) begin
                memory(1'b1, p_a);
                if (p_a[19:16] == 4'h0) begin
                    ram_reads <= ram_reads + 1;
                    ram_read_back[p_a[15:0]] <= ram_known[p_a[15:0]];
                    if (ram_known[p_a[15:0]] && p_d_in !== ram[p_a[15:0]]) begin
                        errors++;
                        if (errors < 10)
                            $display("FAIL: RAM read at %05Xh gave %02Xh, expected %02Xh",
                                     p_a, p_d_in, ram[p_a[15:0]]);
                    end
                end
            end
            if (!p_memw_n && dut.sb3_memw_n) begin
                memory(1'b0, p_a);
                if (p_a[19:16] == 4'h0) begin
                    ram_writes <= ram_writes + 1;
                    ram[p_a[15:0]] <= p_d_out;
                    ram_known[p_a[15:0]] <= 1'b1;
                end
                if (p_a[19:16] == 4'hB && p_a[14:0] < 4000) screen[p_a[15]][p_a[11:0]] <= p_d_out;
            end
            if (!p_iow_n && dut.sb3_iow_n) access("OUT", p_a[15:0], p_d_out);
            if (!p_ior_n && dut.sb3_ior_n) access("IN ", p_a[15:0], p_d_in);
        end
    end

    int     limit_ms = 20000;

    initial begin
        void'($value$plusargs("ms=%d", limit_ms));
        wait (dut.pwr_good);
        wait (dut.pc_reset);
        wait (!dut.pc_reset);
        // Halt status on S2-S0
        wait (dut.s_n == 3'b011);
        repeat (100) @(posedge dut.clock);
        finish("8088 halted");
    end

    initial begin
        #1;
        repeat (limit_ms) #1_000_000;
        finish("time limit");
    end

endmodule
