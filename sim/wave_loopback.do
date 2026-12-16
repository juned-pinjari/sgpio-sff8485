# Formatted ModelSim Wave Layout for SGPIO Initiator <-> Target Loopback
delete wave *

add wave -divider "System & Resets"
add wave -color White /tb_sgpio_loopback/clk
add wave /tb_sgpio_loopback/rst_n
add wave /tb_sgpio_loopback/tgt_rst_n

add wave -divider "Host Register Interface (Clause 8)"
add wave -radix hexadecimal /tb_sgpio_loopback/addr
add wave /tb_sgpio_loopback/wr_en
add wave -radix hexadecimal /tb_sgpio_loopback/wr_data
add wave -radix hexadecimal /tb_sgpio_loopback/rd_data
add wave -radix binary /tb_sgpio_loopback/raw_activity
add wave /tb_sgpio_loopback/init_frame_done

add wave -divider "SGPIO Serial Bus (Table 2 & Fig 6)"
add wave -color Yellow /tb_sgpio_loopback/sclk_bus
add wave -color Cyan /tb_sgpio_loopback/sload_bus
add wave -color Magenta /tb_sgpio_loopback/sdata_bus

add wave -divider "Target Receiver Outputs (Clause 7.1)"
add wave /tb_sgpio_loopback/tgt_synced
add wave /tb_sgpio_loopback/tgt_frame_received
add wave -radix hexadecimal /tb_sgpio_loopback/tgt_vendor_out
add wave -radix binary /tb_sgpio_loopback/tgt_led_act
add wave -radix binary /tb_sgpio_loopback/tgt_led_loc
add wave -radix binary /tb_sgpio_loopback/tgt_led_err

add wave -divider "Verification Status"
add wave -radix unsigned /tb_sgpio_loopback/errors

configure wave -signalnamewidth 1
configure wave -namecolwidth 150
configure wave -valuecolwidth 85
configure wave -justifyvalue left
configure wave -timelineunits ns
wave zoom full

