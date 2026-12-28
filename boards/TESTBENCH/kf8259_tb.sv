// KF8259, programmed as the 5150 BIOS does: a request that goes away before the CPU
// acknowledges it.
//
// Timer 0 gives a square wave on IRQ0. When a program keeps interrupts off for a while,
// as the BIOS does during its beep, the wave can be low again by the time it turns them
// on. An 8259A takes INT back when the request goes away. If INT stayed high, the CPU
// would acknowledge a request that is gone and get IRQ7's vector, which this BIOS does
// not set up.
`timescale 1ns / 1ps

module kf8259_tb;
    logic clock = 0;
    always #10 clock = ~clock;

    int errors = 0;
    task check(input logic ok, input string what);
        if (!ok) begin
            errors++;
            $display("FAIL: %s (at %0t)", what, $time);
        end
    endtask

    logic       reset = 1, cs_n = 1, wr_n = 1, a0 = 0, inta_n = 1;
    logic [7:0] d = 0, irq = 0;
    wire  [7:0] q;
    wire        int_out;

    KF8259 dut (
        .clock(clock), .reset(reset),
        .chip_select_n(cs_n), .read_enable_n(1'b1), .write_enable_n(wr_n),
        .address(a0), .data_bus_in(d), .data_bus_out(q), .data_bus_io(),
        .cascade_in(3'b000), .cascade_out(), .cascade_io(),
        .slave_program_n(1'b1), .buffer_enable(), .slave_program_or_enable_buffer(),
        .interrupt_acknowledge_n(inta_n), .interrupt_to_cpu(int_out),
        .interrupt_request(irq)
    );

    task wait_clocks(input int n = 10);
        repeat (n) @(negedge clock);
    endtask

    task write(input logic address, input logic [7:0] value);
        a0 = address; d = value; cs_n = 0;
        wait_clocks();
        wr_n = 0;
        wait_clocks();
        wr_n = 1;
        wait_clocks();
        cs_n = 1;
        wait_clocks();
    endtask

    // The 8088's two INTA pulses. The second one reads the vector.
    task acknowledge(input logic [7:0] vector, input string what);
        check(int_out, {what, ": no INT"});
        inta_n = 0;
        wait_clocks();
        inta_n = 1;
        wait_clocks();
        inta_n = 0;
        wait_clocks();
        check(q == vector, $sformatf("%s: vector %h, not %h", what, q, vector));
        inta_n = 1;
        wait_clocks();
        check(!int_out, {what, ": INT stays on after the acknowledge"});
        write(0, 8'h20);
    endtask

    initial begin
        wait_clocks();
        reset = 0;
        wait_clocks();
        write(0, 8'h13);
        write(1, 8'h08);
        write(1, 8'h09);
        write(1, 8'h00);
        check(!int_out, "INT without a request");

        irq[0] = 1;
        wait_clocks();
        acknowledge(8'h08, "IRQ0");
        irq[0] = 0;
        wait_clocks();

        // Comes and goes before the CPU looks
        irq[0] = 1;
        wait_clocks();
        check(int_out, "INT for the second IRQ0");
        irq[0] = 0;
        wait_clocks();
        check(!int_out, "INT stays on after its request has gone");
        irq[0] = 1;
        wait_clocks();
        acknowledge(8'h08, "IRQ0 after a lost one");

        // One goes, another stays
        irq = 0;
        wait_clocks();
        irq = 8'b0000_0011;
        wait_clocks();
        irq[0] = 0;
        wait_clocks();
        acknowledge(8'h09, "IRQ1 after IRQ0 went away");

        // Gone between the two INTA pulses: it was already accepted
        irq = 0;
        wait_clocks();
        irq[0] = 1;
        wait_clocks();
        inta_n = 0;
        wait_clocks();
        inta_n = 1;
        irq[0] = 0;
        wait_clocks();
        inta_n = 0;
        wait_clocks();
        check(q == 8'h08, "vector of a request that ends during the acknowledge");
        inta_n = 1;
        wait_clocks();
        check(!int_out, "INT after the last acknowledge");

        $display("%0d errors", errors);
        $display("RESULT: %s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
