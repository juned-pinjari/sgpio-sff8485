module sgpio_activity #(
    parameter NUM_DRIVES = 4,
    parameter BASE_DIV = 781_250
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire [NUM_DRIVES-1:0]        raw_activity,
    input  wire                         blink_a,
    input  wire                         blink_b,
    input  wire [3:0]                   max_act_on,
    input  wire [3:0]                   force_act_off,
    input  wire [3:0]                   stretch_act_on,
    input  wire [3*NUM_DRIVES-1:0]      act_mode,
    input  wire [2*NUM_DRIVES-1:0]      loc_mode,
    input  wire [3*NUM_DRIVES-1:0]      err_mode,
    output wire [NUM_DRIVES-1:0]        stretched_act,
    output reg  [NUM_DRIVES-1:0]        act_data,
    output reg  [NUM_DRIVES-1:0]        loc_data,
    output reg  [NUM_DRIVES-1:0]        err_data
);

    localparam ACT_IDLE = 2'd0;
    localparam ACT_ON = 2'd1;
    localparam ACT_FORCE_OFF = 2'd2;

    wire [31:0] stretch_limit =
        ({28'd0, stretch_act_on} + 32'd1) * BASE_DIV;
    wire [31:0] force_off_limit =
        ({28'd0, force_act_off} * 32'd8) * BASE_DIV;
    wire [31:0] max_on_limit =
        ({28'd0, max_act_on} * 32'd16) * BASE_DIV;

    reg [1:0] state [0:NUM_DRIVES-1];
    reg [31:0] count [0:NUM_DRIVES-1];
    genvar i;

    generate
        for (i = 0; i < NUM_DRIVES; i = i + 1) begin : activity_fsm
            assign stretched_act[i] = (state[i] == ACT_ON);

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    state[i] <= ACT_IDLE;
                    count[i] <= 32'd0;
                end else begin
                    case (state[i])
                        ACT_IDLE: begin
                            count[i] <= 32'd0;
                            if (raw_activity[i]) begin
                                state[i] <= ACT_ON;
                                count[i] <= 32'd0;
                            end
                        end

                        ACT_ON: begin
                            if (((max_on_limit != 0) &&
                                 (count[i] >= max_on_limit - 1'b1)) ||
                                ((!raw_activity[i]) &&
                                 (count[i] >= stretch_limit - 1'b1))) begin
                                state[i] <= ACT_FORCE_OFF;
                                count[i] <= 32'd0;
                            end else begin
                                count[i] <= count[i] + 1'b1;
                            end
                        end

                        ACT_FORCE_OFF: begin
                            if ((force_off_limit == 0) ||
                                (count[i] >= force_off_limit - 1'b1)) begin
                                state[i] <= ACT_IDLE;
                                count[i] <= 32'd0;
                            end else begin
                                count[i] <= count[i] + 1'b1;
                            end
                        end

                        default: begin
                            state[i] <= ACT_IDLE;
                            count[i] <= 32'd0;
                        end
                    endcase
                end
            end
        end
    endgenerate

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