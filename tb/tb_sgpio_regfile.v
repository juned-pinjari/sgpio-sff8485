`timescale 1ns/1ps

module tb_sgpio_regfile;

    reg         clk = 0;
    reg         rst_n = 0;
    reg  [1:0]  addr = 0;
    reg  [31:0] wr_data = 0;
    reg         wr_en = 0;
    wire [31:0] rd_data;
    wire        gpio_enable;
    wire [3:0]  vendor_bits, blink_rate_a, blink_rate_b, max_act_on;
    wire [3:0]  force_act_off, stretch_act_on, stretch_act_off;
    wire [2:0]  drive0_act, drive0_err, drive1_act, drive1_err;
    wire [2:0]  drive2_act, drive2_err, drive3_act, drive3_err;
    wire [2:0]  drive4_act, drive4_err, drive5_act, drive5_err;
    wire [2:0]  drive6_act, drive6_err, drive7_act, drive7_err;
    wire [1:0]  drive0_loc, drive1_loc, drive2_loc, drive3_loc;
    wire [1:0]  drive4_loc, drive5_loc, drive6_loc, drive7_loc;
    integer     errors = 0;

    sgpio_regfile #(.NUM_DRIVES(8)) dut (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wr_data(wr_data),
        .wr_en(wr_en), .rd_data(rd_data),
        .gpio_enable(gpio_enable), .vendor_bits(vendor_bits),
        .blink_rate_a(blink_rate_a), .blink_rate_b(blink_rate_b),
        .max_act_on(max_act_on), .force_act_off(force_act_off),
        .stretch_act_on(stretch_act_on), .stretch_act_off(stretch_act_off),
        .drive0_act(drive0_act), .drive0_loc(drive0_loc), .drive0_err(drive0_err),
        .drive1_act(drive1_act), .drive1_loc(drive1_loc), .drive1_err(drive1_err),
        .drive2_act(drive2_act), .drive2_loc(drive2_loc), .drive2_err(drive2_err),
        .drive3_act(drive3_act), .drive3_loc(drive3_loc), .drive3_err(drive3_err),
        .drive4_act(drive4_act), .drive4_loc(drive4_loc), .drive4_err(drive4_err),
        .drive5_act(drive5_act), .drive5_loc(drive5_loc), .drive5_err(drive5_err),
        .drive6_act(drive6_act), .drive6_loc(drive6_loc), .drive6_err(drive6_err),
        .drive7_act(drive7_act), .drive7_loc(drive7_loc), .drive7_err(drive7_err)
    );

    always #5 clk = ~clk;

    task write_reg;
        input [1:0]  a;
        input [31:0] d;
        begin
            @(negedge clk);
            addr    = a;
            wr_data = d;
            wr_en   = 1'b1;
            @(negedge clk);
            wr_en   = 1'b0;
        end
    endtask

    task check_read;
        input [1:0]  a;
        input [31:0] exp;
        begin
            addr = a;
            #1;
            if (rd_data !== exp) begin
                errors = errors + 1;
                $display("FAIL: addr=%0d expected=%h got=%h", a, exp, rd_data);
            end
        end
    endtask

    initial begin
        $dumpfile("sgpio_regfile.vcd");
        $dumpvars(0, tb_sgpio_regfile);

        // Reset defaults (Tables 14, 15, 24)
        #1;
        check_read(2'b00, 32'h08200000); // NUM_DRIVES=8, CFG_COUNT=2
        check_read(2'b01, 32'h00120000); // FORCE_OFF=1, MAX_ON=2
        check_read(2'b10, 32'hA0A0A0A0);
        check_read(2'b11, 32'hA0A0A0A0);

        rst_n = 1'b1;
        write_reg(2'b00, 32'h0F800000);  // gpio_enable=1, vendor_bits=4'hF
        check_read(2'b00, 32'h08A00000); // RO fields preserved, bit 23=1
        if (vendor_bits !== 4'hF || gpio_enable !== 1'b1) begin
            errors = errors + 1;
            $display("FAIL: CFG[0] control outputs mismatch");
        end

        write_reg(2'b01, 32'h65432100);
        check_read(2'b01, 32'h65432100);

        write_reg(2'b10, 32'h12345678);
        check_read(2'b10, 32'h12345678);

        write_reg(2'b11, 32'h87654321);
        check_read(2'b11, 32'h87654321);

        // Verify Table 24 Note 4 byte mapping (TX[0]=0x12345678, TX[1]=0x87654321)
        if ({drive0_act, drive0_loc, drive0_err} !== 8'h12 ||
            {drive1_act, drive1_loc, drive1_err} !== 8'h34 ||
            {drive2_act, drive2_loc, drive2_err} !== 8'h56 ||
            {drive3_act, drive3_loc, drive3_err} !== 8'h78 ||
            {drive4_act, drive4_loc, drive4_err} !== 8'h87) begin
            errors = errors + 1;
            $display("FAIL: TX drive byte mapping incorrect");
        end

        if (errors == 0) $display("PASS: tb_sgpio_regfile");
        else             $display("FAIL: tb_sgpio_regfile (%0d errors)", errors);
        $finish;
    end

endmodule
