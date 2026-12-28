//
// Diskette adapter with the two drives on an SD card: the ports, the controller's commands,
// DMA, and what ends up on the card.
//
//   ./run_tests.sh diskette_adapter
//
// The bench stands in for the BIOS, the DMA controller and the SD card. The card checks the
// commands that it gets, and answers the way the SD specification says. The delays of the
// card and of the heads are shortened.
//

`timescale 1ns/1ps

module diskette_adapter_tb;

    logic           clock = 1'b0;
    logic           reset = 1'b1;
    always #10 clock = ~clock;

    // The slot
    logic   [9:0]   a = 10'h3FF;
    logic   [7:0]   d = 8'hFF;
    wire    [7:0]   d_out;
    wire            d_oe;
    logic           aen = 1'b0, ior_n = 1'b1, iow_n = 1'b1, reset_drv = 1'b1;
    logic           t_c = 1'b0, dack2_n = 1'b1;
    wire            drq2, irq6, irq6_oe;

    wire    [4:1]   drive_select_n, motor_enable_n;
    wire            step_n, direction_n, select_head_1_n, write_protect_n, track_0_n;
    wire    [6:0]   track;
    wire    [7:0]   sectors, sector, buffer_wdata, buffer_rdata;
    wire    [8:0]   buffer_address;
    wire            start, write_sector, busy, done, error, buffer_write, ready;
    wire            sd_power_n, sd_sck, sd_cs_n, sd_mosi;
    logic           sd_miso = 1'b1;

    diskette_adapter #(.BYTE_CLOCKS(20), .STEP_CLOCKS(200)) dut (
        .p2_write_protect_n (write_protect_n),
        .p2_track_0_n       (track_0_n),
        .j1_write_protect_n (1'b1),
        .j1_track_0_n       (1'b1),
        .d_in               (d_oe ? d_out : d),
        .*
    );

    sd_diskette #(.CLOCKS_PER_MS(100)) drives (
        .drive_select_n     (drive_select_n[2:1]),
        .*
    );

    int errors = 0;

    task check(input string what, input int got, input int expected);
        if (got !== expected) begin
            $display("FAIL: %s: %0h, expected %0h", what, got, expected);
            errors++;
        end
    endtask


    //
    // The SD card
    //
    localparam  BLOCKS = 6144;
    localparam  A_START = 2048, B_START = 4096;

    logic   [7:0]   card [0:BLOCKS*512-1];
    bit             card_in = 1'b1;
    bit             byte_addressed = 1'b0;      // a card of 2 GB or less
    bit             refuse_data = 1'b0;

    byte unsigned   reply [$];
    byte unsigned   frame [0:5];
    int             frame_bytes = 0;
    bit             spi_mode = 1'b0, started = 1'b0, app = 1'b0;
    int             start_tries = 0;
    int             receive = -1;               // where the data of a write is in its block
    int             write_block = 0;
    int             reads = 0, writes = 0;

    function byte unsigned pattern(input int address);
        return 8'((address * 167) ^ (address >> 8) * 59 ^ (address >> 16) * 13);
    endfunction

    task card_command;
        int number, argument, block;
        number   = frame[0] & 8'h3F;
        argument = {frame[1], frame[2], frame[3], frame[4]};
        block    = byte_addressed ? argument / 512 : argument;
        reply.push_back(8'hFF);
        if (number == 0) begin
            check("CRC of CMD0", frame[5], 8'h95);
            spi_mode = 1; started = 0; start_tries = 0;
            reply.push_back(8'h01);
        end
        else if (!spi_mode) ;                   // a card in its own mode says nothing here
        else case (number)
            8: begin
                check("argument of CMD8", argument, 32'h1AA);
                check("CRC of CMD8", frame[5], 8'h87);
                reply = {reply, 8'h01, 8'h00, 8'h00, 8'h01, 8'hAA};
            end
            55: reply.push_back(started ? 8'h00 : 8'h01);
            41: begin
                check("CMD55 comes before ACMD41", app, 1);
                check("HCS", argument, 32'h40000000);
                started = (start_tries == 2);
                start_tries++;
                reply.push_back(started ? 8'h00 : 8'h01);
            end
            58: reply = {reply, 8'h00, byte_addressed ? 8'h80 : 8'hC0, 8'hFF, 8'h80, 8'h00};
            16: begin
                check("block size", argument, 512);
                reply.push_back(8'h00);
            end
            17: begin
                if (byte_addressed) check("byte address", argument % 512, 0);
                reads++;
                reply = {reply, 8'h00, 8'hFF, 8'hFF, 8'hFE};
                for (int i = 0; i < 512; i++) reply.push_back(card[block*512 + i]);
                reply = {reply, 8'h12, 8'h34};
            end
            24: begin
                writes++;
                write_block = block;
                receive = -2;
                reply.push_back(8'h00);
            end
            default: check("unknown command", number, -1);
        endcase
        app = (number == 55);
    endtask

    int             bits = 0;
    logic   [7:0]   in_byte, out_byte = 8'hFF;

    always @(posedge sd_power_n) begin
        spi_mode = 0; started = 0;
        reply.delete();
    end

    always @(posedge sd_cs_n) begin
        bits = 0; frame_bytes = 0; receive = -1;
        reply.delete();
        out_byte = 8'hFF;
        sd_miso <= 1'b1;
    end

    always @(posedge sd_sck) if (!sd_cs_n && !sd_power_n && card_in) begin
        in_byte = {in_byte[6:0], sd_mosi};
        bits++;
        if (bits == 8) begin
            bits = 0;
            if (receive == -2) begin
                if (in_byte == 8'hFE) receive = 0;
            end
            else if (receive >= 0) begin
                if (receive < 512 && !refuse_data) card[write_block*512 + receive] = in_byte;
                receive++;
                if (receive == 514) begin
                    receive = -1;
                    reply = {reply, refuse_data ? 8'hED : 8'hE5};
                    for (int i = 0; i < 20; i++) reply.push_back(8'h00);
                end
            end
            else if (frame_bytes != 0 || in_byte[7:6] == 2'b01) begin
                frame[frame_bytes] = in_byte;
                frame_bytes++;
                if (frame_bytes == 6) begin
                    frame_bytes = 0;
                    card_command;
                end
            end
            out_byte = (reply.size() != 0) ? reply.pop_front() : 8'hFF;
        end
    end

    // The output changes 14 ns after the clock falls, the slowest that a card may be
    always @(negedge sd_sck)
        sd_miso <= #14 (sd_cs_n || !card_in) ? 1'b1 : out_byte[7 - bits];

    task make_card(input bit protect);
        string magic = "PCXTDISK";
        for (int i = 0; i < BLOCKS*512; i++) card[i] = pattern(i);
        for (int i = 0; i < 8; i++) card[i] = magic[i];
        card[8] = 1;
        // Drive A: 360 KB. Drive B: 160 KB
        {card[16], card[17], card[18], card[19]} = {protect ? 8'd3 : 8'd1, 8'd40, 8'd2, 8'd9};
        {card[20], card[21], card[22], card[23]} = {8'(A_START), 8'(A_START >> 8), 16'd0};
        {card[24], card[25], card[26], card[27]} = {8'd1, 8'd40, 8'd1, 8'd8};
        {card[28], card[29], card[30], card[31]} = {8'(B_START), 8'(B_START >> 8), 16'd0};
    endtask

    function int block_a(input int c, input int h, input int r);
        return A_START + (c * 2 + h) * 9 + r - 1;
    endfunction


    //
    // Bus cycles, as the 8088 and the 8237A make them
    //
    // One process does the cycles, and another one the commands with nine bytes. Verilator
    // copies a task into every place that calls it, and compiling that would take minutes.
    int     bus_port, bus_data;
    bit     bus_write;
    event   bus_go, bus_done;

    always @(bus_go) begin
        @(posedge clock) a <= 10'(bus_port);
        if (bus_write) d <= 8'(bus_data);
        repeat (5) @(posedge clock);
        if (bus_write) iow_n <= 1'b0;
        else           ior_n <= 1'b0;
        repeat (20) @(posedge clock);
        if (!bus_write) bus_data = d_oe ? int'(d_out) : -1;
        iow_n <= 1'b1; ior_n <= 1'b1;
        @(posedge clock) a <= 10'h3FF; d <= 8'hFF;
        repeat (20) @(posedge clock);
        -> bus_done;
    end

    task out(input int port, input int value);
        bus_port = port; bus_data = value; bus_write = 1;
        -> bus_go;
        @(bus_done);
    endtask

    task in(input int port, output int value);
        bus_port = port; bus_write = 0;
        -> bus_go;
        @(bus_done);
        value = bus_data;
    endtask

    localparam  TO_MEMORY = 1, FROM_MEMORY = 2, VERIFY = 0;

    logic   [7:0]   memory [0:9215];
    int             dma_mode = TO_MEMORY, dma_count = 0, dma_moved = 0;

    always @(posedge clock) if (drq2 && dma_count != 0) begin
        repeat (10) @(posedge clock);
        aen <= 1'b1; a <= 10'(dma_moved); dack2_n <= 1'b0;
        repeat (10) @(posedge clock);
        if (dma_mode == TO_MEMORY)   ior_n <= 1'b0;
        if (dma_mode == FROM_MEMORY) begin iow_n <= 1'b0; d <= memory[dma_moved]; end
        repeat (10) @(posedge clock);
        t_c <= (dma_count == 1);
        repeat (20) @(posedge clock);
        if (dma_mode == TO_MEMORY) memory[dma_moved] = d_oe ? d_out : 8'hxx;
        ior_n <= 1'b1; iow_n <= 1'b1; t_c <= 1'b0;
        dma_moved++; dma_count--;
        repeat (5) @(posedge clock);
        dack2_n <= 1'b1; aen <= 1'b0; a <= 10'h3FF; d <= 8'hFF;
        repeat (5) @(posedge clock);
    end


    //
    // The controller, as the BIOS uses it
    //
    int     result [0:6];
    int     results;

    int     send_data, send_msr;
    event   send_go, send_done, results_go, results_done;

    always @(send_go) begin
        for (int i = 0; i < 1000; i++) begin
            in('h3F4, send_msr);
            if ((send_msr & 'hC0) == 'h80) break;
        end
        check("ready for a command byte", send_msr & 'hC0, 'h80);
        out('h3F5, send_data);
        -> send_done;
    end

    task send(input int value);
        send_data = value;
        -> send_go;
        @(send_done);
    endtask

    task wait_int(input string what);
        for (int i = 0; i < 3000000 && !(irq6 && irq6_oe); i++) @(posedge clock);
        check({what, ": IRQ6"}, irq6 & irq6_oe, 1);
    endtask

    int     results_msr;

    always @(results_go) begin
        results = 0;
        forever begin
            in('h3F4, results_msr);
            if ((results_msr & 'h10) == 0 || results == 7) break;
            check("result ready", results_msr & 'hC0, 'hC0);
            in('h3F5, result[results]);
            results++;
        end
        check("not busy after the results", results_msr & 'hD0, 'h80);
        -> results_done;
    end

    task get_results;
        -> results_go;
        @(results_done);
    endtask

    task sense_interrupt(input string what, input int st0, input int pcn);
        send('h08);
        get_results;
        check({what, ": ST0"}, result[0], st0);
        check({what, ": number of results"}, results, pcn < 0 ? 1 : 2);
        if (pcn >= 0) check({what, ": track"}, result[1], pcn);
    endtask

    task seek(input int unit, input int c);
        send('h0F); send(unit); send(c);
        wait_int("seek");
        sense_interrupt("seek", 'h20 | unit, c);
    endtask

    task recalibrate(input int unit);
        send('h07); send(unit);
        wait_int("recalibrate");
        sense_interrupt("recalibrate", 'h20 | unit, 0);
    endtask

    int     nine [0:8];
    string  nine_name;
    event   nine_go, nine_done;

    always @(nine_go) begin
        for (int i = 0; i < 9; i++) send(nine[i]);
        wait_int(nine_name);
        get_results;
        -> nine_done;
    end

    task transfer(input string what, input int command, input int unit,
                  input int c, input int h, input int r, input int eot,
                  input int mode, input int bytes, input int st0, input int st1, input int st2);
        dma_mode = mode; dma_count = bytes; dma_moved = 0;
        nine = '{command, unit | h << 2, c, h, r, 2, eot, 'h2A, 'hFF};
        nine_name = what;
        -> nine_go;
        @(nine_done);
        check({what, ": number of results"}, results, 7);
        check({what, ": INT is gone"}, irq6, 0);
        check({what, ": ST0"}, result[0], st0);
        check({what, ": ST1"}, result[1], st1);
        check({what, ": ST2"}, result[2], st2);
        dma_count = 0;
    endtask

    task next_id(input string what, input int c, input int h, input int r);
        check({what, ": next C"}, result[3], c);
        check({what, ": next H"}, result[4], h);
        check({what, ": next R"}, result[5], r);
        check({what, ": N"}, result[6], 2);
    endtask

    task compare(input string what, input int block, input int bytes);
        int wrong = 0;
        for (int i = 0; i < bytes; i++) if (memory[i] !== card[block*512 + i]) wrong++;
        check({what, ": bytes that differ"}, wrong, 0);
        check({what, ": bytes moved"}, dma_moved, bytes);
    endtask

    task reset_controller(input int value);
        out('h3F2, value & ~4);
        out('h3F2, value | 4);
        wait_int("reset");
    endtask

    int value;

    initial begin
        make_card(0);
        repeat (20) @(posedge clock);
        reset     = 1'b0;
        reset_drv = 1'b0;
        repeat (20) @(posedge clock);

        // Bus
        check("DRQ2 at the start", drq2, 0);
        check("IRQ6 driver at the start", irq6_oe, 0);
        in('h3E4, value); check("3E4h is not on this card", value, -1);
        in('h3F8, value); check("3F8h is not on this card", value, -1);
        in('h3F2, value); check("3F2h cannot be read", value, 'hFF);
        out('h3F2, 'h1C); check("motor A", motor_enable_n, 4'b1110);
        check("drive A", drive_select_n, 4'b1110);
        out('h3F2, 'h2D); check("drive B", drive_select_n, 4'b1101);
        out('h3F2, 'h4E); check("drive C", drive_select_n, 4'b1011);
        out('h3F2, 'h8F); check("drive D", drive_select_n, 4'b0111);
        out('h3F2, 'h1D); check("drive B without its motor", drive_select_n, 4'b1111);
        out('h3F2, 'h0C);

        // Reset: the BIOS asks once, others ask until there is nothing left
        reset_controller('h1C);
        sense_interrupt("reset", 'hC0, 0);
        check("INT is gone after one", irq6, 0);
        sense_interrupt("reset", 'hC1, 0);
        sense_interrupt("reset", 'hC2, 0);
        sense_interrupt("reset", 'hC3, 0);
        sense_interrupt("nothing left", 'h80, -1);
        reset_controller('h1C);
        sense_interrupt("reset", 'hC0, 0);
        send('h03); send('hCF); send('h02);

        // Heads
        recalibrate(0);
        seek(0, 34);
        check("the head is there", track, 34);
        send('h04); send(0); get_results; check("ST3 away from track 0", result[0], 'h20);
        recalibrate(0);
        check("and back", track, 0);
        send('h04); send(4); get_results; check("ST3 at track 0", result[0], 'h34);

        // Reading
        transfer("boot sector", 'hE6, 0, 0, 0, 1, 8, TO_MEMORY, 512, 0, 0, 0);
        compare("boot sector", A_START, 512);
        next_id("boot sector", 0, 0, 2);
        check("card is ready", ready, 1);
        transfer("8 sectors", 'hE6, 0, 0, 0, 1, 8, TO_MEMORY, 4096, 0, 0, 0);
        compare("8 sectors", A_START, 4096);
        next_id("8 sectors", 0, 1, 1);
        seek(0, 39);
        transfer("both sides", 'hE6, 0, 39, 0, 1, 9, TO_MEMORY, 9216, 4, 0, 0);
        compare("both sides", block_a(39, 0, 1), 9216);
        next_id("both sides", 40, 0, 1);
        transfer("past the end", 'h66, 0, 39, 1, 9, 9, TO_MEMORY, 1024, 'h44, 'h80, 0);
        next_id("past the end", 40, 1, 1);
        transfer("part of a sector", 'hE6, 0, 39, 0, 5, 9, TO_MEMORY, 100, 0, 0, 0);
        compare("part of a sector", block_a(39, 0, 5), 100);
        transfer("verify", 'hE6, 0, 39, 1, 3, 9, VERIFY, 1024, 4, 0, 0);
        check("verify: bytes", dma_moved, 1024);
        next_id("verify", 39, 1, 5);
        transfer("sector 10", 'hE6, 0, 39, 0, 10, 10, TO_MEMORY, 512, 'h40, 'h04, 0);
        transfer("wrong track", 'hE6, 0, 5, 0, 1, 9, TO_MEMORY, 512, 'h40, 'h04, 'h10);
        send('h4A); send(4); wait_int("read ID"); get_results;
        check("read ID: ST0", result[0], 4);
        check("read ID: C", result[3], 39);
        check("read ID: H", result[4], 1);
        send('h1F); get_results; check("unknown command", result[0], 'h80);

        // Writing
        seek(0, 7);
        for (int i = 0; i < 1024; i++) memory[i] = 8'(i * 7 + (i >> 8) + 3);
        transfer("write", 'hC5, 0, 7, 1, 4, 9, FROM_MEMORY, 1024, 4, 0, 0);
        compare("write", block_a(7, 1, 4), 1024);
        next_id("write", 7, 1, 6);
        check("the sector before", card[block_a(7, 1, 4)*512 - 1],
                                   pattern(block_a(7, 1, 4)*512 - 1));
        check("the sector after", card[block_a(7, 1, 6)*512], pattern(block_a(7, 1, 6)*512));
        transfer("read it back", 'hE6, 0, 7, 1, 4, 9, TO_MEMORY, 1024, 4, 0, 0);
        compare("read it back", block_a(7, 1, 4), 1024);
        transfer("short write", 'hC5, 0, 7, 0, 2, 9, FROM_MEMORY, 10, 0, 0, 0);
        check("short write: last byte", card[block_a(7, 0, 2)*512 + 9], memory[9]);
        check("short write: zeros", card[block_a(7, 0, 2)*512 + 10], 0);
        check("short write: end", card[block_a(7, 0, 2)*512 + 511], 0);

        // Formatting 9 sectors
        for (int i = 0; i < 9; i++)
            {memory[i*4], memory[i*4+1], memory[i*4+2], memory[i*4+3]} =
                {8'd7, 8'd0, 8'(i + 1), 8'd2};
        dma_mode = FROM_MEMORY; dma_count = 4096; dma_moved = 0;
        send('h4D); send(0); send(2); send(9); send('h50); send('hF6);
        wait_int("format"); get_results;
        check("format: ST0", result[0], 0);
        check("format: bytes of DMA", dma_moved, 36);
        dma_count = 0;
        value = 0;
        for (int i = 0; i < 9*512; i++) if (card[block_a(7, 0, 1)*512 + i] !== 8'hF6) value++;
        check("format: bytes that differ", value, 0);
        check("format: the other side", card[block_a(7, 1, 1)*512],
                                        pattern(block_a(7, 1, 1)*512));

        // Drive B has one side, and its own head
        out('h3F2, 'h3D);
        recalibrate(1);
        seek(1, 2);
        transfer("drive B", 'hE6, 1, 2, 0, 8, 8, TO_MEMORY, 512, 1, 0, 0);
        compare("drive B", B_START + 2*8 + 7, 512);
        transfer("side 1 of drive B", 'hE6, 1, 2, 1, 1, 8, TO_MEMORY, 512, 'h45, 'h01, 0);
        out('h3F2, 'h1C);
        check("the head of drive A stays", track, 7);

        // A reset in the middle of a read
        dma_count = 0;
        send('hE6); send(0); send(7); send(0); send(1); send(2); send(9); send('h2A); send('hFF);
        repeat (2000) @(posedge clock);
        reset_controller('h1C);
        sense_interrupt("reset", 'hC0, 0);
        recalibrate(0);
        transfer("after a reset", 'hE6, 0, 0, 0, 3, 9, TO_MEMORY, 512, 0, 0, 0);
        compare("after a reset", block_a(0, 0, 3), 512);

        // No motor, no drive
        out('h3F2, 'h0C);
        send('h07); send(0); wait_int("no motor");
        sense_interrupt("no motor", 'h70, 0);
        transfer("no motor", 'hE6, 0, 0, 0, 1, 9, TO_MEMORY, 512, 'h40, 'h01, 0);
        out('h3F2, 'h1C);

        // The card refuses the data
        refuse_data = 1;
        transfer("card error", 'hC5, 0, 0, 0, 1, 9, FROM_MEMORY, 512, 'h40, 'h20, 'h20);
        refuse_data = 0;
        transfer("after the error", 'hE6, 0, 0, 0, 1, 9, TO_MEMORY, 512, 0, 0, 0);
        compare("after the error", A_START, 512);

        // Another card, write-protected, of the kind that counts in bytes
        make_card(1);
        byte_addressed = 1; spi_mode = 0;
        transfer("changed card", 'hE6, 0, 0, 0, 1, 9, TO_MEMORY, 512, 'h40, 'h20, 'h20);
        transfer("changed card, again", 'hE6, 0, 0, 1, 2, 9, TO_MEMORY, 512, 4, 0, 0);
        compare("changed card", block_a(0, 1, 2), 512);
        transfer("protected", 'hC5, 0, 0, 0, 1, 9, FROM_MEMORY, 512, 'h40, 'h02, 0);
        send('h04); send(0); get_results; check("ST3 protected", result[0], 'h78);

        // No card. The second access must not wait for ever
        card_in = 0; sd_miso = 1;
        transfer("no card", 'hE6, 0, 0, 0, 1, 9, TO_MEMORY, 512, 'h40, 'h20, 'h20);
        transfer("no card, again", 'hE6, 0, 0, 0, 1, 9, TO_MEMORY, 512, 'h40, 'h01, 0);
        check("not ready", ready, 0);
        card_in = 1; spi_mode = 0;
        repeat (400000) @(posedge clock);
        check("ready again by itself", ready, 1);

        if (errors == 0) $display("RESULT: PASS (%0d reads and %0d writes of the card)", reads, writes);
        else             $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #1s;
        $display("FAIL: timeout");
        $display("RESULT: FAIL");
        $finish;
    end

endmodule
