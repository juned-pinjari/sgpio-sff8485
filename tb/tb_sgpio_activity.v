`timescale 1ns/1ps

module tb_sgpio_activity;

    localparam NUM_DRIVES = 2;

    reg                   clk = 0;
    reg                   rst_n = 0;
    reg                   tick_64th = 1;
    reg  [NUM_DRIVES-1:0] raw_activity = 0;
    reg                   blink_a = 0;
    reg                   blink_b = 1;
    reg  [3:0]            max_act_on = 4'd15;
    reg  [3:0]            force_act_off = 4'd0;
    reg  [3:0]            stretch_act_on = 4'd1;
    reg  [3:0]            stretch_act_off = 4'd0;
    reg  [3*NUM_DRIVES-1:0] act_mode = 0;
    reg  [2*NUM_DRIVES-1:0] loc_mode = 0;
    reg  [3*NUM_DRIVES-1:0] err_mode = 0;

    wire [NUM_DRIVES-1:0] stretched_act, act_data, loc_data, err_data;
    integer errors = 0;

    sgpio_activity #(.NUM_DRIVES(NUM_DRIVES)) uut (
        .clk(clk), .rst_n(rst_n), .tick_64th(tick_64th),
        .raw_activity(raw_activity), .blink_a(blink_a), .blink_b(blink_b),
        .max_act_on(max_act_on), .force_act_off(force_act_off),
        .stretch_act_on(stretch_act_on), .stretch_act_off(stretch_act_off),
        .act_mode(act_mode), .loc_mode(loc_mode), .err_mode(err_mode),
        .stretched_act(stretched_act),
        .act_data(act_data), .loc_data(loc_data), .err_data(err_data)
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

    // Check stretched_act[0] after each of the next n clock edges
    task expect_act;
        input            val;
        input integer    n;
        input [8*64-1:0] msg;
        integer          k;
        begin
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk); #1;
                check(stretched_act[0] === val, msg);
            end
        end
    endtask

    initial begin
        $dumpfile("sgpio_activity.vcd");
        $dumpvars(0, uut);

        #6;
        check(stretched_act === 2'b00, "reset did not clear stretched_act");

        // 1. Stretch ON = (1+1) = 2 ticks
        rst_n = 1'b1;
        act_mode[2:0]   = 3'b100;
        loc_mode[1:0]   = 2'b10;
        err_mode[2:0]   = 3'b110;
        raw_activity[0] = 1'b1;
        @(posedge clk); #1;
        check(stretched_act[0], "pulse did not enter ACT_ON");

        raw_activity[0] = 1'b0;
        @(posedge clk);
        check(stretched_act[0], "activity was not stretched");
        @(posedge clk); #1;
        check(!stretched_act[0], "activity did not expire after stretch time");

        // 2. MAX_ACT_ON = 0 disables cap
        max_act_on      = 4'd0;
        raw_activity[0] = 1'b1;
        repeat (3) @(posedge clk); #1;
        check(stretched_act[0], "max_act_on=0 did not disable max limit");
        raw_activity[0] = 1'b0;
        repeat (4) @(posedge clk);

        // 3. Mode muxes (blink_a/blink_b & constant ON)
        #1; check({act_data[0], loc_data[0], err_data[0]} === 3'b001, "mux check 1 failed");
        blink_a = 1'b1; blink_b = 1'b0;
        #1; check({act_data[0], loc_data[0], err_data[0]} === 3'b010, "mux check 2 failed");

        act_mode[5:3] = 3'b001;
        loc_mode[3:2] = 2'b01;
        err_mode[5:3] = 3'b001;
        #1; check({act_data[1], loc_data[1], err_data[1]} === 3'b111, "constant ON mode failed");

        // tick_64th is held high, so every clk edge below is one 1/64 s tick.
        raw_activity = 0;
        repeat (4) @(posedge clk); #1;
        check(!stretched_act[0], "drive 0 not idle before stretch-off tests");

        // 4. STRETCH_ACT_OFF = 3 (Table 19): after the 2-tick stretch expires,
        //    new activity is held off for 3 ticks before ACT_ON can re-enter.
        //    With STRETCH_ACT_OFF = 0 the drive would turn on again one tick later.
        stretch_act_on  = 4'd1;
        stretch_act_off = 4'd3;
        raw_activity[0] = 1'b1;
        @(posedge clk); #1;
        check(stretched_act[0], "stretch-off: pulse did not enter ACT_ON");
        raw_activity[0] = 1'b0;
        @(posedge clk); #1;
        check(stretched_act[0], "stretch-off: activity was not stretched");
        @(posedge clk); #1;
        check(!stretched_act[0], "stretch-off: stretch did not expire");
        raw_activity[0] = 1'b1;
        expect_act(1'b0, 3, "stretch-off: activity re-entered during STRETCH_ACT_OFF");
        @(posedge clk); #1;
        check(stretched_act[0], "stretch-off: activity did not resume after off time");
        raw_activity[0] = 1'b0;
        repeat (8) @(posedge clk); #1;

        // 5. MAX_ACT_ON expiry with STRETCH_ACT_OFF > FORCE_ACT_OFF x 8
        //    (Clause 8.4.2.3): off time is max(8, 12) = 12 ticks.
        max_act_on      = 4'd1;   // 16 ticks
        force_act_off   = 4'd1;   // 8 ticks
        stretch_act_off = 4'd12;  // 12 ticks
        raw_activity[0] = 1'b1;
        expect_act(1'b1, 16, "max-on: activity dropped before MAX_ACT_ON");
        expect_act(1'b0, 13, "max-on: off time shorter than STRETCH_ACT_OFF");
        @(posedge clk); #1;
        check(stretched_act[0], "max-on: activity did not resume after 12-tick off time");
        raw_activity[0] = 1'b0;
        repeat (20) @(posedge clk); #1;

        // 6. Same, but FORCE_ACT_OFF x 8 is the larger value: off time is 8 ticks.
        stretch_act_off = 4'd2;
        raw_activity[0] = 1'b1;
        expect_act(1'b1, 16, "max-on/force: activity dropped before MAX_ACT_ON");
        expect_act(1'b0, 9,  "max-on/force: off time shorter than FORCE_ACT_OFF");
        @(posedge clk); #1;
        check(stretched_act[0], "max-on/force: activity did not resume after 8-tick off time");
        raw_activity[0] = 1'b0;

        if (errors == 0) $display("PASS: tb_sgpio_activity");
        else             $display("FAIL: tb_sgpio_activity (%0d errors)", errors);
        $finish;
    end

endmodule
