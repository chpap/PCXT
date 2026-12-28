//
// POST card: which bus cycles it takes, and what the 7-segment display shows.
//
//   ./run_tests.sh post_card
//
// The bench reads the display the way an eye does: it collects the segments of every
// digit that is lit during a whole scan.
//

`timescale 1ns/1ps

module post_card_tb;

    localparam  SCAN_BITS = 6;

    logic           clock = 1'b0;
    logic   [9:0]   a = 10'h3FF;
    logic   [7:0]   d = 8'hFF;
    logic           aen = 1'b0, iow_n = 1'b1, reset_drv = 1'b0;
    wire    [7:0]   an_n, seg_n;
    int             errors = 0;

    post_card #(.SCAN_BITS(SCAN_BITS)) dut (
        .clock      (clock),
        .a          (a),
        .d_in       (d),
        .aen        (aen),
        .iow_n      (iow_n),
        .reset_drv  (reset_drv),
        .an_n       (an_n),
        .seg_n      (seg_n)
    );

    always #10 clock = ~clock;

    // The character on a digit, from the segments that light up on a real one
    function string glyph(input logic [7:0] on);
        string s;
        s = "";
        if (on[0]) s = {s, "a"};
        if (on[1]) s = {s, "b"};
        if (on[2]) s = {s, "c"};
        if (on[3]) s = {s, "d"};
        if (on[4]) s = {s, "e"};
        if (on[5]) s = {s, "f"};
        if (on[6]) s = {s, "g"};
        if (on[7]) s = {s, "."};
        case (s)
            "":        return " ";
            "g":       return "-";
            "abcdef":  return "0";
            "bc":      return "1";
            "abdeg":   return "2";
            "abcdg":   return "3";
            "bcfg":    return "4";
            "acdfg":   return "5";
            "acdefg":  return "6";
            "abc":     return "7";
            "abcdefg": return "8";
            "abcdfg":  return "9";
            "abcefg":  return "A";
            "cdefg":   return "B";
            "adef":    return "C";
            "bcdeg":   return "D";
            "adefg":   return "E";
            "aefg":    return "F";
            default:   return "?";
        endcase
    endfunction

    task check(input string want, input string what);
        logic [7:0] on [0:7];
        int         lit_clocks [0:7];
        string      got;
        for (int i = 0; i < 8; i++) begin on[i] = 0; lit_clocks[i] = 0; end
        repeat (4) @(negedge clock);
        repeat (8 << SCAN_BITS) begin
            @(negedge clock);
            if ($countones(~an_n) > 1) begin
                errors++;
                $display("FAIL: %s: more than one digit is lit", what);
            end
            for (int i = 0; i < 8; i++)
                if (!an_n[i]) begin
                    // The segments must not change while a digit is lit
                    if (lit_clocks[i] > 0 && on[i] !== ~seg_n) begin
                        errors++;
                        $display("FAIL: %s: digit %0d changes while it is lit", what, i);
                    end
                    on[i] = ~seg_n;
                    lit_clocks[i]++;
                end
        end
        got = "";
        for (int i = 7; i >= 0; i--) got = {got, glyph(on[i])};
        if (got != want) begin
            errors++;
            $display("FAIL: %s: the display shows \"%s\", expected \"%s\"", what, got, want);
        end
        // Equal time for every digit in use, so equal brightness
        for (int i = 0; i < 8; i++)
            if (lit_clocks[i] != 0 && lit_clocks[i] != (1 << SCAN_BITS) * 15 / 16) begin
                errors++;
                $display("FAIL: %s: digit %0d is lit for %0d clocks", what, i, lit_clocks[i]);
            end
    endtask

    // A write as the slot sees it. The data comes after the start of IOW, and address and
    // data go away with its end.
    task write(input logic [9:0] port, input logic [7:0] value, input logic dma = 1'b0);
        @(negedge clock) a = port; aen = dma;
        repeat (5) @(negedge clock);
        iow_n = 1'b0;
        repeat (3) @(negedge clock);
        d = value;
        repeat (20) @(negedge clock);
        iow_n = 1'b1; a = 10'h3FF; d = 8'hFF; aen = 1'b0;
        repeat (5) @(negedge clock);
    endtask

    task reset();
        @(negedge clock) reset_drv = 1'b1;
        repeat (5) @(negedge clock);
        reset_drv = 1'b0;
    endtask

    string  want;

    initial begin
        check("   -- --", "after power-up");
        write(10'h080, 8'h2A);
        check("   -- 2A", "one code");
        write(10'h080, 8'h2B);
        check("   2A 2B", "two codes");
        write(10'h080, 8'h2B);
        check("   2B 2B", "the same code twice");

        // Not for the card
        write(10'h081, 8'h11);
        write(10'h083, 8'h22);
        write(10'h180, 8'h33);
        write(10'h280, 8'h44);
        write(10'h000, 8'h55);
        write(10'h080, 8'h66, 1'b1);
        check("   2B 2B", "other ports, and DMA");
        @(negedge clock) a = 10'h080; d = 8'h77;
        repeat (20) @(negedge clock);
        check("   2B 2B", "the address without IOW");
        a = 10'h3FF;

        // Every digit, in every place
        for (int i = 0; i < 16; i++) begin
            write(10'h080, 8'(i * 16 + 15 - i));
            write(10'h080, 8'(i * 17));
            want = $sformatf("   %h%h %h%h", 4'(i), 4'(15 - i), 4'(i), 4'(i));
            check(want.toupper(), "all digits");
        end

        reset();
        check("   -- --", "after a reset");
        write(10'h080, 8'h00);
        check("   -- 00", "code 00 after a reset");

        if (errors == 0)
            $display("RESULT: PASS (POST card)");
        else
            $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #10_000_000;
        $display("FAIL: TIMEOUT");
        $finish;
    end

endmodule
