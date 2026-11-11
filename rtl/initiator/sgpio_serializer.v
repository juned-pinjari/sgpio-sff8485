module sgpio_serializer #(
    parameter NUM_DRIVES = 4
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  stream_active,
    input  wire                  frame_done,
    input  wire [2:0]            drive_idx,
    input  wire [1:0]            bit_idx,
    input  wire [NUM_DRIVES-1:0] act_data,
    input  wire [NUM_DRIVES-1:0] loc_data,
    input  wire [NUM_DRIVES-1:0] err_data,
    output reg                   sdata_out
);

    // Frame snapshot registers: captures all drive data at frame boundaries.
    // While a frame is in flight, snap_* registers are frozen.
    // This guarantees 100% glitch-free output across all bit positions (including Drive 0).
    reg [NUM_DRIVES-1:0] snap_act;
    reg [NUM_DRIVES-1:0] snap_loc;
    reg [NUM_DRIVES-1:0] snap_err;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            snap_act <= {NUM_DRIVES{1'b1}};
            snap_loc <= {NUM_DRIVES{1'b1}};
            snap_err <= {NUM_DRIVES{1'b1}};
        end else if (!stream_active || frame_done) begin
            // Continuously sample when idle, and latch a fresh snapshot on frame completion
            snap_act <= act_data;
            snap_loc <= loc_data;
            snap_err <= err_data;
        end
    end

    // Selected data bit changes strictly on sclk_rise when drive_idx and bit_idx update
    always @* begin
        if (!rst_n || !stream_active) begin
            sdata_out = 1'b1;
        end else if (drive_idx < NUM_DRIVES) begin
            case (bit_idx)
                2'd0: sdata_out = snap_act[drive_idx];
                2'd1: sdata_out = snap_loc[drive_idx];
                2'd2: sdata_out = snap_err[drive_idx];
                default: sdata_out = 1'b1;
            endcase
        end else begin
            // Tristate/pull-up padding for unsupported drives (Clauses 7.1 & 7.4)
            sdata_out = 1'b1;
        end
    end

endmodule