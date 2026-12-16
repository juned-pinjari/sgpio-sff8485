`timescale 1ns/1ps

module tb_sgpio_clk_gen;

    reg  clk = 0;
    reg  rst_n = 0;
    reg  enable = 0;
    wire sclk_out, sclk_rise, sclk_fall;
    integer errors = 0;

    sgpio_clk_gen #(.CLK_DIV(8)) uut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .active(1'b0),
        .sclk_out(sclk_out),
        .sclk_rise(sclk_rise),
        .sclk_fall(sclk_fall)
    );

    always #10 clk = ~clk;

    task check;
        input cond;
        input [8*64-1:0] msg;
        begin
            if (!cond) begin
                errors = errors + 1;
                $display("ERROR [%0t]: %0s", $time, msg);
            end
        end
    endtask

    // Procedural strobe alignment checks
    always @(posedge clk) if (rst_n) begin
        check(!(sclk_rise && sclk_fall), "rise and fall strobes asserted together");
        check(!(sclk_rise && !sclk_out), "rise strobe not aligned with high SClock");
        check(!(sclk_fall &&  sclk_out), "fall strobe not aligned with low SClock");
    end

    initial begin
        $dumpfile("sgpio_clk_gen.vcd");
        $dumpvars(0, tb_sgpio_clk_gen);

        #40 rst_n = 1;
        #20 enable = 1;
        #400;

        enable = 0;
        #100;
        check(sclk_out === 1'b0, "sclk_out did not park low when disabled");

        enable = 1;
        @(posedge sclk_out);
        check(sclk_out === 1'b1, "sclk_out did not restart after re-enable");

        if (errors == 0) $display("PASS: tb_sgpio_clk_gen");
        else             $display("FAIL: tb_sgpio_clk_gen (%0d errors)", errors);
        $finish;
    end

endmodule
