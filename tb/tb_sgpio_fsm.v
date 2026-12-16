`timescale 1ns/1ps

module tb_sgpio_fsm;

    reg        clk = 0;
    reg        rst_n = 0;
    reg        enable = 0;
    reg  [3:0] vendor_bits = 4'b1010; // L0=0, L1=1, L2=0, L3=1

    wire       sclk_out, sclk_rise, sclk_fall;
    wire       sload_out, stream_active, frame_done;
    wire [2:0] drive_idx;
    wire [1:0] bit_idx;

    integer errors = 0;
    integer i;
    reg exp_sload;

    sgpio_clk_gen #(.CLK_DIV(4)) u_clk_gen (
        .clk(clk), .rst_n(rst_n), .enable(enable), .active(stream_active),
        .sclk_out(sclk_out), .sclk_rise(sclk_rise), .sclk_fall(sclk_fall)
    );

    sgpio_fsm #(.NUM_DRIVES(4)) u_fsm (
        .clk(clk), .rst_n(rst_n), .enable(enable),
        .sclk_rise(sclk_rise), .sclk_fall(sclk_fall), .vendor_bits(vendor_bits),
        .sload_out(sload_out), .drive_idx(drive_idx), .bit_idx(bit_idx),
        .stream_active(stream_active), .frame_done(frame_done)
    );

    always #5 clk = ~clk;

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

    task step_sclk_rise;
        begin
            @(posedge sclk_rise);
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        $dumpfile("sgpio_fsm.vcd");
        $dumpvars(0, tb_sgpio_fsm);

        #12;
        check(sload_out === 1'b1 && stream_active === 1'b0, "reset level wrong");

        rst_n = 1'b1;
        @(posedge clk);
        #1;
        check(sload_out === 1'b0 && stream_active === 1'b0, "idle level wrong");

        enable = 1'b1;

        // Verify full 12-bit Fig. 6 frame: L0..L3 (0..3), zeros (4..10), sync 1 (11)
        for (i = 0; i < 12; i = i + 1) begin
            step_sclk_rise();
            exp_sload = (i < 4) ? vendor_bits[i] : (i == 11);
            check(sload_out === exp_sload && drive_idx === (i / 3) && bit_idx === (i % 3),
                  "frame bit position or sload_out mismatch");
        end

        // Next rising edge wraps to frame 2 (OD0.0, L0) and pulses frame_done
        step_sclk_rise();
        check(frame_done && drive_idx === 3'd0 && bit_idx === 2'd0 && sload_out === vendor_bits[0],
              "frame restart / frame_done failed");

        #40;
        if (errors == 0) $display("PASS: tb_sgpio_fsm");
        else             $display("FAIL: tb_sgpio_fsm (%0d errors)", errors);
        $finish;
    end

endmodule
