module sgpio_blink_gen #(
    parameter BASE_DIV = 781_250     // Cycles for (1/64)s at 50 MHz (use 10 in TB)
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       enable,          // gpio_enable from CFG[0]
    input  wire [3:0] blink_rate_a,    // from CFG[1] bits 3:0
    input  wire [3:0] blink_rate_b,    // from CFG[1] bits 7:4
    output reg        blink_a,         // 50% duty cycle square wave A
    output reg        blink_b,         // 50% duty cycle square wave B
    output reg        tick_64th        // Shared 1/64 s tick strobe for activity timers
);

    // Shared base prescaler: generates 1-cycle tick every 1/64 second
    reg [23:0] base_count;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            base_count <= 24'd0;
            tick_64th  <= 1'b0;
        end else if (!enable) begin
            base_count <= 24'd0;
            tick_64th  <= 1'b0;
        end else if (base_count >= BASE_DIV - 1) begin
            base_count <= 24'd0;
            tick_64th  <= 1'b1;
        end else begin
            base_count <= base_count + 1'b1;
            tick_64th  <= 1'b0;
        end
    end

    // Half-period in ticks: (n + 1) / 16 s = 4 * (n + 1) ticks
    wire [6:0] limit_a = {1'b0, blink_rate_a, 2'b00} + 7'd4;
    wire [6:0] limit_b = {1'b0, blink_rate_b, 2'b00} + 7'd4;

    reg [6:0] count_a;
    reg [6:0] count_b;

    // Blink A Generator (resets to 1'b1 so normal blink mode 010b starts ON)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count_a <= 7'd0;
            blink_a <= 1'b1;
        end else if (!enable) begin
            count_a <= 7'd0;
            blink_a <= 1'b1;
        end else if (tick_64th) begin
            if (count_a >= limit_a - 1'b1) begin
                count_a <= 7'd0;
                blink_a <= ~blink_a;
            end else begin
                count_a <= count_a + 1'b1;
            end
        end
    end

    // Blink B Generator
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count_b <= 7'd0;
            blink_b <= 1'b1;
        end else if (!enable) begin
            count_b <= 7'd0;
            blink_b <= 1'b1;
        end else if (tick_64th) begin
            if (count_b >= limit_b - 1'b1) begin
                count_b <= 7'd0;
                blink_b <= ~blink_b;
            end else begin
                count_b <= count_b + 1'b1;
            end
        end
    end

endmodule
