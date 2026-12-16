module sgpio_clk_gen #(
    parameter CLK_DIV = 500           // Clock divider for generating SGPIO clock from system clock
)(
    input  wire clk,
    input  wire rst_n,
    input  wire enable,
    input  wire active,               // From FSM: stream active (finishes current frame)
    output reg  sclk_out,
    output reg  sclk_rise,
    output reg  sclk_fall
);

    localparam HALF_DIV = CLK_DIV / 2;
    localparam CNT_WIDTH = (HALF_DIV > 1) ? $clog2(HALF_DIV) : 1;
    reg [CNT_WIDTH-1:0] count;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sclk_out  <= 1'b1;        // Reset level: 1'b1 per Clause 7.2
            sclk_rise <= 1'b0;
            sclk_fall <= 1'b0;
            count     <= 0;
        end else if (enable || active) begin
            // Run while enabled or while FSM is completing a frame
            sclk_rise <= 1'b0;
            sclk_fall <= 1'b0;
            if (count >= HALF_DIV - 1) begin
                count     <= 0;
                sclk_out  <= ~sclk_out;
                sclk_rise <= ~sclk_out;
                sclk_fall <=  sclk_out;
            end else begin
                count <= count + 1'b1;
            end
        end else if (sclk_out) begin
            // Complete current high-half cycle and park low (Clause 7.2)
            sclk_rise <= 1'b0;
            sclk_fall <= 1'b0;
            if (count >= HALF_DIV - 1) begin
                count     <= 0;
                sclk_out  <= 1'b0;
                sclk_fall <= 1'b1;
            end else begin
                count <= count + 1'b1;
            end
        end else begin
            // Idle level: 1'b0 per Clause 7.2 (inter-stream idle)
            sclk_out  <= 1'b0;
            sclk_rise <= 1'b0;
            sclk_fall <= 1'b0;
            count     <= 0;
        end
    end

endmodule
