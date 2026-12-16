`timescale 1ns/1ps

module tb_sgpio_target;

    localparam NUM_DRIVES     = 4;
    localparam TIMEOUT_CYCLES = 50; // Scaled for fast simulation

    reg                   clk = 0;
    reg                   rst_n = 0;
    reg                   sclk_in = 1;
    reg                   sload_in = 1;
    reg                   sdata_in_pin = 1;
    wire                  sdata_out_pin;
    wire [NUM_DRIVES-1:0] led_act, led_loc, led_err;
    wire [3:0]            vendor_out;
    wire                  stream_synced, frame_received;

    integer errors = 0;
    integer i;

    sgpio_target #(
        .NUM_DRIVES(NUM_DRIVES), .TIMEOUT_CYCLES(TIMEOUT_CYCLES)
    ) uut (
        .clk(clk), .rst_n(rst_n),
        .sclk_in(sclk_in), .sload_in(sload_in), .sdata_in_pin(sdata_in_pin),
        .sdata_out_pin(sdata_out_pin),
        .led_act(led_act), .led_loc(led_loc), .led_err(led_err),
        .vendor_out(vendor_out),
        .stream_synced(stream_synced), .frame_received(frame_received)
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

    task send_bit;
        input sload_val, sdata_val;
        begin
            sload_in <= sload_val; sdata_in_pin <= sdata_val; sclk_in <= 1'b1; #250;
            sclk_in  <= 1'b0; #250;
        end
    endtask

    task send_frame;
        input [3:0]  vbits;
        input [11:0] sdata_vec; // Bit [0] = OD0.0 ... Bit [11] = OD3.2
        begin
            for (i = 0; i < 12; i = i + 1)
                send_bit((i < 4) ? vbits[i] : (i == 11), sdata_vec[i]);
        end
    endtask

    initial begin
        $dumpfile("sgpio_target.vcd");
        $dumpvars(0, uut);

        #40 rst_n = 1'b1;
        #40;
        check(!stream_synced && led_act === 4'b0000, "target not clean after reset");

        // 1. Sync preamble: >= 5 zeros on SLoad followed by 1 (Clause 7.3)
        repeat (6) send_bit(1'b0, 1'b1);
        send_bit(1'b1, 1'b1);
        #50;
        check(stream_synced, "target failed to sync on >=5 zeros + 1");

        // 2. Send 12-bit frame: vendor=4'b1010, Act=1001, Loc=1010, Err=1100
        //    D0=001, D1=010, D2=100, D3=111 -> 12'b111_100_010_001
        send_frame(4'b1010, 12'b111_100_010_001);
        #50;
        check(led_act === 4'b1001 && led_loc === 4'b1010 && led_err === 4'b1100,
              "LED outputs mismatch");
        check(vendor_out === 4'b1010, "vendor_out mismatch");

        // 3. 64 ms reset timeout (Clause 7.1): all lines high clears LEDs & sync
        sclk_in <= 1'b1; sload_in <= 1'b1; sdata_in_pin <= 1'b1;
        #(TIMEOUT_CYCLES * 25);
        check(led_act === 4'b0000 && led_loc === 4'b0000 &&
              led_err === 4'b0000 && !stream_synced,
              "reset timeout failed to clear outputs");

        if (errors == 0) $display("PASS: tb_sgpio_target");
        else             $display("FAIL: tb_sgpio_target (%0d errors)", errors);
        $finish;
    end

endmodule
