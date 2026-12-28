// System board sheets 3 and 4 together, running a real 8088 program (sb4_test.S).
//
// The testbench stands in for the other sheets: ROM, RAM, I/O ports, the NMI
// register decode, the 8237A's bus requests and commands, and the NMI sources.
`timescale 1ns / 1ps

module sb4_tb;
    logic clock = 0, core_clock = 0;
    always #5 core_clock = ~core_clock;
    // Blocking, so that both clocks rise in the same time step
    always @(posedge core_clock) clock = ~clock;

    logic       pwr_good = 0;
    logic [7:0] d_in = 0;

    // Sheet 4 inputs
    logic       io_ch_rdy = 1, dack0_brd_n = 1, dma_memr_n = 1;
    logic       hrq_dma_n = 1, hrq_io_ch_n = 1;
    logic       np_int = 0, np_instl_sw = 0, pck_n = 1, io_ch_ck_n = 1;
    logic       enable_io_ck_n = 0;

    wire        clk88, reset, ale, a_oe, d_oe, lock_n, np_npi;
    wire        iow_n, memw_n, ior_n, memr_n;
    wire [2:0]  s_n;
    wire [19:0] a;
    wire [7:0]  d_out;

    wire        dclk, dclk_posedge, dclk_negedge, reset_drv, reset_drv_n, run;
    wire        rdy_n_wait, rdy_to_dma, holda, aen_brd, aen_n, dma_wait_n, dma_aen_n;
    wire        io_ch_ck, nmi;

    sb3 u_sb3 (
        .clock(clock), .core_clock(core_clock), .pwr_good(pwr_good),
        .osc(), .pclk(), .clk88(clk88), .clk88_posedge(), .clk88_negedge(),
        .reset(reset), .dma_wait_n(dma_wait_n), .rdy_n_wait(rdy_n_wait),
        .aen_brd(aen_brd), .aen_n(aen_n), .s_n(s_n), .lock_n(lock_n),
        .nmi(nmi), .irq(8'h00), .np_npi(np_npi),
        .intr_cs_n(1'b1), .xior_n(ior_n), .xiow_n(iow_n), .xa0(a[0]),
        .a(a), .a_oe(a_oe), .ale(ale),
        .d_in(d_in), .d_out(d_out), .d_oe(d_oe),
        .iow_n(iow_n), .memw_n(memw_n), .ior_n(ior_n), .memr_n(memr_n)
    );

    // Port A0h, as sheet 5 decodes it
    wire wrt_nmi_reg_n = iow_n | aen_brd | (a[9:5] != 5'b00101);

    sb4 dut (
        .clock(clock), .clk88(clk88), .clk(clk88),
        .dclk(dclk), .dclk_posedge(dclk_posedge), .dclk_negedge(dclk_negedge),
        .reset(reset), .reset_drv(reset_drv), .reset_drv_n(reset_drv_n), .run(run),
        .io_ch_rdy(io_ch_rdy), .xior_n(ior_n), .xiow_n(iow_n),
        .xmemr_n(memr_n & dma_memr_n), .dack0_brd_n(dack0_brd_n),
        .rdy_n_wait(rdy_n_wait), .rdy_to_dma(rdy_to_dma),
        .s_n(s_n), .lock_n(lock_n), .hrq_dma_n(hrq_dma_n), .hrq_io_ch_n(hrq_io_ch_n),
        .holda(holda), .aen_brd(aen_brd), .aen_n(aen_n),
        .dma_wait_n(dma_wait_n), .dma_aen_n(dma_aen_n),
        .np_npi(np_npi | np_int), .np_instl_sw(np_instl_sw), .pck_n(pck_n),
        .io_ch_ck_n(io_ch_ck_n), .enable_io_ck_n(enable_io_ck_n),
        .xd7(d_out[7]), .wrt_nmi_reg_n(wrt_nmi_reg_n),
        .io_ch_ck(io_ch_ck), .nmi(nmi)
    );

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            if (errors < 30) $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    //
    // Memory and I/O
    //
    logic [7:0] rom [0:65535];
    logic [7:0] ram [0:4095];
    logic [7:0] port_60 = 0;

    always @(posedge core_clock) begin
        if (!memr_n)
            d_in <= (a[19:16] == 4'hF) ? rom[a[15:0]] : ram[a[11:0]];
        else if (!ior_n)
            d_in <= (a[15:0] == 16'h0060) ? port_60 : 8'h5C;
        else
            d_in <= 8'hEE;
    end

    logic        last_memw_n = 1, last_iow_n = 1;
    logic [19:0] last_a = 0;
    logic [7:0]  last_d = 0;
    int          step = 0, passes = 0, nmi_count = 0;

    always @(posedge clock) begin
        last_memw_n <= memw_n;
        last_iow_n  <= iow_n;
        last_a      <= a;
        last_d      <= d_out;
        if (!last_memw_n && memw_n) ram[last_a[11:0]] <= last_d;
        if (!last_iow_n && iow_n)
            case (last_a[15:0])
                16'h0080: step <= int'(last_d);
                16'h0081: begin
                    passes <= passes + 1;
                    check(last_d == 8'(passes + 1), "program lost count of its passes");
                end
                16'h0084: nmi_count <= nmi_count + 1;
                16'h00A0: ;
                default:  check(0, "program read back wrong data");
            endcase
    end

    //
    // Length of the CPU's bus cycles, in CPU clocks from the end of ALE
    // (in T1) to the end of the command (the start of T4): 3 without wait states
    //
    int  clk_count = 0, cycle_start = 0;
    int  shortest [0:3];                        // MEMR, MEMW, IOR, IOW
    int  longest  [0:3];
    bit  measure = 0;
    logic [3:0] last_cmd_n = 4'hF;
    wire  [3:0] cmd_n = {iow_n, ior_n, memw_n, memr_n};

    always @(negedge clk88) clk_count++;
    always @(negedge ale)   cycle_start = clk_count;

    always @(negedge clock) begin
        for (int i = 0; i < 4; i++)
            if (measure && !last_cmd_n[i] && cmd_n[i]) begin
                int n;
                n = clk_count - cycle_start;
                if (n < shortest[i]) shortest[i] = n;
                if (n > longest[i])  longest[i]  = n;
            end
        last_cmd_n = cmd_n;
    end

    //
    // Standing checks
    //
    logic last_aen_brd = 0, last_holda = 0, last_lock_n = 1;
    always @(negedge clock) begin
        if (!reset) begin
            check(aen_n == !aen_brd, "AEN and AEN BRD disagree");
            check(dma_aen_n || (aen_brd && !dma_wait_n), "DMA AEN without AEN and DMA WAIT");
            if (aen_brd && !last_aen_brd)
                check(last_cmd_n == 4'hF && (&cmd_n), "AEN cut off a CPU command");
            if (holda && !last_holda && !(hrq_dma_n && hrq_io_ch_n))
                check(last_lock_n, "HOLDA during a locked instruction");
            check(!aen_brd || (&cmd_n && !a_oe), "CPU drives the bus during DMA");
        end
        last_aen_brd = aen_brd;
        last_holda   = holda;
        last_lock_n  = lock_n;
    end

    //
    // Sequence
    //
    task wait_for_step(input int n);
        int guard;
        guard = 0;
        while (step != n) begin
            @(negedge clock);
            guard++;
            if (guard > 100000) begin
                $display("FAIL: TIMEOUT waiting for step %0d", n);
                $display("RESULT: FAIL");
                $finish;
            end
        end
    endtask

    task run_passes(input int n);
        int target, guard;
        target = passes + n;
        guard = 0;
        while (passes < target) begin
            @(negedge clock);
            guard++;
            if (guard > 400000) begin
                $display("FAIL: TIMEOUT, the program stopped");
                $display("RESULT: FAIL");
                $finish;
            end
        end
    endtask

    task start_measuring;
        @(posedge ale);
        @(posedge ale);
        for (int i = 0; i < 4; i++) begin
            shortest[i] = 1000;
            longest[i]  = 0;
        end
        measure = 1;
    endtask

    // Wait for a level with a limit, counted in clock periods
    `define WAIT_FOR(cond, limit, what) \
        begin \
            waited = 0; \
            while (!(cond) && waited < (limit)) begin @(negedge clock); waited++; end \
            check(cond, what); \
        end

    // One DMA memory read as the 8237A would do it. Returns how many clock periods
    // RDY TO DMA was low.
    task dma_read(input logic refresh, output int not_ready);
        not_ready = 0;
        @(posedge clk88);
        @(negedge clock);
        dack0_brd_n = !refresh;
        @(posedge dclk);
        @(negedge clock);
        dma_memr_n = 0;
        repeat (60) begin
            @(negedge clock);
            if (!rdy_to_dma) not_ready++;
        end
        dma_memr_n  = 1;
        dack0_brd_n = 1;
        repeat (20) @(negedge clock);
    endtask

    int      waited, file, bytes, n, first_clk, saved;
    realtime rise, fall, clk_rise;

    initial begin
        file = $fopen("sb4_test.bin", "rb");
        bytes = (file != 0) ? $fread(rom, file) : 0;
        if (bytes != 65536) begin
            $display("FAIL: cannot read sb4_test.bin");
            $display("RESULT: FAIL");
            $finish;
        end
        for (int i = 0; i < 4096; i++) ram[i] = 8'h00;

        // Reset
        #20000;
        check(reset_drv && !reset_drv_n && run, "reset drivers during reset");
        check(!aen_brd && dma_wait_n && dma_aen_n && !holda, "bus not with the CPU at reset");
        pwr_good = 1;
        @(negedge reset);
        #100;
        check(!reset_drv && reset_drv_n && !run, "reset drivers after reset");

        // DCLK: rises with CLK88, falls 40 ns after it
        @(posedge clk88); clk_rise = $realtime;
        check(dclk, "DCLK does not rise with CLK88");
        @(negedge clk88); fall = $realtime;
        @(negedge dclk);
        check($realtime - fall == 40, "DCLK does not fall 40 ns after CLK88");
        #1 check(dclk_negedge && !dclk_posedge, "no DCLK falling edge enable");
        @(posedge dclk);
        #1 check(dclk_posedge && !dclk_negedge, "no DCLK rising edge enable");
        repeat (50) begin
            @(posedge dclk); rise = $realtime;
            @(negedge dclk); fall = $realtime;
            check(fall - rise >= 80, "DCLK high time under 80 ns");
            @(posedge dclk);
            check($realtime - fall >= 68, "DCLK low time under 68 ns");
        end

        // NMI: a parity error is masked after reset, and gets through once allowed
        wait_for_step(1);
        pck_n = 0;
        #5000;
        check(!nmi && nmi_count == 0, "NMI not masked after reset");
        port_60 = 1;
        wait_for_step(2);
        check(nmi_count == 1, "no NMI for a parity error");
        check(!nmi, "NMI not masked by writing 00h");
        pck_n = 1;

        // 8087 interrupt: only counts with the switch on
        port_60 = 2;
        wait_for_step(3);
        #1000;
        np_int = 1;
        #1000 check(!nmi, "8087 NMI with its switch off");
        np_instl_sw = 1;
        #100 check(nmi, "no 8087 NMI with its switch on");
        `WAIT_FOR(nmi_count == 2, 5000, "8087 NMI not serviced")
        np_int = 0; np_instl_sw = 0;
        #20000;

        // I/O CH CK: a short pulse is latched until ENABLE I/O CK goes high
        check(!io_ch_ck, "I/O CH CK set too early");
        @(negedge clock) io_ch_ck_n = 0;
        repeat (2) @(negedge clock);
        io_ch_ck_n = 1;
        #1000 check(io_ch_ck && dut.u84_8, "I/O CH CK not latched");
        enable_io_ck_n = 1;
        #100 check(!io_ch_ck && !dut.u84_8, "I/O CH CK not cleared");
        @(negedge clock) io_ch_ck_n = 0;
        #100 check(io_ch_ck && !dut.u84_8, "disabled I/O CH CK reached the NMI");
        io_ch_ck_n = 1;
        #100 check(!io_ch_ck, "disabled I/O CH CK was latched");
        enable_io_ck_n = 0;

        // Wait states: none for memory, one for I/O
        port_60 = 3;
        wait_for_step(4);
        port_60 = 4;
        run_passes(1);
        start_measuring;
        run_passes(3);
        measure = 0;
        check(shortest[0] == 3 && longest[0] == 3, "memory read is not 4 clocks");
        check(shortest[1] == 3 && longest[1] == 3, "memory write is not 4 clocks");
        check(shortest[2] == 4 && longest[2] == 4, "I/O read is not 5 clocks");
        check(shortest[3] == 4 && longest[3] == 4, "I/O write is not 5 clocks");
        $display("clocks from ALE to command end: MEMR %0d-%0d MEMW %0d-%0d IOR %0d-%0d IOW %0d-%0d",
                 shortest[0], longest[0], shortest[1], longest[1],
                 shortest[2], longest[2], shortest[3], longest[3]);

        // I/O CH RDY stretches a memory read and an I/O write
        for (int i = 0; i < 2; i++) begin
            if (i == 0) @(negedge memr_n); else @(negedge iow_n);
            @(negedge clock) io_ch_rdy = 0;
            first_clk = clk_count;
            while (clk_count - first_clk < 8) begin
                @(negedge clock);
                check(i == 0 ? !memr_n : !iow_n, "cycle ended while I/O CH RDY was low");
            end
            io_ch_rdy = 1;
            `WAIT_FOR(&cmd_n, 60, "cycle did not end after I/O CH RDY")
        end
        run_passes(1);

        // DMA, from each requester, starting at many points of the program
        for (int i = 0; i < 300; i++) begin
            repeat (50 + (i * 37) % 211) @(negedge clock);
            if (i[0]) hrq_io_ch_n = 0; else hrq_dma_n = 0;
            `WAIT_FOR(holda, 600, "no HOLDA")
            `WAIT_FOR(!dma_aen_n, 40, "no DMA AEN")
            check(aen_brd && !dma_wait_n, "AEN or DMA WAIT missing");
            if (i < 4) begin
                dma_read(0, n);
                check(n > 0 && n <= 22, "RDY TO DMA not low for up to two clocks in a DMA read");
                if (i == 0) $display("RDY TO DMA low for %0d ns", n * 20);
                dma_read(1, n);
                check(n == 0, "refresh got a wait state");
            end
            else
                repeat (100) @(negedge clock);
            check(holda && aen_brd, "bus lost during DMA");
            hrq_dma_n = 1; hrq_io_ch_n = 1;
            `WAIT_FOR(!holda, 4, "HOLDA stays after the request")
            `WAIT_FOR(!aen_brd && dma_wait_n, 40, "bus not returned to the CPU")
        end

        // The CPU carried on correctly
        saved = passes;
        run_passes(3);
        check(passes == saved + 3, "program did not go on after DMA");

        // Back to normal cycle lengths
        start_measuring;
        run_passes(2);
        measure = 0;
        check(longest[0] == 3 && longest[2] == 4, "cycle lengths changed after DMA");

        $display("%0d CPU clocks, %0d program passes, %0d errors", clk_count, passes, errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
