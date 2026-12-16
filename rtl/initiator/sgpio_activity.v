module sgpio_activity #(
    parameter NUM_DRIVES = 4
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire                         tick_64th,     // Shared 1/64 s tick from blink_gen
    input  wire [NUM_DRIVES-1:0]        raw_activity,
    input  wire                         blink_a,
    input  wire                         blink_b,
    input  wire [3:0]                   max_act_on,
    input  wire [3:0]                   force_act_off,
    input  wire [3:0]                   stretch_act_on,
    input  wire [3:0]                   stretch_act_off,
    input  wire [3*NUM_DRIVES-1:0]      act_mode,
    input  wire [2*NUM_DRIVES-1:0]      loc_mode,
    input  wire [3*NUM_DRIVES-1:0]      err_mode,
    output wire [NUM_DRIVES-1:0]        stretched_act,
    output reg  [NUM_DRIVES-1:0]        act_data,
    output reg  [NUM_DRIVES-1:0]        loc_data,
    output reg  [NUM_DRIVES-1:0]        err_data
);

    localparam ACT_IDLE      = 2'd0;
    localparam ACT_ON        = 2'd1;
    localparam ACT_FORCE_OFF = 2'd2;

    // Tick limits based on 1/64 s unit (No multipliers required!)
    // stretch_on: (n + 1) ticks (Table 20)
    wire [7:0] stretch_limit     = {4'd0, stretch_act_on} + 8'd1;
    // stretch_off: n ticks (Table 19; 0 = no minimum off time)
    wire [7:0] stretch_off_limit = {4'd0, stretch_act_off};
    // force_off: 8 * n ticks (Table 17)
    wire [7:0] force_off_limit   = {1'b0, force_act_off, 3'b000};
    // max_on: 16 * n ticks (Table 18; 0 = no maximum limit)
    wire [7:0] max_on_limit      = {max_act_on, 4'b0000};
    // Figure 12 / Clause 8.4.2.3: on MAX_ACT_ON expiration, use max(FORCE_ACTIVITY_OFF, STRETCH_ACTIVITY_OFF)
    wire [7:0] max_off_limit     = (force_off_limit >= stretch_off_limit) ? force_off_limit : stretch_off_limit;

    reg [1:0] state        [0:NUM_DRIVES-1];
    reg [7:0] count        [0:NUM_DRIVES-1];
    reg       off_from_max [0:NUM_DRIVES-1];
    genvar i;

    generate
        for (i = 0; i < NUM_DRIVES; i = i + 1) begin : activity_fsm
            wire [7:0] active_off_limit = off_from_max[i] ? max_off_limit : stretch_off_limit;

            assign stretched_act[i] = (state[i] == ACT_ON);

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    state[i]        <= ACT_IDLE;
                    count[i]        <= 8'd0;
                    off_from_max[i] <= 1'b0;
                end else begin
                    case (state[i])
                        ACT_IDLE: begin
                            count[i]        <= 8'd0;
                            off_from_max[i] <= 1'b0;
                            if (raw_activity[i]) begin
                                state[i] <= ACT_ON;
                                count[i] <= 8'd0;
                            end
                        end

                        ACT_ON: begin
                            if (tick_64th) begin
                                // Figure 12: If max on-time is enabled and expires, force off
                                if ((max_act_on != 4'd0) && (count[i] >= max_on_limit - 1'b1)) begin
                                    state[i]        <= ACT_FORCE_OFF;
                                    off_from_max[i] <= 1'b1;
                                    count[i]        <= 8'd0;
                                // Figure 12: Burst ends and stretch_on expires -> enforce stretch_off if non-zero
                                end else if ((!raw_activity[i]) && (count[i] >= stretch_limit - 1'b1)) begin
                                    if (stretch_act_off == 4'd0) begin
                                        state[i]        <= ACT_IDLE;
                                        off_from_max[i] <= 1'b0;
                                    end else begin
                                        state[i]        <= ACT_FORCE_OFF;
                                        off_from_max[i] <= 1'b0;
                                    end
                                    count[i] <= 8'd0;
                                end else begin
                                    count[i] <= count[i] + 1'b1;
                                end
                            end
                        end

                        ACT_FORCE_OFF: begin
                            if (tick_64th) begin
                                if ((active_off_limit == 8'd0) || (count[i] >= active_off_limit - 1'b1)) begin
                                    state[i]        <= ACT_IDLE;
                                    off_from_max[i] <= 1'b0;
                                    count[i]        <= 8'd0;
                                end else begin
                                    count[i] <= count[i] + 1'b1;
                                end
                            end
                        end

                        default: begin
                            state[i]        <= ACT_IDLE;
                            off_from_max[i] <= 1'b0;
                            count[i]        <= 8'd0;
                        end
                    endcase
                end
            end
        end
    endgenerate

    // Mode resolvers (Tables 25 to 27)
    integer j;
    always @* begin
        for (j = 0; j < NUM_DRIVES; j = j + 1) begin
            case (act_mode[3*j +: 3])
                3'b000: act_data[j] = 1'b0;
                3'b001: act_data[j] = 1'b1;
                3'b010: act_data[j] = blink_a;
                3'b011: act_data[j] = ~blink_a;
                3'b100,
                3'b101: act_data[j] = stretched_act[j];
                3'b110: act_data[j] = blink_b;
                3'b111: act_data[j] = ~blink_b;
            endcase

            case (loc_mode[2*j +: 2])
                2'b00: loc_data[j] = 1'b0;
                2'b01: loc_data[j] = 1'b1;
                2'b10: loc_data[j] = blink_a;
                2'b11: loc_data[j] = ~blink_a;
            endcase

            case (err_mode[3*j +: 3])
                3'b000: err_data[j] = 1'b0;
                3'b001: err_data[j] = 1'b1;
                3'b010: err_data[j] = blink_a;
                3'b011: err_data[j] = ~blink_a;
                3'b110: err_data[j] = blink_b;
                3'b111: err_data[j] = ~blink_b;
                default: err_data[j] = 1'b0;
            endcase
        end
    end

endmodule