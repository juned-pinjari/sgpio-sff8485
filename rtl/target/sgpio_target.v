module sgpio_target #(
    parameter NUM_DRIVES     = 4,
    parameter TIMEOUT_CYCLES = 3_200_000   // 64 ms at 50 MHz (Clause 7.1)
)(
    input  wire                         clk,
    input  wire                         rst_n,

    // SGPIO bus input pins (from Initiator)
    input  wire                         sclk_in,
    input  wire                         sload_in,
    input  wire                         sdata_in_pin,

    // SGPIO bus output pin (optional SDataIn to Initiator, released high)
    output wire                         sdata_out_pin,

    // Target LED indicator outputs (Clause 7.1)
    output reg  [NUM_DRIVES-1:0]        led_act,
    output reg  [NUM_DRIVES-1:0]        led_loc,
    output reg  [NUM_DRIVES-1:0]        led_err,
    output reg  [3:0]                   vendor_out,

    // Status signals
    output reg                          stream_synced,
    output reg                          frame_received
);

    // SDataIn pin is released high (Clause 7.4)
    assign sdata_out_pin = 1'b1;

    // 2-stage input synchronizers
    reg [1:0] sclk_sync_reg;
    reg [1:0] sload_sync_reg;
    reg [1:0] sdata_sync_reg;
    reg       sclk_d;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sclk_sync_reg  <= 2'b11;
            sload_sync_reg <= 2'b11;
            sdata_sync_reg <= 2'b11;
            sclk_d         <= 1'b1;
        end else begin
            sclk_sync_reg  <= {sclk_sync_reg[0],  sclk_in};
            sload_sync_reg <= {sload_sync_reg[0], sload_in};
            sdata_sync_reg <= {sdata_sync_reg[0], sdata_in_pin};
            sclk_d         <= sclk_sync_reg[1];
        end
    end

    wire sclk_sync  = sclk_sync_reg[1];
    wire sload_sync = sload_sync_reg[1];
    wire sdata_sync = sdata_sync_reg[1];

    // Falling edge of SClock is the data sampling edge (Table 5 & Clause 7.3)
    wire sclk_fall = (sclk_d == 1'b1) && (sclk_sync == 1'b0);

    reg [3:0]            zero_cnt;
    reg [4:0]            drive_cnt;
    reg [1:0]            bit_cnt;

    reg [NUM_DRIVES-1:0] temp_act;
    reg [NUM_DRIVES-1:0] temp_loc;
    reg [NUM_DRIVES-1:0] temp_err;
    reg [3:0]            temp_vendor;

    reg [31:0]           timeout_cnt;
    integer              i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            zero_cnt       <= 4'd0;
            drive_cnt      <= 5'd0;
            bit_cnt        <= 2'd0;
            temp_act       <= {NUM_DRIVES{1'b0}};
            temp_loc       <= {NUM_DRIVES{1'b0}};
            temp_err       <= {NUM_DRIVES{1'b0}};
            temp_vendor    <= 4'b0000;
            led_act        <= {NUM_DRIVES{1'b0}};
            led_loc        <= {NUM_DRIVES{1'b0}};
            led_err        <= {NUM_DRIVES{1'b0}};
            vendor_out     <= 4'b0000;
            stream_synced  <= 1'b0;
            frame_received <= 1'b0;
            timeout_cnt    <= 32'd0;
        end else begin
            frame_received <= 1'b0;

            // 64 ms Reset Timeout (Clause 7.1)
            // If SClock, SLoad, and SDataOut remain 1 for >= 64 ms, extinguish all LEDs
            if (sclk_sync && sload_sync && sdata_sync) begin
                if (timeout_cnt >= TIMEOUT_CYCLES - 1) begin
                    led_act       <= {NUM_DRIVES{1'b0}};
                    led_loc       <= {NUM_DRIVES{1'b0}};
                    led_err       <= {NUM_DRIVES{1'b0}};
                    vendor_out    <= 4'b0000;
                    stream_synced <= 1'b0;
                    zero_cnt      <= 4'd0;
                end else begin
                    timeout_cnt <= timeout_cnt + 1'b1;
                end
            end else begin
                timeout_cnt <= 32'd0;
            end

            // Process SGPIO Serial Protocol on SClock Falling Edges (Clause 7.3 & Table 5)
            if (sclk_fall) begin
                if (sload_sync && (zero_cnt >= 4'd5)) begin
                    // Stream Start / Frame Sync pulse detected! (>= 5 zeros followed by a 1, Clause 7.3)
                    // The Target must accept a new SLoad at ANY time to resynchronize without lock-out.
                    stream_synced <= 1'b1;
                    zero_cnt      <= 4'd0;
                    drive_cnt     <= 5'd0;
                    bit_cnt       <= 2'd0;

                    // Only commit LEDs and assert frame_received after a valid, complete frame
                    // (at least 12 bits / 4 drives, ending on bit 2 of the final drive per Clause 7.1 & 7.3)
                    if (stream_synced && (drive_cnt >= 5'd3) && (bit_cnt == 2'd2)) begin
                        frame_received <= 1'b1;
                        led_act        <= temp_act;
                        led_loc        <= temp_loc;

                        // Latch final error bit for the current drive if within target's drive range
                        for (i = 0; i < NUM_DRIVES; i = i + 1) begin
                            if (i == drive_cnt && bit_cnt == 2'd2)
                                led_err[i] <= sdata_sync;
                            else
                                led_err[i] <= temp_err[i];
                        end
                    end
                end else begin
                    // Track consecutive zeros on SLoad
                    if (!sload_sync) begin
                        if (zero_cnt < 4'd15)
                            zero_cnt <= zero_cnt + 1'b1;
                    end else begin
                        zero_cnt <= 4'd0;
                    end

                    if (stream_synced) begin
                        // Latch data from SDataOut (ODn.0=Act, ODn.1=Loc, ODn.2=Err)
                        if (drive_cnt < NUM_DRIVES) begin
                            case (bit_cnt)
                                2'd0: temp_act[drive_cnt] <= sdata_sync;
                                2'd1: temp_loc[drive_cnt] <= sdata_sync;
                                2'd2: temp_err[drive_cnt] <= sdata_sync;
                            endcase
                        end

                        // Capture vendor bits from SLoad during first 4 clocks of stream (Fig 6 & Clause 7.3)
                        if (drive_cnt == 5'd0 && bit_cnt == 2'd0) temp_vendor[0] <= sload_sync; // L0
                        if (drive_cnt == 5'd0 && bit_cnt == 2'd1) temp_vendor[1] <= sload_sync; // L1
                        if (drive_cnt == 5'd0 && bit_cnt == 2'd2) temp_vendor[2] <= sload_sync; // L2
                        if (drive_cnt == 5'd1 && bit_cnt == 2'd0) begin
                            temp_vendor[3] <= sload_sync;                                        // L3
                            vendor_out     <= {sload_sync, temp_vendor[2:0]};
                        end

                        // Advance position counters
                        if (bit_cnt == 2'd2) begin
                            bit_cnt   <= 2'd0;
                            drive_cnt <= drive_cnt + 1'b1;
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                        end
                    end
                end
            end
        end
    end

endmodule
