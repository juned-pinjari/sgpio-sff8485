`timescale 1ns/1ps

module tb_sgpio_blink_gen;

    localparam BASE_DIV = 2;

    reg        clk = 0;
    reg        rst_n = 0;
    reg        enable = 0;
    reg  [3:0] blink_rate_a = 4'd0; // (0+1)/16s half period -> 4 ticks
    reg  [3:0] blink_rate_b = 4'd1; // (1+1)/16s half period -> 8 ticks
    wire       blink_a, blink_b, tick_64th;

    integer errors = 0;
    time    t_start_a, t_start_b;

    sgpio_blink_gen #(.BASE_DIV(BASE_DIV)) uut (
        .clk(clk), .rst_n(rst_n), .enable(enable),
        .blink_rate_a(blink_rate_a), .blink_rate_b(blink_rate_b),
        .blink_a(blink_a), .blink_b(blink_b), .tick_64th(tick_64th)
    );

    always #10 clk = ~clk;

    initial begin
        $dumpfile("sgpio_blink_gen.vcd");
        $dumpvars(0, uut);

        #1;
        if (blink_a !== 1'b1 || blink_b !== 1'b1) begin
            errors = errors + 1;
            $display("ERROR: blink outputs did not reset high");
        end

        #19 rst_n = 1'b1;
        #20 enable = 1'b1;

        // Measure Blink A (8 cycles = 160 ns) and Blink B (16 cycles = 320 ns) independently
        fork
            begin
                @(negedge blink_a); t_start_a = $time;
                @(posedge blink_a);
                if ($time - t_start_a !== 8 * 20) begin
                    errors = errors + 1;
                    $display("ERROR: Blink A half-period=%0t ns, expected 160 ns", $time - t_start_a);
                end
            end
            begin
                @(negedge blink_b); t_start_b = $time;
                @(posedge blink_b);
                if ($time - t_start_b !== 16 * 20) begin
                    errors = errors + 1;
                    $display("ERROR: Blink B half-period=%0t ns, expected 320 ns", $time - t_start_b);
                end
            end
        join

        enable = 1'b0;
        #1;
        if (blink_a !== 1'b1 || blink_b !== 1'b1) begin
            errors = errors + 1;
            $display("ERROR: blink outputs not held high when disabled");
        end

        if (errors == 0) $display("PASS: tb_sgpio_blink_gen");
        else             $display("FAIL: tb_sgpio_blink_gen (%0d errors)", errors);
        $finish;
    end

endmodule
