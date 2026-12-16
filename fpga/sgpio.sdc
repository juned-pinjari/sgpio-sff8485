# SDC Timing Constraints for SGPIO FPGA Top (50 MHz Oscillator)
create_clock -name clk_50m -period 20.000 [get_ports {clk_50m}]
derive_clock_uncertainty
set_false_path -from [get_ports {key_rst_n sw_activity[*]}] -to [all_clocks]
set_false_path -from [all_clocks] -to [get_ports {led_* sgpio_*_out}]

