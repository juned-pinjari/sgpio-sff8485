vlib work
vlog -sv ../rtl/initiator/*.v ../tb/tb_sgpio_activity.v
vsim work.tb_sgpio_activity
add wave /tb_sgpio_activity/*
run -all
