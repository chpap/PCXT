//
// 8284A regression: dividers, clock enables, source select, CSYNC, RESET, READY.
//
//   iverilog -g2012 -o /tmp/i8284_tb.vvp i8284_tb.sv ../i8284.sv && vvp /tmp/i8284_tb.vvp
//

`timescale 1ns/1ps

module i8284_tb;

    logic   clock = 1'b0;
    logic   x1 = 1'b0;
    logic   efi = 1'b0;
    logic   f_c = 1'b0;
    logic   csync = 1'b0;
    logic   res_n = 1'b0;
    logic   rdy1 = 1'b0;
    logic   aen1_n = 1'b0;
    logic   rdy2 = 1'b0;
    logic   aen2_n = 1'b1;
    logic   async_n = 1'b0;
    wire    osc, clk, pclk, clk_ce_posedge, clk_ce_negedge, reset, ready;

    i8284 dut (.*);

    // 50 MHz clock. x1 is 14.318 MHz made from it, 63/220 of the clock, so its
    // period wanders between 3 and 4 clocks as it does on the FPGA. efi is
    // clock / 8.
    always #10 clock = ~clock;

    integer     acc = 0;
    logic [2:0] efi_div = 3'd0;

    always @(posedge clock) begin
        acc     <= (acc + 63) % 220;
        x1      <= ((acc + 63) % 220) < 110;
        efi_div <= efi_div + 3'd1;
        efi     <= efi_div[2];
    end

    integer errors = 0;

    task automatic check(input integer actual, input integer expected, input string what);
        if (actual !== expected) begin
            $display("FAIL: %s - expected %0d, got %0d", what, expected, actual);
            errors = errors + 1;
        end
    endtask

    // The enables must mark exactly the clock in which clk changed, and pclk,
    // reset and ready may only move at a falling edge of clk
    logic last_clk = 1'b0, last_pclk = 1'b0, last_reset = 1'b1, last_ready = 1'b0;
    logic last_ce_n = 1'b0;

    always @(negedge clock) begin
        check(clk_ce_posedge, clk & ~last_clk, "clk_ce_posedge marks the rising edge");
        check(clk_ce_negedge, ~clk & last_clk, "clk_ce_negedge marks the falling edge");
        check(osc, x1, "osc follows x1");
        if (pclk !== last_pclk && !csync)
            check(clk_ce_negedge, 1, "pclk toggles as clk falls");
        if (reset !== last_reset || ready !== last_ready)
            check(last_ce_n, 1, "reset and ready change one clock after clk falls");
        last_clk   = clk;
        last_pclk  = pclk;
        last_reset = reset;
        last_ready = ready;
        last_ce_n  = clk_ce_negedge;
    end

    // Count source rising edges over whole clk periods
    integer x1_edges = 0, efi_edges = 0, pclk_edges = 0;
    always @(posedge x1)   x1_edges   = x1_edges + 1;
    always @(posedge efi)  efi_edges  = efi_edges + 1;
    always @(posedge pclk) pclk_edges = pclk_edges + 1;

    integer x1_start, efi_start, pclk_start, x1_fall;

    // Drive inputs right after an edge of clk, well away from the next one
    task automatic after_rise; @(posedge clk); repeat (2) @(negedge clock); endtask
    task automatic after_fall; @(negedge clk); repeat (2) @(negedge clock); endtask

    initial begin
        // Divide by three and by six
        @(posedge clk);
        x1_start = x1_edges; pclk_start = pclk_edges;
        for (int i = 0; i < 300; i++) begin
            x1_fall = x1_edges;
            @(negedge clk) check(x1_edges - x1_fall, 1, "clk is high for one oscillator period");
            @(posedge clk) check(x1_edges - x1_fall, 3, "clk is the oscillator divided by three");
        end
        check(x1_edges - x1_start, 900, "300 clk periods");
        check(pclk_edges - pclk_start, 150, "pclk is clk divided by two");

        // RESET
        check(reset, 1, "reset while res_n is low");
        after_rise; res_n = 1'b1;
        #1 check(reset, 1, "reset waits for clk to fall");
        after_fall; check(reset, 0, "reset released");
        after_rise; res_n = 1'b0;
        #1 check(reset, 0, "reset asserts only as clk falls");
        after_fall; check(reset, 1, "reset asserted");
        res_n = 1'b1;
        after_fall;

        // READY, two stages: rdy arriving after clk rose misses that edge
        check(ready, 0, "not ready");
        after_rise; rdy1 = 1'b1;
        after_fall; check(ready, 0, "two-stage: rising edge missed, still not ready");
        after_fall; check(ready, 1, "two-stage: ready after rise then fall");
        after_rise; rdy1 = 1'b0;
        after_fall; check(ready, 0, "two-stage: not ready at the next fall");
        rdy1 = 1'b1;
        after_fall; check(ready, 1, "two-stage: rdy in time for the rising edge");
        rdy1 = 1'b0;
        after_fall;

        // READY, one stage
        async_n = 1'b1;
        after_rise; rdy1 = 1'b1;
        after_fall; check(ready, 1, "one-stage: ready at the next fall");
        after_rise; rdy1 = 1'b0;
        after_fall; check(ready, 0, "one-stage: not ready at the next fall");

        // Each AEN qualifies its own RDY
        for (int i = 0; i < 16; i++) begin
            {rdy1, aen1_n, rdy2, aen2_n} = i[3:0];
            after_fall;
            check(ready, (i[3] && !i[2]) || (i[1] && !i[0]), "rdy qualified by its aen");
        end

        // CSYNC stops both clocks, and the first oscillator edge after it
        // raises clk
        after_rise;
        csync = 1'b1;
        repeat (40) begin
            @(negedge clock);
            check(clk, 0, "csync holds clk");
            check(pclk, 0, "csync holds pclk");
        end
        @(negedge x1);
        @(negedge clock) csync = 1'b0;
        @(posedge x1);
        repeat (2) @(negedge clock);
        check(clk, 1, "clk rises on the first oscillator edge after csync");

        // EFI
        @(negedge clock) f_c = 1'b1;
        repeat (2) @(posedge clk);
        for (int i = 0; i < 20; i++) begin
            efi_start = efi_edges;
            @(negedge clk) check(efi_edges - efi_start, 1, "efi: clk high for one period");
            @(posedge clk) check(efi_edges - efi_start, 3, "efi: divided by three");
        end

        if (errors == 0)
            $display("PASS: 8284A clocks, RESET and READY");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #1_000_000;
        $display("FAIL: TIMEOUT");
        $finish;
    end

endmodule
