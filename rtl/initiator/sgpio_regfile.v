module sgpio_regfile #(
    parameter NUM_DRIVES = 4          // Valid: 1 to 8 (default 4)
)(
    input  wire        clk,
    input  wire        rst_n,

    // Host processor bus interface
    input  wire [1:0]  addr,          // 2'b00: CFG[0], 2'b01: CFG[1], 2'b10: TX[0], 2'b11: TX[1]
    input  wire [31:0] wr_data,       // 32-bit write data
    input  wire        wr_en,         // Write enable strobe
    output reg  [31:0] rd_data,       // 32-bit read data

    // Control outputs to FSM and Clock Generator
    output wire        gpio_enable,   // CFG[0] Byte 2 bit 7 (bit 23)
    output wire [3:0]  vendor_bits,   // CFG[0] bits [27:24] (normal-mode test extension)

    // Timing configuration outputs to Blinkers & Activity Stretcher
    output wire [3:0]  blink_rate_a,
    output wire [3:0]  blink_rate_b,
    output wire [3:0]  max_act_on,
    output wire [3:0]  force_act_off,
    output wire [3:0]  stretch_act_on,
    output wire [3:0]  stretch_act_off,

    // Per-drive mode codes (Drives 0 to 7 per Table 24 Note 4)
    output wire [2:0]  drive0_act, drive0_err,
    output wire [1:0]  drive0_loc,
    output wire [2:0]  drive1_act, drive1_err,
    output wire [1:0]  drive1_loc,
    output wire [2:0]  drive2_act, drive2_err,
    output wire [1:0]  drive2_loc,
    output wire [2:0]  drive3_act, drive3_err,
    output wire [1:0]  drive3_loc,
    output wire [2:0]  drive4_act, drive4_err,
    output wire [1:0]  drive4_loc,
    output wire [2:0]  drive5_act, drive5_err,
    output wire [1:0]  drive5_loc,
    output wire [2:0]  drive6_act, drive6_err,
    output wire [1:0]  drive6_loc,
    output wire [2:0]  drive7_act, drive7_err,
    output wire [1:0]  drive7_loc
);

    reg        gpio_enable_reg;
    reg [3:0]  vendor_bits_reg;
    reg [3:0]  blink_rate_a_reg;
    reg [3:0]  blink_rate_b_reg;
    reg [3:0]  max_act_on_reg;
    reg [3:0]  force_act_off_reg;
    reg [3:0]  stretch_act_on_reg;
    reg [3:0]  stretch_act_off_reg;
    reg [31:0] tx0_reg;
    reg [31:0] tx1_reg;

    assign gpio_enable    = gpio_enable_reg;
    assign vendor_bits    = vendor_bits_reg;
    assign blink_rate_a  = blink_rate_a_reg;
    assign blink_rate_b  = blink_rate_b_reg;
    assign max_act_on    = max_act_on_reg;
    assign force_act_off = force_act_off_reg;
    assign stretch_act_on  = stretch_act_on_reg;
    assign stretch_act_off = stretch_act_off_reg;

    // Table 24 Note 4 mapping for TX[0] (Drives 0 to 3)
    assign drive0_act = tx0_reg[31:29];
    assign drive0_loc = tx0_reg[28:27];
    assign drive0_err = tx0_reg[26:24];
    assign drive1_act = tx0_reg[23:21];
    assign drive1_loc = tx0_reg[20:19];
    assign drive1_err = tx0_reg[18:16];
    assign drive2_act = tx0_reg[15:13];
    assign drive2_loc = tx0_reg[12:11];
    assign drive2_err = tx0_reg[10:8];
    assign drive3_act = tx0_reg[7:5];
    assign drive3_loc = tx0_reg[4:3];
    assign drive3_err = tx0_reg[2:0];

    // Table 24 Note 4 mapping for TX[1] (Drives 4 to 7)
    assign drive4_act = tx1_reg[31:29];
    assign drive4_loc = tx1_reg[28:27];
    assign drive4_err = tx1_reg[26:24];
    assign drive5_act = tx1_reg[23:21];
    assign drive5_loc = tx1_reg[20:19];
    assign drive5_err = tx1_reg[18:16];
    assign drive6_act = tx1_reg[15:13];
    assign drive6_loc = tx1_reg[12:11];
    assign drive6_err = tx1_reg[10:8];
    assign drive7_act = tx1_reg[7:5];
    assign drive7_loc = tx1_reg[4:3];
    assign drive7_err = tx1_reg[2:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_enable_reg   <= 1'b0;
            vendor_bits_reg   <= 4'h0;        // Normal mode default: 0000b (Clause 8.3)
            blink_rate_a_reg  <= 4'h0;
            blink_rate_b_reg  <= 4'h0;
            max_act_on_reg    <= 4'h2;
            force_act_off_reg <= 4'h1;
            stretch_act_on_reg  <= 4'h0;
            stretch_act_off_reg <= 4'h0;
            tx0_reg           <= 32'hA0A0A0A0; // Default: Activity mode 101b on all drives
            tx1_reg           <= 32'hA0A0A0A0;
        end else if (wr_en) begin
            case (addr)
                2'b00: begin
                    // Table 14: Byte 2 bit 7 = GPIO ENABLE (bit 23)
                    gpio_enable_reg <= wr_data[23];
                    // Optional normal-mode L0..L3 hook on write to RO Byte 3 [27:24]
                    vendor_bits_reg <= wr_data[27:24];
                end
                2'b01: begin
                    // Table 15: Byte 0 Reserved, Byte 1 Blink B/A, Byte 2 Force/Max, Byte 3 Stretch
                    blink_rate_a_reg    <= wr_data[11:8];
                    blink_rate_b_reg    <= wr_data[15:12];
                    max_act_on_reg      <= wr_data[19:16];
                    force_act_off_reg   <= wr_data[23:20];
                    stretch_act_on_reg  <= wr_data[27:24];
                    stretch_act_off_reg <= wr_data[31:28];
                end
                2'b10: begin
                    tx0_reg <= wr_data;
                end
                2'b11: begin
                    tx1_reg <= wr_data;
                end
            endcase
        end
    end

    // Table 14: SUPPORTED DRIVE COUNT indicates actual supported drives
    wire [7:0] supported_drives_field = NUM_DRIVES[7:0];

    always @* begin
        case (addr)
            2'b00: rd_data = {
                supported_drives_field, // [31:24] Byte 3: SUPPORTED DRIVE COUNT (Table 14)
                gpio_enable_reg,        // [23]    Byte 2 bit 7: GPIO ENABLE
                3'd2,                   // [22:20] Byte 2 bits 6:4: CFG REGISTER COUNT = 2
                4'd0,                   // [19:16] Byte 2 bits 3:0: GP REGISTER COUNT = 0
                4'h0,                   // [15:12] Byte 1 bits 7:4: Reserved
                4'h0,                   // [11:8]  Byte 1 bits 3:0: VERSION = 0h
                8'h00                   // [7:0]   Byte 0: Reserved
            };
            2'b01: rd_data = {
                stretch_act_off_reg,    // [31:28] Byte 3 bits 7:4: STRETCH ACTIVITY OFF
                stretch_act_on_reg,     // [27:24] Byte 3 bits 3:0: STRETCH ACTIVITY ON
                force_act_off_reg,      // [23:20] Byte 2 bits 7:4: FORCE ACTIVITY OFF
                max_act_on_reg,         // [19:16] Byte 2 bits 3:0: MAXIMUM ACTIVITY ON
                blink_rate_b_reg,       // [15:12] Byte 1 bits 7:4: BLINK GENERATOR RATE B
                blink_rate_a_reg,       // [11:8]  Byte 1 bits 3:0: BLINK GENERATOR RATE A
                8'h00                   // [7:0]   Byte 0: Reserved
            };
            2'b10: rd_data = tx0_reg;
            2'b11: rd_data = tx1_reg;
            default: rd_data = 32'd0;
        endcase
    end

endmodule
