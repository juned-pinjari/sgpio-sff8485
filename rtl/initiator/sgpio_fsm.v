module sgpio_fsm #(
    parameter NUM_DRIVES = 4
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       enable,
    input  wire       sclk_rise,
    input  wire       sclk_fall,
    input  wire [3:0] vendor_bits,

    output reg        sload_out,
    output reg  [2:0] drive_idx,
    output reg  [1:0] bit_idx,
    output reg        stream_active,
    output reg        frame_done
);

    localparam integer TOTAL_DRIVES = (NUM_DRIVES < 4) ? 4 : NUM_DRIVES;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stream_active <= 1'b0;
            drive_idx     <= 3'd0;
            bit_idx       <= 2'd0;
            frame_done    <= 1'b0;
        end else begin
            frame_done <= 1'b0;

            if (!stream_active) begin
                drive_idx <= 3'd0;
                bit_idx   <= 2'd0;
                if (enable && sclk_rise) begin
                    stream_active <= 1'b1;
                end
            end else begin
                // On falling edge of the final bit (OD(N-1).2):
                // Sampling by the target is complete. If disable was requested,
                // terminate stream immediately so SClock parks low without an extra clock (Clause 8.4.1).
                if (sclk_fall && (drive_idx == TOTAL_DRIVES - 1) && (bit_idx == 2'd2) && !enable) begin
                    stream_active <= 1'b0;
                    frame_done    <= 1'b1;
                    drive_idx     <= 3'd0;
                    bit_idx       <= 2'd0;
                end

                // On rising edges: advance data bit positions
                if (sclk_rise) begin
                    if ((drive_idx == TOTAL_DRIVES - 1) && (bit_idx == 2'd2)) begin
                        // Wrapped to next frame (only reached if stream remains active)
                        frame_done <= 1'b1;
                        drive_idx  <= 3'd0;
                        bit_idx    <= 2'd0;
                    end else begin
                        if (bit_idx == 2'd2) begin
                            bit_idx   <= 2'd0;
                            drive_idx <= drive_idx + 1'b1;
                        end else begin
                            bit_idx <= bit_idx + 1'b1;
                        end
                    end
                end
            end
        end
    end

    // SLoad output strictly derived from current position (Fig 6 & Clause 7.3)
    always @* begin
        if (!rst_n) begin
            sload_out = 1'b1;                                                 // Reset level: 1 per Clause 7.2
        end else if (!stream_active) begin
            sload_out = 1'b0;                                                 // Idle level: 0 per Clause 7.2
        end else begin
            if (drive_idx == 3'd0 && bit_idx == 2'd0)
                sload_out = vendor_bits[0];                                   // L0 during OD0.0
            else if (drive_idx == 3'd0 && bit_idx == 2'd1)
                sload_out = vendor_bits[1];                                   // L1 during OD0.1
            else if (drive_idx == 3'd0 && bit_idx == 2'd2)
                sload_out = vendor_bits[2];                                    // L2 during OD0.2
            else if (drive_idx == 3'd1 && bit_idx == 2'd0)
                sload_out = vendor_bits[3];                                   // L3 during OD1.0
            else if ((drive_idx == TOTAL_DRIVES - 1) && (bit_idx == 2'd2))
                sload_out = 1'b1;                                            // Sync pulse on OD(N-1).2
            else
                sload_out = 1'b0;                                           // >=5 zeros before sync pulse
        end
    end

endmodule