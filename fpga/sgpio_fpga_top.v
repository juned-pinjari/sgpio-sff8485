module sgpio_fpga_top (
    input  wire        clk_50m,
    input  wire        key_rst_n,
    input  wire [3:0]  sw_activity,

    // External SGPIO 3-wire bus pins
    output wire        sgpio_sclk_out,
    output wire        sgpio_sload_out,
    output wire        sgpio_sdata_out,

    // Onboard status LEDs from Target receiver
    output wire [3:0]  led_act_out,
    output wire [3:0]  led_loc_out,
    output wire [3:0]  led_err_out,
    output wire [3:0]  led_vendor_out,
    output wire        led_synced
);

    // Textbook Asynchronous Assert, Synchronous Deassert Reset Synchronizer
    reg [1:0] rst_sync;
    always @(posedge clk_50m or negedge key_rst_n) begin
        if (!key_rst_n)
            rst_sync <= 2'b00;
        else
            rst_sync <= {rst_sync[0], 1'b1};
    end
    wire rst_n = rst_sync[1];

    // 2-FF Synchronizer on manual switch activity inputs to prevent metastability
    reg [3:0] sw_sync_0;
    reg [3:0] sw_sync_1;
    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) begin
            sw_sync_0 <= 4'b0000;
            sw_sync_1 <= 4'b0000;
        end else begin
            sw_sync_0 <= sw_activity;
            sw_sync_1 <= sw_sync_0;
        end
    end
    wire [3:0] sync_sw_activity = sw_sync_1;

    // Power-on configuration sequencer for standalone FPGA demo
    reg [1:0]  init_addr;
    reg [31:0] init_wr_data;
    reg        init_wr_en;
    reg [7:0]  cfg_seq_state;

    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) begin
            init_addr     <= 2'b00;
            init_wr_data  <= 32'd0;
            init_wr_en    <= 1'b0;
            cfg_seq_state <= 8'd0;
        end else begin
            case (cfg_seq_state)
                8'd0: begin
                    cfg_seq_state <= cfg_seq_state + 1'b1;
                    init_wr_en    <= 1'b0;
                end

                8'd10: begin
                    // Step 1: Write CFG[1] (Table 15: Stretch on=F, Force off=1, Max on=2, Blink B/A=0)
                    init_addr     <= 2'b01;
                    init_wr_data  <= 32'h0F120000; // Stretch on = 15/64s
                    init_wr_en    <= 1'b1;
                    cfg_seq_state <= cfg_seq_state + 1'b1;
                end

                8'd12: begin
                    // Step 2: Write TX[0]
                    // Drive 0: Stretched Activity, Drive 1: Blink A, Drive 2: Locate, Drive 3: Error
                    init_addr     <= 2'b10;
                    init_wr_data  <= 32'h80400801;
                    init_wr_en    <= 1'b1;
                    cfg_seq_state <= cfg_seq_state + 1'b1;
                end

                8'd14: begin
                    // Step 3: Write CFG[0] (Table 14: Enable=1 at bit 23, Vendor Bits=4'h0 per 8.3)
                    init_addr     <= 2'b00;
                    init_wr_data  <= 32'h00800000;
                    init_wr_en    <= 1'b1;
                    cfg_seq_state <= cfg_seq_state + 1'b1;
                end

                8'd16: begin
                    init_wr_en    <= 1'b0;
                    cfg_seq_state <= 8'd100; // Configuration complete
                end

                default: begin
                    init_wr_en <= 1'b0;
                    if (cfg_seq_state < 8'd100)
                        cfg_seq_state <= cfg_seq_state + 1'b1;
                end
            endcase
        end
    end

    // SGPIO bus internal wires
    wire sclk_line;
    wire sload_line;
    wire sdata_line;

    assign sgpio_sclk_out  = sclk_line;
    assign sgpio_sload_out = sload_line;
    assign sgpio_sdata_out = sdata_line;

    // Initiator instance
    sgpio_initiator_top #(
        .NUM_DRIVES(4),
        .CLK_DIV(500),              // 100 kHz SClock from 50 MHz
        .BASE_DIV(781_250)          // Standard 1/64s base tick
    ) u_initiator (
        .clk(clk_50m),
        .rst_n(rst_n),
        .addr(init_addr),
        .wr_data(init_wr_data),
        .wr_en(init_wr_en),
        .rd_data(),
        .raw_activity(sync_sw_activity),
        .sclk_out(sclk_line),
        .sload_out(sload_line),
        .sdata_out(sdata_line),
        .frame_done()
    );

    // Target instance (loopback receiver)
    sgpio_target #(
        .NUM_DRIVES(4),
        .TIMEOUT_CYCLES(3_200_000)  // 64 ms at 50 MHz
    ) u_target (
        .clk(clk_50m),
        .rst_n(rst_n),
        .sclk_in(sclk_line),
        .sload_in(sload_line),
        .sdata_in_pin(sdata_line),
        .sdata_out_pin(),
        .led_act(led_act_out),
        .led_loc(led_loc_out),
        .led_err(led_err_out),
        .vendor_out(led_vendor_out),
        .stream_synced(led_synced),
        .frame_received()
    );

endmodule
