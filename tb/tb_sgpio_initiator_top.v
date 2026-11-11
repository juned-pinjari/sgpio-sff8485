`timescale 1ns / 1ps

module tb_sgpio_initiator_top;

    localparam NUM_DRIVES = 4;
    localparam CLK_DIV    = 8;   // 8 cycles per SClock
    localparam BASE_DIV   = 10;  // 10 cycles for fast base tick

    reg         clk;
    reg         rst_n;
    reg  [1:0]  addr;
    reg  [31:0] wr_data;
    reg         wr_en;
    wire [31:0] rd_data;

    reg  [NUM_DRIVES-1:0] raw_activity;

    wire        sclk_out;
    wire        sload_out;
    wire        sdata_out;
    wire        frame_done;

    integer errors;
    integer bit_count;
    reg [11:0] captured_sdata;
    reg [3:0]  captured_vendor;

    sgpio_initiator_top #(
        .NUM_DRIVES(NUM_DRIVES),
        .CLK_DIV(CLK_DIV),
        .BASE_DIV(BASE_DIV)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .addr(addr),
        .wr_data(wr_data),
        .wr_en(wr_en),
        .rd_data(rd_data),
        .raw_activity(raw_activity),
        .sclk_out(sclk_out),
        .sload_out(sload_out),
        .sdata_out(sdata_out),
        .frame_done(frame_done)
    );

    // 50 MHz clock (20 ns period)
    always #10 clk = ~clk;

    task write_reg(input [1:0] reg_addr, input [31:0] data);
        begin
            @(posedge clk);
            addr    <= reg_addr;
            wr_data <= data;
            wr_en   <= 1'b1;
            @(posedge clk);
            wr_en   <= 1'b0;
            #1;
        end
    endtask

    initial begin
        $dumpfile("sgpio_initiator_top.vcd");
        $dumpvars(0, tb_sgpio_initiator_top);

        errors       = 0;
        clk          = 1'b0;
        rst_n        = 1'b0;
        addr         = 2'b00;
        wr_data      = 32'd0;
        wr_en        = 1'b0;
        raw_activity = {NUM_DRIVES{1'b0}};

        // 1. Check Reset Levels (Clause 7.2)
        #25;
        if (sclk_out !== 1'b1 || sload_out !== 1'b1 || sdata_out !== 1'b1) begin
            errors = errors + 1;
            $display("ERROR: Bus lines not high during reset! sclk=%b sload=%b sdata=%b",
                     sclk_out, sload_out, sdata_out);
        end

        rst_n = 1'b1;
        #25;

        // 2. Check Default Readback of CFG[0]
        addr = 2'b00;
        #1;
        if (rd_data !== 32'h04000040) begin
            errors = errors + 1;
            $display("ERROR: CFG[0] default readback mismatch! Expected 32'h04000040, got 32'h%08h", rd_data);
        end

        // 3. Configure CFG[0] -> Enable=1, Vendor Bits = 4'hA (4'b1010)
        write_reg(2'b00, 32'h0A000010);

        // 4. Configure TX[0] with specific LED states:
        // Drive 0 (Byte 3): Act=1, Loc=1, Err=0 -> 8'b00101000 = 8'h28
        // Drive 1 (Byte 2): Act=0, Loc=0, Err=1 -> 8'b00000001 = 8'h01
        // Drive 2 (Byte 1): Act=1, Loc=0, Err=1 -> 8'b00100001 = 8'h21
        // Drive 3 (Byte 0): Act=0, Loc=1, Err=0 -> 8'b00001000 = 8'h08
        write_reg(2'b10, 32'h28012108);

        // 5. Sample Serial Bus on Falling Edges of SClock (Receiver behavior per Clause 7.3)
        // Wait for first data bit (stream starts)
        @(negedge sclk_out);

        // Capture 12 data bits (OD0.0 through OD3.2)
        for (bit_count = 0; bit_count < 12; bit_count = bit_count + 1) begin
            captured_sdata[bit_count] = sdata_out;

            // Vendor bits ride concurrently on SLoad during first 4 clocks (Fig 6)
            if (bit_count < 4) begin
                captured_vendor[bit_count] = sload_out;
            end else if (bit_count == 11) begin
                // OD3.2 has SLoad = 1 (Sync pulse!)
                if (sload_out !== 1'b1) begin
                    errors = errors + 1;
                    $display("ERROR: sload_out is not 1 on OD3.2 (bit 11)!");
                end
            end else begin
                // Clocks 4..10 must be 0 (>=5 zeros rule)
                if (sload_out !== 1'b0) begin
                    errors = errors + 1;
                    $display("ERROR: sload_out is not 0 during clock %0d!", bit_count);
                end
            end

            @(negedge sclk_out);
        end

        // 6. Verify Captured Data Stream:
        // D0: Act=1, Loc=1, Err=0 -> bits [2:0] = 3'b011
        // D1: Act=0, Loc=0, Err=1 -> bits [5:3] = 3'b100
        // D2: Act=1, Loc=0, Err=1 -> bits [8:6] = 3'b101
        // D3: Act=0, Loc=1, Err=0 -> bits [11:9] = 3'b010
        if (captured_sdata !== 12'b010_101_100_011) begin
            errors = errors + 1;
            $display("ERROR: Serial stream mismatch! Expected 12'b010101100011, got 12'b%b", captured_sdata);
        end

        // Verify Captured Vendor Bits: 4'hA -> L0=0, L1=1, L2=0, L3=1
        if (captured_vendor !== 4'b1010) begin
            errors = errors + 1;
            $display("ERROR: Vendor bits mismatch! Expected 4'b1010, got 4'b%b", captured_vendor);
        end

        #200;
        if (errors == 0)
            $display("TEST PASSED: sgpio_initiator_top verified successfully!");
        else
            $display("TEST FAILED: sgpio_initiator_top encountered %0d errors", errors);

        $finish;
    end

endmodule
