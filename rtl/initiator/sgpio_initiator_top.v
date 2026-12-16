module sgpio_initiator_top #(
    parameter NUM_DRIVES = 4,
    parameter CLK_DIV    = 500,        // 50 MHz / 500 = 100 kHz SClock
    parameter BASE_DIV   = 781_250     // (1/64)s at 50 MHz (use 10 in fast TB)
)(
    input  wire                         clk,
    input  wire                         rst_n,

    // Host processor bus interface
    input  wire [1:0]                   addr,
    input  wire [31:0]                  wr_data,
    input  wire                         wr_en,
    output wire [31:0]                  rd_data,

    // Raw drive activity inputs
    input  wire [NUM_DRIVES-1:0]        raw_activity,

    // SGPIO bus interface (SFF-8485 Table 2)
    output wire                         sclk_out,
    output wire                         sload_out,
    output wire                         sdata_out,

    // Initiator status
    output wire                         frame_done
);

    wire        gpio_enable;
    wire [3:0]  vendor_bits;
    wire [3:0]  blink_rate_a;
    wire [3:0]  blink_rate_b;
    wire [3:0]  max_act_on;
    wire [3:0]  force_act_off;
    wire [3:0]  stretch_act_on;
    wire [3:0]  stretch_act_off;

    wire [2:0]  drive0_act, drive0_err;
    wire [1:0]  drive0_loc;
    wire [2:0]  drive1_act, drive1_err;
    wire [1:0]  drive1_loc;
    wire [2:0]  drive2_act, drive2_err;
    wire [1:0]  drive2_loc;
    wire [2:0]  drive3_act, drive3_err;
    wire [1:0]  drive3_loc;
    wire [2:0]  drive4_act, drive4_err;
    wire [1:0]  drive4_loc;
    wire [2:0]  drive5_act, drive5_err;
    wire [1:0]  drive5_loc;
    wire [2:0]  drive6_act, drive6_err;
    wire [1:0]  drive6_loc;
    wire [2:0]  drive7_act, drive7_err;
    wire [1:0]  drive7_loc;

    wire        sclk_rise;
    wire        sclk_fall;

    wire [2:0]  drive_idx;
    wire [1:0]  bit_idx;
    wire        stream_active;

    wire        blink_a;
    wire        blink_b;
    wire        tick_64th;

    wire [NUM_DRIVES-1:0] act_data;
    wire [NUM_DRIVES-1:0] loc_data;
    wire [NUM_DRIVES-1:0] err_data;

    // Pack all 8 drive modes
    wire [23:0] all_act_modes = {drive7_act, drive6_act, drive5_act, drive4_act,
                                 drive3_act, drive2_act, drive1_act, drive0_act};
    wire [15:0] all_loc_modes = {drive7_loc, drive6_loc, drive5_loc, drive4_loc,
                                 drive3_loc, drive2_loc, drive1_loc, drive0_loc};
    wire [23:0] all_err_modes = {drive7_err, drive6_err, drive5_err, drive4_err,
                                 drive3_err, drive2_err, drive1_err, drive0_err};

    wire [3*NUM_DRIVES-1:0] act_mode = all_act_modes[3*NUM_DRIVES-1:0];
    wire [2*NUM_DRIVES-1:0] loc_mode = all_loc_modes[2*NUM_DRIVES-1:0];
    wire [3*NUM_DRIVES-1:0] err_mode = all_err_modes[3*NUM_DRIVES-1:0];

    // Module 1: SClock Generator (Table 5 & Clause 7.2)
    // SClock runs while enabled or while finishing a frame in progress (Clause 8.4.1)
    sgpio_clk_gen #(
        .CLK_DIV(CLK_DIV)
    ) u_clk_gen (
        .clk(clk),
        .rst_n(rst_n),
        .enable(gpio_enable),
        .active(stream_active),
        .sclk_out(sclk_out),
        .sclk_rise(sclk_rise),
        .sclk_fall(sclk_fall)
    );

    // Module 2: Framing FSM (Clauses 7.1-7.3, Fig 6 & 7)
    sgpio_fsm #(
        .NUM_DRIVES(NUM_DRIVES)
    ) u_fsm (
        .clk(clk),
        .rst_n(rst_n),
        .enable(gpio_enable),
        .sclk_rise(sclk_rise),
        .sclk_fall(sclk_fall),
        .vendor_bits(vendor_bits),
        .sload_out(sload_out),
        .drive_idx(drive_idx),
        .bit_idx(bit_idx),
        .stream_active(stream_active),
        .frame_done(frame_done)
    );

    // Module 3: SDataOut Serializer (Table 6, Clause 7.4) - Registered on sclk_rise
    sgpio_serializer #(
        .NUM_DRIVES(NUM_DRIVES)
    ) u_serializer (
        .clk(clk),
        .rst_n(rst_n),
        .stream_active(stream_active),
        .frame_done(frame_done),
        .drive_idx(drive_idx),
        .bit_idx(bit_idx),
        .act_data(act_data),
        .loc_data(loc_data),
        .err_data(err_data),
        .sdata_out(sdata_out)
    );

    // Module 4: Register File (SFF-8485 Clause 8)
    sgpio_regfile #(
        .NUM_DRIVES(NUM_DRIVES)
    ) u_regfile (
        .clk(clk),
        .rst_n(rst_n),
        .addr(addr),
        .wr_data(wr_data),
        .wr_en(wr_en),
        .rd_data(rd_data),
        .gpio_enable(gpio_enable),
        .vendor_bits(vendor_bits),
        .blink_rate_a(blink_rate_a),
        .blink_rate_b(blink_rate_b),
        .max_act_on(max_act_on),
        .force_act_off(force_act_off),
        .stretch_act_on(stretch_act_on),
        .stretch_act_off(stretch_act_off),
        .drive0_act(drive0_act), .drive0_loc(drive0_loc), .drive0_err(drive0_err),
        .drive1_act(drive1_act), .drive1_loc(drive1_loc), .drive1_err(drive1_err),
        .drive2_act(drive2_act), .drive2_loc(drive2_loc), .drive2_err(drive2_err),
        .drive3_act(drive3_act), .drive3_loc(drive3_loc), .drive3_err(drive3_err),
        .drive4_act(drive4_act), .drive4_loc(drive4_loc), .drive4_err(drive4_err),
        .drive5_act(drive5_act), .drive5_loc(drive5_loc), .drive5_err(drive5_err),
        .drive6_act(drive6_act), .drive6_loc(drive6_loc), .drive6_err(drive6_err),
        .drive7_act(drive7_act), .drive7_loc(drive7_loc), .drive7_err(drive7_err)
    );

    // Module 5: Blink Generators A & B with Shared 1/64s Tick
    sgpio_blink_gen #(
        .BASE_DIV(BASE_DIV)
    ) u_blink_gen (
        .clk(clk),
        .rst_n(rst_n),
        .enable(gpio_enable),
        .blink_rate_a(blink_rate_a),
        .blink_rate_b(blink_rate_b),
        .blink_a(blink_a),
        .blink_b(blink_b),
        .tick_64th(tick_64th)
    );

    // Module 6: Activity Tracker & Mode Resolver
    sgpio_activity #(
        .NUM_DRIVES(NUM_DRIVES)
    ) u_activity (
        .clk(clk),
        .rst_n(rst_n),
        .tick_64th(tick_64th),
        .raw_activity(raw_activity),
        .blink_a(blink_a),
        .blink_b(blink_b),
        .max_act_on(max_act_on),
        .force_act_off(force_act_off),
        .stretch_act_on(stretch_act_on),
        .stretch_act_off(stretch_act_off),
        .act_mode(act_mode),
        .loc_mode(loc_mode),
        .err_mode(err_mode),
        .stretched_act(),
        .act_data(act_data),
        .loc_data(loc_data),
        .err_data(err_data)
    );

endmodule
