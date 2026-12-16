`timescale 1ns/1ps

module tb_sgpio_loopback;

    localparam NUM_DRIVES     = 4;
    localparam CLK_DIV        = 4;
    localparam BASE_DIV       = 2;
    localparam TIMEOUT_CYCLES = 50;

    reg                   clk = 0;
    reg                   rst_n = 0;
    reg                   tgt_rst_n = 0;

    // Initiator host interface
    reg  [1:0]            addr = 0;
    reg  [31:0]           wr_data = 0;
    reg                   wr_en = 0;
    wire [31:0]           rd_data;
    reg  [NUM_DRIVES-1:0] raw_activity = 0;

    // Physical SGPIO bus
    wire sclk_bus, sload_bus, sdata_bus, sdata_in_wire;
    wire init_frame_done;

    // Target outputs
    wire [NUM_DRIVES-1:0] tgt_led_act, tgt_led_loc, tgt_led_err;
    wire [3:0]            tgt_vendor_out;
    wire                  tgt_synced, tgt_frame_received;

    integer errors = 0;
    integer bit_idx, consecutive_zeros, monitor_clock_cnt;
    reg     monitor_synced;

    sgpio_initiator_top #(
        .NUM_DRIVES(NUM_DRIVES), .CLK_DIV(CLK_DIV), .BASE_DIV(BASE_DIV)
    ) u_initiator (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wr_data(wr_data),
        .wr_en(wr_en), .rd_data(rd_data), .raw_activity(raw_activity),
        .sclk_out(sclk_bus), .sload_out(sload_bus),
        .sdata_out(sdata_bus), .frame_done(init_frame_done)
    );

    sgpio_target #(
        .NUM_DRIVES(NUM_DRIVES), .TIMEOUT_CYCLES(TIMEOUT_CYCLES)
    ) u_target (
        .clk(clk), .rst_n(tgt_rst_n),
        .sclk_in(sclk_bus), .sload_in(sload_bus), .sdata_in_pin(sdata_bus),
        .sdata_out_pin(sdata_in_wire),
        .led_act(tgt_led_act), .led_loc(tgt_led_loc), .led_err(tgt_led_err),
        .vendor_out(tgt_vendor_out),
        .stream_synced(tgt_synced), .frame_received(tgt_frame_received)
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

    task write_reg;
        input [1:0]  reg_addr;
        input [31:0] reg_val;
        begin
            @(posedge clk);
            addr <= reg_addr; wr_data <= reg_val; wr_en <= 1'b1;
            @(posedge clk);
            wr_en <= 1'b0; #1;
        end
    endtask

    // Protocol monitor: verifies >=5 zeros before sync 1 on SLoad (Clause 7.3)
    always @(negedge rst_n or negedge tgt_rst_n) begin
        consecutive_zeros = 0;
        monitor_clock_cnt = 0;
        monitor_synced    = 1'b0;
    end

    initial begin
        consecutive_zeros = 0;
        monitor_clock_cnt = 0;
        monitor_synced    = 1'b0;
        forever begin
            @(negedge sclk_bus);
            if (rst_n && tgt_rst_n) begin
                if (!sload_bus) begin
                    consecutive_zeros = consecutive_zeros + 1;
                end else begin
                    if (consecutive_zeros >= 5) begin
                        monitor_synced    = 1'b1;
                        monitor_clock_cnt = 11;
                    end else if (monitor_synced && monitor_clock_cnt >= 4 && monitor_clock_cnt < 11) begin
                        errors = errors + 1;
                        $display("PROTOCOL ERROR: SLoad=1 at clock %0d without >=5 zeros", monitor_clock_cnt);
                    end
                    consecutive_zeros = 0;
                end
                if (monitor_synced)
                    monitor_clock_cnt = (monitor_clock_cnt == 11) ? 0 : monitor_clock_cnt + 1;
            end else begin
                consecutive_zeros = 0;
                monitor_clock_cnt = 0;
                monitor_synced    = 1'b0;
            end
        end
    end

    initial begin
        $dumpfile("sgpio_loopback.vcd");
        $dumpvars(0, tb_sgpio_loopback);

        // TEST 1: Reset levels (Clause 7.2)
        #30; tgt_rst_n = 1'b1;
        $display("=== TEST 1: Reset Levels ===");
        check(sclk_bus === 1'b1 && sload_bus === 1'b1 && sdata_bus === 1'b1,
              "SGPIO bus lines not high in reset");
        rst_n = 1'b1; #30;

        // TEST 2: Initial frame transmission (Vendor=4'hC, TX[0]=0x20080129)
        write_reg(2'b00, 32'h0C800000);
        write_reg(2'b10, 32'h20080129);
        $display("=== TEST 2: Frame Transmission & Fig 6 Trace ===");
        repeat (2) @(posedge tgt_frame_received);
        #1;
        check(tgt_led_act === 4'b1001, "Target Activity LEDs mismatch");
        check(tgt_led_loc === 4'b1010, "Target Locate LEDs mismatch");
        check(tgt_led_err === 4'b1100, "Target Error LEDs mismatch");
        check(tgt_vendor_out === 4'hC, "Target Vendor bits mismatch");

        for (bit_idx = 0; bit_idx < 12; bit_idx = bit_idx + 1) begin
            @(negedge sclk_bus);
            $display("  Clock %2d: SLoad = %b, SDataOut = %b", bit_idx, sload_bus, sdata_bus);
        end

        // TEST 3: Dynamic register update across frames
        $display("=== TEST 3: Dynamic Register Update ===");
        write_reg(2'b10, 32'h09212800);
        repeat (2) @(posedge tgt_frame_received);
        #1;
        check(tgt_led_act === 4'b0110 && tgt_led_loc === 4'b0101 && tgt_led_err === 4'b0011,
              "Target failed dynamic update");

        // TEST 4: Hardware activity stretching over bus
        $display("=== TEST 4: Activity Stretching ===");
        write_reg(2'b01, 32'h0F120000); // stretch_act_on = 4'hF
        write_reg(2'b10, 32'h80000000); // Drive 0 activity mode 3'b100
        @(posedge tgt_frame_received);
        @(posedge clk); raw_activity[0] <= 1'b1;
        @(posedge init_frame_done);
        @(posedge clk); raw_activity[0] <= 1'b0;
        @(posedge tgt_frame_received);
        #1;
        check(tgt_led_act[0], "activity pulse not stretched to target");

        // TEST 5: Mid-frame disable completes frame and parks SClock low (Clause 8.4.1)
        $display("=== TEST 5: Mid-Frame Disable ===");
        write_reg(2'b00, 32'h00000000);
        @(posedge init_frame_done);
        #500;
        check(sclk_bus === 1'b0, "SClock did not park low after disable");

        // TEST 6: Re-enable without target lockout
        $display("=== TEST 6: Re-Enable After Disable ===");
        write_reg(2'b00, 32'h05800000);
        @(posedge tgt_frame_received);
        #1;
        check(tgt_synced && tgt_vendor_out === 4'h5, "Target failed to resync on re-enable");

        // TEST 7: Mid-stream reset recovery
        $display("=== TEST 7: Mid-Stream Reset Recovery ===");
        @(negedge sclk_bus); #5;
        rst_n = 1'b0; #25; rst_n = 1'b1;
        write_reg(2'b00, 32'h0A800000);
        @(posedge tgt_frame_received);
        #1;
        check(tgt_synced, "Target locked out after mid-stream reset");

        // TEST 8: 64 ms bus reset timeout (Clause 7.1)
        $display("=== TEST 8: Reset Timeout ===");
        rst_n = 1'b0;
        #(TIMEOUT_CYCLES * 25);
        check(tgt_led_act === 4'b0000 && tgt_led_loc === 4'b0000 && tgt_led_err === 4'b0000,
              "Target LEDs not cleared after reset timeout");

        #100;
        if (errors == 0) $display("PASS: tb_sgpio_loopback (All 8 tests passed)");
        else             $display("FAIL: tb_sgpio_loopback (%0d errors)", errors);
        $finish;
    end

endmodule
