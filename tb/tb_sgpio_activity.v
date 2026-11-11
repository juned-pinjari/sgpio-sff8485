`timescale 1ns / 1ps

module tb_sgpio_activity;

    localparam NUM_DRIVES = 2;
    localparam BASE_DIV = 1;

    reg clk;
    reg rst_n;
    reg [NUM_DRIVES-1:0] raw_activity;
    reg blink_a;
    reg blink_b;
    reg [3:0] max_act_on;
    reg [3:0] force_act_off;
    reg [3:0] stretch_act_on;
    reg [3*NUM_DRIVES-1:0] act_mode;
    reg [2*NUM_DRIVES-1:0] loc_mode;
    reg [3*NUM_DRIVES-1:0] err_mode;

    wire [NUM_DRIVES-1:0] stretched_act;
    wire [NUM_DRIVES-1:0] act_data;
    wire [NUM_DRIVES-1:0] loc_data;
    wire [NUM_DRIVES-1:0] err_data;

    reg tick_64th;
    integer errors;

    sgpio_activity #(
        .NUM_DRIVES(NUM_DRIVES)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .tick_64th(tick_64th),
        .raw_activity(raw_activity),
        .blink_a(blink_a),
        .blink_b(blink_b),
        .max_act_on(max_act_on),
        .force_act_off(force_act_off),
        .stretch_act_on(stretch_act_on),
        .act_mode(act_mode),
        .loc_mode(loc_mode),
        .err_mode(err_mode),
        .stretched_act(stretched_act),
        .act_data(act_data),
        .loc_data(loc_data),
        .err_data(err_data)
    );

    always #5 clk = ~clk;

    task check_outputs;
        input expected_act;
        input expected_loc;
        input expected_err;
        begin
            #1;
            if (act_data[0] !== expected_act ||
                loc_data[0] !== expected_loc ||
                err_data[0] !== expected_err) begin
                errors = errors + 1;
                $display("ERROR: unexpected resolved outputs at %0t", $time);
            end
        end
    endtask

    initial begin
        $dumpfile("sgpio_activity.vcd");
        $dumpvars(0, uut);

        errors = 0;
        clk = 1'b0;
        rst_n = 1'b0;
        tick_64th = 1'b1;
        raw_activity = 2'b00;
        blink_a = 1'b0;
        blink_b = 1'b1;
        max_act_on = 4'd15;
        force_act_off = 4'd0;
        stretch_act_on = 4'd1;
        act_mode = 6'b000000;
        loc_mode = 4'b0000;
        err_mode = 6'b000000;

        #6;
        if (stretched_act !== 2'b00) begin
            errors = errors + 1;
            $display("ERROR: reset did not clear stretched activity");
        end

        rst_n = 1'b1;
        act_mode[2:0] = 3'b100;
        loc_mode[1:0] = 2'b10;
        err_mode[2:0] = 3'b110;
        raw_activity[0] = 1'b1;
        @(posedge clk);
        #1;
        if (!stretched_act[0]) begin
            errors = errors + 1;
            $display("ERROR: activity pulse did not enter ACT_ON");
        end

        raw_activity[0] = 1'b0;
        @(posedge clk);
        if (!stretched_act[0]) begin
            errors = errors + 1;
            $display("ERROR: activity was not stretched");
        end
        @(posedge clk);
        #1;
        if (stretched_act[0]) begin
            errors = errors + 1;
            $display("ERROR: activity did not leave ACT_ON after stretch time");
        end

        max_act_on = 4'd0;
        raw_activity[0] = 1'b1;
        @(posedge clk);
        @(posedge clk);
        @(posedge clk);
        #1;
        if (!stretched_act[0]) begin
            errors = errors + 1;
            $display("ERROR: max_act_on code 0 did not disable the maximum");
        end
        raw_activity[0] = 1'b0;
        repeat (4) @(posedge clk);

        check_outputs(1'b0, 1'b0, 1'b1);
        blink_a = 1'b1;
        blink_b = 1'b0;
        check_outputs(1'b0, 1'b1, 1'b0);

        act_mode[5:3] = 3'b001;
        loc_mode[3:2] = 2'b01;
        err_mode[5:3] = 3'b001;
        #1;
        if (act_data[1] !== 1'b1 || loc_data[1] !== 1'b1 ||
            err_data[1] !== 1'b1) begin
            errors = errors + 1;
            $display("ERROR: constant mode resolution failed");
        end

        if (errors == 0)
            $display("TEST PASSED");
        else
            $display("TEST FAILED with %0d errors", errors);
        $finish;
    end

endmodule
