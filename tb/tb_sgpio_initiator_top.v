`timescale 1ns/1ps

module tb_sgpio_initiator_top;

    localparam NUM_DRIVES = 4;
    localparam CLK_DIV    = 8;
    localparam BASE_DIV   = 10;

    reg                   clk = 0;
    reg                   rst_n = 0;
    reg  [1:0]            addr = 0;
    reg  [31:0]           wr_data = 0;
    reg                   wr_en = 0;
    wire [31:0]           rd_data;
    reg  [NUM_DRIVES-1:0] raw_activity = 0;
    wire                  sclk_out, sload_out, sdata_out, frame_done;

    integer    errors = 0;
    integer    bit_count;
    reg [11:0] captured_sdata;
    reg [3:0]  captured_vendor;

    sgpio_initiator_top #(
        .NUM_DRIVES(NUM_DRIVES), .CLK_DIV(CLK_DIV), .BASE_DIV(BASE_DIV)
    ) uut (
        .clk(clk), .rst_n(rst_n), .addr(addr), .wr_data(wr_data),
        .wr_en(wr_en), .rd_data(rd_data), .raw_activity(raw_activity),
        .sclk_out(sclk_out), .sload_out(sload_out),
        .sdata_out(sdata_out), .frame_done(frame_done)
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
        input [31:0] data;
        begin
            @(posedge clk);
            addr <= reg_addr; wr_data <= data; wr_en <= 1'b1;
            @(posedge clk);
            wr_en <= 1'b0; #1;
        end
    endtask

    initial begin
        $dumpfile("sgpio_initiator_top.vcd");
        $dumpvars(0, tb_sgpio_initiator_top);

        // 1. Reset levels (Clause 7.2)
        #25;
        check(sclk_out === 1'b1 && sload_out === 1'b1 && sdata_out === 1'b1,
              "bus lines not high during reset");

        rst_n = 1'b1;
        #25;

        // 2. CFG[0] default readback (Table 14)
        addr = 2'b00; #1;
        check(rd_data === 32'h04200000, "CFG[0] default readback mismatch");

        // 3. Enable + Vendor=4'hA, then TX[0]: D0=011, D1=100, D2=101, D3=010 (Err,Loc,Act)
        write_reg(2'b00, 32'h0A800000);
        write_reg(2'b10, 32'h28012108);

        // 4. Sample 12-bit frame on SClock falling edges (Clause 7.3 & Fig. 6)
        @(negedge sclk_out);
        for (bit_count = 0; bit_count < 12; bit_count = bit_count + 1) begin
            captured_sdata[bit_count] = sdata_out;
            if (bit_count < 4)
                captured_vendor[bit_count] = sload_out;
            else
                check(sload_out === (bit_count == 11), "unexpected SLoad level in frame");
            @(negedge sclk_out);
        end

        check(captured_sdata  === 12'b010_101_100_011, "serial SDataOut stream mismatch");
        check(captured_vendor === 4'hA,                "captured L0..L3 vendor bits mismatch");

        #200;
        if (errors == 0) $display("PASS: tb_sgpio_initiator_top");
        else             $display("FAIL: tb_sgpio_initiator_top (%0d errors)", errors);
        $finish;
    end

endmodule
