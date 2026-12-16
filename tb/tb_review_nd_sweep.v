`timescale 1ns/1ps

module tb_review_nd_sweep;

    parameter ND        = 4;
    parameter SCEN      = 1;        // 1: static sweep, 2: blink mid-bit timing, 3: disable/re-enable
    parameter [3:0] VB  = 4'b0101;  // Vendor bits L0..L3

    localparam TOTAL_DRIVES = (ND < 4) ? 4 : ND;

    reg             clk       = 1'b0;
    reg             rst_n     = 1'b0;
    reg             tgt_rst_n = 1'b0;
    reg  [1:0]      addr      = 2'b00;
    reg  [31:0]     wr_data   = 32'd0;
    reg             wr_en     = 1'b0;
    reg  [ND-1:0]   raw_act   = {ND{1'b0}};

    wire            sclk;
    wire            sload;
    wire            sdata;
    wire            fdone;
    wire [31:0]     rd_data;
    wire [ND-1:0]   led_act;
    wire [ND-1:0]   led_loc;
    wire [ND-1:0]   led_err;
    wire [3:0]      vendor_out;
    wire            stream_synced;
    wire            frame_rx;

    always #10 clk = ~clk;

    sgpio_initiator_top #(
        .NUM_DRIVES (ND),
        .CLK_DIV    (8),
        .BASE_DIV   (3)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .addr         (addr),
        .wr_data      (wr_data),
        .wr_en        (wr_en),
        .rd_data      (rd_data),
        .raw_activity (raw_act),
        .sclk_out     (sclk),
        .sload_out    (sload),
        .sdata_out    (sdata),
        .frame_done   (fdone)
    );

    sgpio_target #(
        .NUM_DRIVES     (ND),
        .TIMEOUT_CYCLES (100000)
    ) tgt (
        .clk            (clk),
        .rst_n          (tgt_rst_n),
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

    // Expected static LED pattern per drive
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

    // Independent SFF-8485 Figure 6/7 bus monitor
    integer bit_cnt;
    integer zero_run;
    integer frames;
    integer mon_err;
    integer k;
    integer d;
    reg [255:0] sl_bits;
    reg [255:0] sd_bits;

    initial begin
        bit_cnt  = 0;
        zero_run = 0;
        frames   = 0;
        mon_err  = 0;
        sl_bits  = 256'd0;
        sd_bits  = 256'd0;
    end

    always @(negedge sclk) begin
        if (rst_n) begin
            sl_bits[bit_cnt] = sload;
            sd_bits[bit_cnt] = sdata;
            bit_cnt = bit_cnt + 1;

            if (sload === 1'b1 && zero_run >= 5) begin
                frames = frames + 1;
                if (frames > 1 && SCEN == 1) begin
                    if (bit_cnt !== 3 * TOTAL_DRIVES) begin
                        mon_err = mon_err + 1;
                        $display("MON len=%0d exp=%0d", bit_cnt, 3 * TOTAL_DRIVES);
                    end
                    for (k = 0; k < 4; k = k + 1) begin
                        if (sl_bits[k] !== VB[k]) begin
                            mon_err = mon_err + 1;
                            $display("MON L%0d got %b exp %b", k, sl_bits[k], VB[k]);
                        end
                    end
                    for (d = 0; d < TOTAL_DRIVES; d = d + 1) begin
                        if (d < ND) begin
                            if (sd_bits[3*d] !== exp_act(d)) begin
                                mon_err = mon_err + 1;
                                $display("MON d%0d act got %b exp %b", d, sd_bits[3*d], exp_act(d));
                            end
                            if (sd_bits[3*d + 1] !== exp_loc(d)) begin
                                mon_err = mon_err + 1;
                                $display("MON d%0d loc got %b exp %b", d, sd_bits[3*d + 1], exp_loc(d));
                            end
                            if (sd_bits[3*d + 2] !== exp_err(d)) begin
                                mon_err = mon_err + 1;
                                $display("MON d%0d err got %b exp %b", d, sd_bits[3*d + 2], exp_err(d));
                            end
                        end else begin
                            if (sd_bits[3*d] !== 1'b1 || sd_bits[3*d + 1] !== 1'b1 || sd_bits[3*d + 2] !== 1'b1) begin
                                mon_err = mon_err + 1;
                                $display("MON pad d%0d not tristate", d);
                            end
                        end
                    end
                end
                bit_cnt  = 0;
                zero_run = 0;
            end else if (sload === 1'b0) begin
                zero_run = zero_run + 1;
            end else begin
                zero_run = 0;
            end
        end
    end

    // Setup/hold check: SDataOut and SLoad may only change shortly after SClock rises
    time    last_rise = 0;
    integer timing_viol = 0;
    integer data_changes = 0;

    always @(posedge sclk) begin
        last_rise = $time;
    end

    always @(sdata or sload) begin
        if (rst_n && stream_synced) begin
            data_changes = data_changes + 1;
            if (sclk === 1'b1 && ($time - last_rise) > 60)
                timing_viol = timing_viol + 1;
            if (sclk === 1'b0)
                timing_viol = timing_viol + 1;
        end
    end

    integer i;
    integer tgt_err;
    integer errors = 0;

    // CFG[0] write values (Table 14: GPIO ENABLE = bit 23).
    // [27:24] carries L0..L3 through the regfile's vendor-bit test hook.
    localparam [31:0] CFG0_ON  = {4'h0, VB, 24'h800000};
    localparam [31:0] CFG0_OFF = 32'h0000_0000;

    // Drive d after the SCEN 3 pattern swap: TX[0] bytes were written in
    // reverse, so drives 0..3 carry the patterns of drives 3..0.
    function integer swapped;
        input integer d;
        begin
            swapped = (d < 4) ? (3 - d) : d;
        end
    endfunction

    initial begin
        #35;
        tgt_rst_n = 1'b1;
        rst_n     = 1'b1;
        #30;

        if (SCEN == 2) begin
            // Drive 0 activity set to Blink A (010b), remaining drives static
            write_reg(2'b01, 32'h00000000);
            write_reg(2'b10, {8'h40, make_tx_byte(1), make_tx_byte(2), make_tx_byte(3)});
            write_reg(2'b11, {make_tx_byte(4), make_tx_byte(5), make_tx_byte(6), make_tx_byte(7)});
            write_reg(2'b00, CFG0_ON);
            #200000;
            $display("SCEN2 blink: data changes=%0d, changes outside 'shortly after rise' window=%0d",
                     data_changes, timing_viol);
            if (data_changes == 0) begin
                errors = errors + 1;
                $display("FAIL: no SDataOut/SLoad activity seen while blinking");
            end
            errors = errors + timing_viol;
        end else begin
            write_reg(2'b10, {make_tx_byte(0), make_tx_byte(1), make_tx_byte(2), make_tx_byte(3)});
            write_reg(2'b11, {make_tx_byte(4), make_tx_byte(5), make_tx_byte(6), make_tx_byte(7)});
            write_reg(2'b00, CFG0_ON);

            if (SCEN == 1) begin
                #20000;
                $display("ND=%0d frames=%0d monitor_errors=%0d | tgt act=%b loc=%b err=%b vendor=%h",
                         ND, frames, mon_err, led_act, led_loc, led_err, vendor_out);
                tgt_err = 0;
                for (i = 0; i < ND; i = i + 1) begin
                    if (led_act[i] !== exp_act(i)) tgt_err = tgt_err + 1;
                    if (led_loc[i] !== exp_loc(i)) tgt_err = tgt_err + 1;
                    if (led_err[i] !== exp_err(i)) tgt_err = tgt_err + 1;
                end
                if (vendor_out !== VB) tgt_err = tgt_err + 1;
                $display("ND=%0d target LED mismatches=%0d", ND, tgt_err);
                if (frames < 3) begin
                    errors = errors + 1;
                    $display("FAIL: only %0d frames seen", frames);
                end
                errors = errors + mon_err + tgt_err;
            end else begin
                // Mid-frame disable, update pattern while stopped, and re-enable
                #3000;
                write_reg(2'b00, CFG0_OFF);
                #3000;
                $display("after disable: sclk=%b sload=%b sdata=%b  target synced=%b",
                         sclk, sload, sdata, stream_synced);
                if (sclk !== 1'b0 || sload !== 1'b0) begin
                    errors = errors + 1;
                    $display("FAIL: bus not parked low after disable");
                end

                write_reg(2'b10, {make_tx_byte(3), make_tx_byte(2), make_tx_byte(1), make_tx_byte(0)});
                write_reg(2'b00, CFG0_ON);
                #20000;
                $display("after re-enable: tgt act=%b loc=%b err=%b vendor=%h",
                         led_act, led_loc, led_err, vendor_out);
                tgt_err = 0;
                for (i = 0; i < ND; i = i + 1) begin
                    if (led_act[i] !== exp_act(swapped(i))) tgt_err = tgt_err + 1;
                    if (led_loc[i] !== exp_loc(swapped(i))) tgt_err = tgt_err + 1;
                    if (led_err[i] !== exp_err(swapped(i))) tgt_err = tgt_err + 1;
                end
                $display("after re-enable: target LED mismatches=%0d", tgt_err);
                errors = errors + tgt_err;
            end
        end

        if (errors == 0) $display("PASS: tb_review_nd_sweep (ND=%0d SCEN=%0d)", ND, SCEN);
        else             $display("FAIL: tb_review_nd_sweep (ND=%0d SCEN=%0d, %0d errors)", ND, SCEN, errors);
        $finish;
    end

endmodule
