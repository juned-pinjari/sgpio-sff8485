`timescale 1ns/1ps

module tb_sgpio_serializer;

    localparam NUM_DRIVES = 4;

    reg                   clk = 0;
    reg                   rst_n = 0;
    reg                   stream_active = 0;
    reg                   frame_done = 0;
    reg  [2:0]            drive_idx = 0;
    reg  [1:0]            bit_idx = 0;
    reg  [NUM_DRIVES-1:0] act_data = 4'b0101;
    reg  [NUM_DRIVES-1:0] loc_data = 4'b1010;
    reg  [NUM_DRIVES-1:0] err_data = 4'b1100;
    wire                  sdata_out;

    integer errors = 0;
    integer d;

    sgpio_serializer #(.NUM_DRIVES(NUM_DRIVES)) dut (
        .clk(clk), .rst_n(rst_n), .stream_active(stream_active),
        .frame_done(frame_done), .drive_idx(drive_idx), .bit_idx(bit_idx),
        .act_data(act_data), .loc_data(loc_data), .err_data(err_data),
        .sdata_out(sdata_out)
    );

    always #5 clk = ~clk;

    task check_bit;
        input [2:0] drv;
        input [1:0] b;
        input       exp;
        begin
            drive_idx = drv;
            bit_idx   = b;
            #1;
            if (sdata_out !== exp) begin
                errors = errors + 1;
                $display("FAIL: drive=%0d bit=%0d expected=%b got=%b", drv, b, exp, sdata_out);
            end
        end
    endtask

    initial begin
        $dumpfile("sgpio_serializer.vcd");
        $dumpvars(0, tb_sgpio_serializer);

        #10;
        if (sdata_out !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: reset/idle output expected 1, got %b", sdata_out);
        end

        // Release reset while idle so snapshot latches initial vectors
        @(negedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;
        stream_active = 1'b1;

        // Mid-frame glitch immunity: changing act_data[0] must not affect frozen snapshot
        check_bit(3'd0, 2'd0, act_data[0]);
        act_data[0] = ~act_data[0];
        #20;
        if (sdata_out !== ~act_data[0]) begin
            errors = errors + 1;
            $display("FAIL: sdata_out glitched on asynchronous input change");
        end
        act_data[0] = ~act_data[0];

        // Verify all 4 drives x 3 bits
        for (d = 0; d < NUM_DRIVES; d = d + 1) begin
            check_bit(d[2:0], 2'd0, act_data[d]);
            check_bit(d[2:0], 2'd1, loc_data[d]);
            check_bit(d[2:0], 2'd2, err_data[d]);
        end

        // Unsupported drives and invalid bit_idx tristate to 1'b1
        check_bit(3'd4, 2'd0, 1'b1);
        check_bit(3'd7, 2'd2, 1'b1);
        check_bit(3'd0, 2'd3, 1'b1);

        @(posedge clk);
        rst_n = 1'b0;
        #1;
        if (sdata_out !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: sdata_out not 1 during reset");
        end

        if (errors == 0) $display("PASS: tb_sgpio_serializer");
        else             $display("FAIL: tb_sgpio_serializer (%0d errors)", errors);
        $finish;
    end

endmodule
