# ==============================================================================
# ModelSim Automated Regression & Simulation Script
# SFF-8485 SGPIO Initiator & Target Verification Suite
# ==============================================================================

vlib work

# Compile all synthesizable RTL and testbenches
vlog -sv ../rtl/initiator/*.v ../rtl/target/*.v ../tb/*.v

# Unit and integration testbenches
foreach tb {
    tb_sgpio_clk_gen
    tb_sgpio_fsm
    tb_sgpio_serializer
    tb_sgpio_regfile
    tb_sgpio_blink_gen
    tb_sgpio_activity
    tb_sgpio_initiator_top
    tb_sgpio_target
    tb_sgpio_loopback
} {
    echo "\n>>> RUNNING $tb <<<"
    vsim -onfinish stop work.$tb
    run -all
}

# Review sweep: static pattern at each drive count
foreach nd {1 2 4 8} {
    echo "\n>>> RUNNING tb_review_nd_sweep ND=$nd SCEN=1 <<<"
    vsim -onfinish stop -gND=$nd -gSCEN=1 work.tb_review_nd_sweep
    run -all
}

# Review sweep: blink timing window and disable/re-enable
foreach scen {2 3} {
    echo "\n>>> RUNNING tb_review_nd_sweep ND=4 SCEN=$scen <<<"
    vsim -onfinish stop -gND=4 -gSCEN=$scen work.tb_review_nd_sweep
    run -all
}

# Review edge cases: initiator/target drive-count mismatch
foreach pair {{4 4} {4 8} {8 4} {2 4} {1 8}} {
    set ni [lindex $pair 0]
    set nt [lindex $pair 1]
    echo "\n>>> RUNNING tb_review_edge_cases NI=$ni NT=$nt MODE=0 <<<"
    vsim -onfinish stop -gNI=$ni -gNT=$nt -gMODE=0 work.tb_review_edge_cases
    run -all
}

# Review edge cases: disable at different points inside a frame
foreach stop {1000 2000 3000 3500 4100} {
    echo "\n>>> RUNNING tb_review_edge_cases MODE=1 STOP=$stop <<<"
    vsim -onfinish stop -gMODE=1 -gSTOP=$stop work.tb_review_edge_cases
    run -all
}

echo "\n========================================================"
echo "SFF-8485 VERIFICATION SUITE REGRESSION COMPLETE"
echo "========================================================"
