`timescale 1ns/1ps

module tb_review_edge_cases;

    parameter NI   = 4;     // Initiator drive count
    parameter NT   = 4;     // Target drive count
    parameter STOP = 3000;  // Disable delay in ns (MODE=1)
    parameter MODE = 0;     // 0: mismatched drive-count interop, 1: disable boundary sweep

    reg           clk   = 1'b0;
    reg           rst_n = 1'b0;
    reg  [1:0]    addr  = 2'b00;
    reg  [31:0]   wr_data = 32'd0;
    reg           wr_en = 1'b0;

    wire          sclk;
    wire          sload;
    wire          sdata;
    wire          fdone;
    wire [31:0]   rd_data;
    wire [NT-1:0] led_act;
    wire [NT-1:0] led_loc;
    wire [NT-1:0] led_err;
    wire [3:0]    vendor_out;
    wire          stream_synced;
    wire          frame_rx;

    always #10 clk = ~clk;

    sgpio_initiator_top #(
        .NUM_DRIVES (NI),
        .CLK_DIV    (8),
        .BASE_DIV   (3)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .addr         (addr),
        .wr_data      (wr_data),
        .wr_en        (wr_en),
        .rd_data      (rd_data),
        .raw_activity ({NI{1'b0}}),
        .sclk_out     (sclk),
        .sload_out    (sload),
        .sdata_out    (sdata),
        .frame_done   (fdone)
    );

    sgpio_target #(
        .NUM_DRIVES     (NT),
        .TIMEOUT_CYCLES (100000)
    ) tgt (
        .clk            (clk),
        .rst_n          (rst_n),
        .sclk_in        (sclk),
        .sload_in       (sload),
        .sdata_in_pin   (sdata),
        .sdata_out_pin  (),
        .led_act        (led_act),
        .led_loc        (led_loc),
        .led_err        (led_err),
        .vendor_out     (vendor_out),
        .stream_synced  (stream_synced),
        .frame_received (frame_rx)
    );

    task write_reg;
        input [1:0]  reg_addr;
        input [31:0] reg_val;
        begin
            @(posedge clk);
            addr    <= reg_addr;
            wr_data <= reg_val;
            wr_en   <= 1'b1;
            @(posedge clk);
            wr_en   <= 1'b0;
            #1;
        end
    endtask

    function exp_act;
        input integer d;
        begin
            exp_act = (d % 2);
        end
    endfunction

    function exp_loc;
        input integer d;
        begin
            exp_loc = ((d / 2) % 2);
        end
    endfunction

    function exp_err;
        input integer d;
        begin
            exp_err = (((d + 1) % 3) == 0);
        end
    endfunction

    function [7:0] make_tx_byte;
        input integer d;
        begin
            make_tx_byte = {2'b00, exp_act(d), 1'b0, exp_loc(d), 2'b00, exp_err(d)};
        end
    endfunction

    // Bus monitor: tracks bit count since last sync pulse
    integer bit_cnt  = 0;
    integer zero_run = 0;
    integer frames   = 0;

    always @(negedge sclk) begin
        if (rst_n) begin
            bit_cnt = bit_cnt + 1;
            if (sload === 1'b1 && zero_run >= 5) begin
                frames   = frames + 1;
                bit_cnt  = 0;
                zero_run = 0;
            end else if (sload === 1'b0) begin
                zero_run = zero_run + 1;
            end else begin
                zero_run = 0;
            end
        end
    end

    localparam MIN_DRIVES = (NI < NT) ? NI : NT;

    integer i;
    integer mismatches;
    integer frames_before;
    integer errors = 0;

    // CFG[0] write values (Table 14: GPIO ENABLE = bit 23)
    localparam [31:0] CFG0_ON  = 32'h0080_0000;
    localparam [31:0] CFG0_OFF = 32'h0000_0000;

    initial begin
        #35;
        rst_n = 1'b1;
        #30;

        write_reg(2'b10, {make_tx_byte(0), make_tx_byte(1), make_tx_byte(2), make_tx_byte(3)});
        write_reg(2'b11, {make_tx_byte(4), make_tx_byte(5), make_tx_byte(6), make_tx_byte(7)});
        write_reg(2'b00, CFG0_ON);

        if (MODE == 0) begin
            #30000;
            mismatches = 0;
            for (i = 0; i < MIN_DRIVES; i = i + 1) begin
                if (led_act[i] !== exp_act(i)) mismatches = mismatches + 1;
                if (led_loc[i] !== exp_loc(i)) mismatches = mismatches + 1;
                if (led_err[i] !== exp_err(i)) mismatches = mismatches + 1;
            end
            $display("INTEROP init=%0d target=%0d mismatches=%0d", NI, NT, mismatches);
            errors = errors + mismatches;
        end else begin
            #(STOP);
            write_reg(2'b00, CFG0_OFF);
            #6000;
            if (bit_cnt !== 0 || sclk !== 1'b0) begin
                errors = errors + 1;
                $display("DISABLE STOP=%0d: NOT parked on frame boundary (bits since sync=%0d sclk=%b)",
                         STOP, bit_cnt, sclk);
            end

            frames_before = frames;
            write_reg(2'b00, CFG0_ON);
            #20000;
            mismatches = 0;
            for (i = 0; i < NT; i = i + 1) begin
                if (led_act[i] !== exp_act(i)) mismatches = mismatches + 1;
                if (led_loc[i] !== exp_loc(i)) mismatches = mismatches + 1;
                if (led_err[i] !== exp_err(i)) mismatches = mismatches + 1;
            end
            if (mismatches !== 0 || (frames - frames_before) < 3) begin
                errors = errors + 1;
                $display("DISABLE STOP=%0d: after re-enable frames=%0d mismatches=%0d",
                         STOP, frames - frames_before, mismatches);
            end else begin
                $display("DISABLE STOP=%0d ok", STOP);
            end
        end

        if (errors == 0) $display("PASS: tb_review_edge_cases (NI=%0d NT=%0d MODE=%0d STOP=%0d)", NI, NT, MODE, STOP);
        else             $display("FAIL: tb_review_edge_cases (NI=%0d NT=%0d MODE=%0d STOP=%0d, %0d errors)", NI, NT, MODE, STOP, errors);
        $finish;
    end

endmodule
