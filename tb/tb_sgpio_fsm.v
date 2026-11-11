`timescale 1ns/1ps

module tb_sgpio_fsm;

    reg         clk;
    reg         rst_n;
    reg         enable;
    reg  [3:0]  vendor_bits;

    wire        sclk_out;
    wire        sclk_rise;
    wire        sclk_fall;
    wire        sload_out;
    wire [2:0]  drive_idx;
    wire [1:0]  bit_idx;
    wire        stream_active;
    wire        frame_done;

    integer errors;
    integer i;

    sgpio_clk_gen #(
        .CLK_DIV(4)
    ) u_clk_gen (
        .clk      (clk),
        .rst_n    (rst_n),
        .enable   (enable),
        .active   (stream_active),
        .sclk_out (sclk_out),
        .sclk_rise(sclk_rise),
        .sclk_fall(sclk_fall)
    );

    sgpio_fsm #(
        .NUM_DRIVES(4)
    ) u_fsm (
        .clk          (clk),
        .rst_n        (rst_n),
        .enable       (enable),
        .sclk_rise    (sclk_rise),
        .sclk_fall    (sclk_fall),
        .vendor_bits  (vendor_bits),
        .sload_out    (sload_out),
        .drive_idx    (drive_idx),
        .bit_idx      (bit_idx),
        .stream_active(stream_active),
        .frame_done   (frame_done)
    );

    always #5 clk = ~clk;

    task wait_sclk_rise;
        begin
            @(posedge sclk_rise);
            #1;
        end
    endtask

    task consume_sclk_rise;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        $dumpfile("sgpio_fsm.vcd");
        $dumpvars(0, tb_sgpio_fsm);

        errors      = 0;
        clk         = 1'b0;
        rst_n       = 1'b0;
        enable      = 1'b0;
        vendor_bits = 4'b1010; // L0=0, L1=1, L2=0, L3=1

        #12;
        if (sload_out !== 1'b1 || stream_active !== 1'b0) begin
            errors = errors + 1;
            $display("ERROR: Reset level wrong. sload_out=%b stream_active=%b", sload_out, stream_active);
        end

        rst_n = 1'b1;
        @(posedge clk);
        #1;
        if (sload_out !== 1'b0 || stream_active !== 1'b0) begin
            errors = errors + 1;
            $display("ERROR: Idle level wrong. sload_out=%b stream_active=%b", sload_out, stream_active);
        end

        // Enable FSM
        enable = 1'b1;

        // Bit 0: OD0.0 (L0 = 0)
        wait_sclk_rise();
        consume_sclk_rise();
        if (sload_out !== vendor_bits[0] || drive_idx !== 3'd0 || bit_idx !== 2'd0) begin
            errors = errors + 1;
            $display("ERROR: Bit 0 failed. sload=%b d=%0d b=%0d", sload_out, drive_idx, bit_idx);
        end

        // Bit 1: OD0.1 (L1 = 1)
        wait_sclk_rise();
        consume_sclk_rise();
        if (sload_out !== vendor_bits[1] || drive_idx !== 3'd0 || bit_idx !== 2'd1) begin
            errors = errors + 1;
            $display("ERROR: Bit 1 failed. sload=%b d=%0d b=%0d", sload_out, drive_idx, bit_idx);
        end

        // Bit 2: OD0.2 (L2 = 0)
        wait_sclk_rise();
        consume_sclk_rise();
        if (sload_out !== vendor_bits[2] || drive_idx !== 3'd0 || bit_idx !== 2'd2) begin
            errors = errors + 1;
            $display("ERROR: Bit 2 failed. sload=%b d=%0d b=%0d", sload_out, drive_idx, bit_idx);
        end

        // Bit 3: OD1.0 (L3 = 1)
        wait_sclk_rise();
        consume_sclk_rise();
        if (sload_out !== vendor_bits[3] || drive_idx !== 3'd1 || bit_idx !== 2'd0) begin
            errors = errors + 1;
            $display("ERROR: Bit 3 failed. sload=%b d=%0d b=%0d", sload_out, drive_idx, bit_idx);
        end

        // Bits 4 through 10: OD1.1 to OD3.1 (must have sload_out == 0)
        for (i = 4; i <= 10; i = i + 1) begin
            wait_sclk_rise();
            consume_sclk_rise();
            if (sload_out !== 1'b0) begin
                errors = errors + 1;
                $display("ERROR: Bit %0d sload_out must be 0, got %b", i, sload_out);
            end
        end

        // Bit 11: OD3.2 (must have sload_out == 1, sync pulse!)
        wait_sclk_rise();
        consume_sclk_rise();
        if (sload_out !== 1'b1 || drive_idx !== 3'd3 || bit_idx !== 2'd2) begin
            errors = errors + 1;
            $display("ERROR: Bit 11 OD3.2 sync pulse failed. sload=%b d=%0d b=%0d", sload_out, drive_idx, bit_idx);
        end

        // Next clock: frame_done pulses, loops to Bit 0 (OD0.0, L0)
        wait_sclk_rise();
        consume_sclk_rise();
        if (!frame_done || drive_idx !== 3'd0 || bit_idx !== 2'd0 || sload_out !== vendor_bits[0]) begin
            errors = errors + 1;
            $display("ERROR: Frame restart failed. frame_done=%b d=%0d b=%0d sload=%b",
                     frame_done, drive_idx, bit_idx, sload_out);
        end

        #40;
        if (errors == 0)
            $display("PASS: sgpio_fsm framing checks completed successfully.");
        else
            $display("FAIL: sgpio_fsm encountered %0d errors.", errors);

        $finish;
    end

endmodule
