# SFF-8485 SGPIO initiator and target RTL

Synthesizable Verilog for a Serial GPIO (SGPIO) initiator and target, written against the SFF-8485 specification (Rev 0.7) used on SAS, SATA and NVMe storage backplanes. The initiator turns per-drive activity, locate and fault state into the 3-wire SGPIO bus. The target decodes that bus back into LED outputs.

Developed for Zoho SETU (`ELEC_5S_5`) by Juned Pinjari (Government College of Engineering, Nagpur).

## Architecture

```mermaid
flowchart LR
    host["Host register bus<br/>addr, wr_en, wr_data, rd_data"]
    raw["raw_activity[N-1:0]"]

    subgraph init["sgpio_initiator_top"]
        regfile["sgpio_regfile<br/>CFG[0..1], TX[0..1]"]
        clkgen["sgpio_clk_gen<br/>SClock divider"]
        fsm["sgpio_fsm<br/>Fig. 6 framing"]
        blink["sgpio_blink_gen<br/>1/64 s tick, Blink A/B"]
        act["sgpio_activity<br/>stretcher + mode mux"]
        ser["sgpio_serializer<br/>snapshot + SDataOut mux"]
    end

    subgraph tgt["sgpio_target"]
        rx["2-FF sync, sample on sclk_fall<br/>sync detect, 12-bit frame filter<br/>L0..L3 capture, 64 ms watchdog"]
    end

    leds["led_act, led_loc, led_err<br/>vendor_out, stream_synced"]

    host <--> regfile
    raw --> act
    regfile -- gpio_enable --> clkgen
    regfile -- "gpio_enable, vendor_bits" --> fsm
    regfile -- "blink rates" --> blink
    regfile -- "stretch/max/force timing,<br/>per-drive LED modes" --> act
    clkgen -- "sclk_rise, sclk_fall" --> fsm
    fsm -- stream_active --> clkgen
    blink -- "blink_a, blink_b, tick_64th" --> act
    act -- "act/loc/err data" --> ser
    fsm -- "drive_idx, bit_idx, frame_done" --> ser
    clkgen -- SClock --> rx
    fsm -- SLoad --> rx
    ser -- SDataOut --> rx
    rx --> leds
```

`sgpio_initiator_top` also outputs `frame_done`. `sgpio_target` also drives `frame_received`, and holds `sdata_out_pin` at `1'b1`.

### Activity stretcher

Each drive in `sgpio_activity` runs this FSM on `tick_64th`. The ON and off times come from `CFG[1]` (Tables 17 to 20, Fig. 12).

```mermaid
stateDiagram-v2
    [*] --> ACT_IDLE
    ACT_IDLE --> ACT_ON: raw_activity
    ACT_ON --> ACT_FORCE_OFF: MAX_ACT_ON expired
    ACT_ON --> ACT_FORCE_OFF: burst over, stretch done,<br/>STRETCH_ACT_OFF nonzero
    ACT_ON --> ACT_IDLE: burst over, stretch done,<br/>STRETCH_ACT_OFF zero
    ACT_FORCE_OFF --> ACT_IDLE: off time elapsed
```

The off time is `max(FORCE_ACT_OFF x 8, STRETCH_ACT_OFF)` ticks after `MAX_ACT_ON` expires, and `STRETCH_ACT_OFF` ticks after a normal burst. `MAX_ACT_ON = 0` turns the cap off.

### SGPIO frame (4 drives)

```mermaid
sequenceDiagram
    participant I as Initiator
    participant T as Target
    Note over I,T: SDataOut and SLoad change just after SClock rises. The target samples on the falling edge.
    I->>T: bits 0-3: SDataOut = OD0.0..OD1.0, SLoad = L0..L3 (vendor bits)
    I->>T: bits 4-10: SDataOut = OD1.1..OD3.1, SLoad = 0
    I->>T: bit 11: SDataOut = OD3.2, SLoad = 1 (sync)
    Note over T: 5 or more zeros then a 1 ends the frame. LEDs update only after a full frame of at least 12 bits.
    I->>T: next frame starts at bit 0 with no idle gap
```

## Protocol support

| Feature | SFF-8485 reference | Implementation |
|---|---|---|
| SClock generation | Table 5, Clause 7.2 | `sgpio_clk_gen` divides `clk` by `CLK_DIV` (default `500`, giving 100 kHz from 50 MHz) at 50% duty cycle. It emits one-cycle `sclk_rise` and `sclk_fall` strobes and finishes the current high half-cycle before parking low, so it never produces a runt pulse. The counter width comes from `$clog2(CLK_DIV/2)`. |
| Minimum stream length | Clause 7.1 | Every stream is at least 12 bits long (`TOTAL_DRIVES = (NUM_DRIVES < 4) ? 4 : NUM_DRIVES`). Unused drive slots are padded with `1'b1`. `NUM_DRIVES` can be 1 to 8. |
| SLoad framing and vendor bits | Clauses 7.1, 7.3, Fig. 6 | `SLoad` carries `L0..L3` during bit positions 0 to 3 (`OD0.0..OD1.0`), stays at 0 for at least 7 clocks (positions 4 to 10 in a 4-drive frame), and pulses to 1 on the last bit, `OD(N-1).2`. Frames run back to back with no idle gap. |
| Register map | Clause 8, Tables 14, 15, 24 | `sgpio_regfile` implements `GPIO_CFG[0]`, `GPIO_CFG[1]`, `GPIO_TX[0]` and `GPIO_TX[1]` for drives 0 to 7. The bit layout is listed under [Register map](#register-map). |
| Blink generators A and B | Tables 15, 16 | Two independent square waves with a period of `(n + 1) / 8 s` and 50% duty cycle, derived from a shared `1/64 s` tick (`tick_64th`). Both reset to `1'b1`. |
| Activity stretcher | Tables 17 to 20, Fig. 12 | A per-drive FSM (`ACT_IDLE`, `ACT_ON`, `ACT_FORCE_OFF`) implements `STRETCH_ACT_ON`, `STRETCH_ACT_OFF`, `MAX_ACT_ON` (0 disables the cap) and `FORCE_ACT_OFF`. When `MAX_ACT_ON` expires, the off time is `max(FORCE_ACT_OFF, STRETCH_ACT_OFF)`, as Clause 8.4.2.3 requires. All timing uses `tick_64th` counters, so there are no multipliers. |
| Disable at frame boundary | Clause 8.4.1 | Clearing `GPIO_ENABLE` mid-stream lets the current frame finish through the falling edge of `OD(N-1).2`. Then `SClock` and `SLoad` park at 0, with no extra clock edge. |
| Output snapshot | Table 5 | `sgpio_serializer` latches `act_data`, `loc_data` and `err_data` while idle or on `frame_done`, so a register write in the middle of a frame cannot corrupt it. `drive_idx` and `bit_idx` advance on `sclk_rise`, so `sdata_out` and `sload_out` change one `clk` cycle after `sclk_out` rises. At 100 kHz that leaves about 5 us of setup and hold around `sclk_fall`. |
| Target receiver | Clause 7 | `sgpio_target` passes `sclk_in`, `sload_in` and `sdata_in_pin` through 2-FF synchronizers and samples on `sclk_fall`. It syncs on 5 or more zeros followed by a 1, and accepts a new sync at any time, so it recovers after a reset without locking out. It updates `led_*` and `frame_received` only after a complete frame of at least 12 bits that ends on bit 2. |
| 64 ms reset timeout | Clause 7.1 | If `SClock`, `SLoad` and `SDataOut` all stay at 1 for `TIMEOUT_CYCLES` (3,200,000 cycles at 50 MHz), the target clears `led_act`, `led_loc`, `led_err`, `vendor_out` and `stream_synced`. |

## Repository layout

```text
sgpio-sff8485/
├── docs/
│   └── screenshots/                # ModelSim waveform and transcript captures
├── rtl/
│   ├── initiator/
│   │   ├── sgpio_clk_gen.v         # SClock divider and edge strobes
│   │   ├── sgpio_fsm.v             # Framing FSM and drive/bit counters
│   │   ├── sgpio_serializer.v      # Snapshot buffer and SDataOut mux
│   │   ├── sgpio_regfile.v         # CFG[0..1] and TX[0..1] register file (8 drives)
│   │   ├── sgpio_blink_gen.v       # 1/64 s prescaler and Blink A/B generators
│   │   ├── sgpio_activity.v        # Activity stretcher FSM and LED mode muxes
│   │   └── sgpio_initiator_top.v   # Initiator top level
│   └── target/
│       └── sgpio_target.v          # SGPIO target receiver
├── tb/
│   ├── tb_sgpio_clk_gen.v          # Unit TB: clock generator
│   ├── tb_sgpio_fsm.v              # Unit TB: framing FSM
│   ├── tb_sgpio_serializer.v       # Unit TB: serializer snapshot buffer
│   ├── tb_sgpio_regfile.v          # Unit TB: register file (8 drives)
│   ├── tb_sgpio_blink_gen.v        # Unit TB: blink generators
│   ├── tb_sgpio_activity.v         # Unit TB: activity stretcher
│   ├── tb_sgpio_initiator_top.v    # Unit TB: initiator top level
│   ├── tb_sgpio_target.v           # Unit TB: target receiver
│   ├── tb_sgpio_loopback.v         # Initiator-to-target loopback with bus monitor (8 tests)
│   ├── tb_review_nd_sweep.v        # Drive-count sweep, blink timing window, disable/re-enable
│   └── tb_review_edge_cases.v      # Mismatched drive-count interop and disable-point sweep
├── fpga/
│   ├── sgpio_fpga_top.v            # DE0-Nano top level with reset and switch synchronizers
│   ├── sgpio.qpf                   # Quartus Prime project
│   ├── sgpio.qsf                   # Device settings and DE0-Nano pin assignments
│   ├── sgpio.sdc                   # 50 MHz timing constraint
│   └── output_files/
│       ├── sgpio.fit.summary       # Fitter resource summary
│       ├── sgpio.sta.summary       # Timing summary
│       └── sgpio.sof               # FPGA bitstream
└── sim/
    ├── run.do                      # Full regression: compiles everything and runs 25 simulations
    └── wave_loopback.do            # Wave layout for tb_sgpio_loopback
```

## Simulation

All testbenches are self-checking and finish with a `PASS:` or `FAIL:` line. [`sim/run.do`](sim/run.do) compiles the 8 RTL modules and 11 testbenches, then runs:

- the 9 `tb_sgpio_*` unit and loopback testbenches;
- `tb_review_nd_sweep` with a static LED pattern at `ND` = 1, 2, 4 and 8, then with `SCEN=2` (blink on drive 0, checking that `SDataOut` and `SLoad` only change just after `SClock` rises) and `SCEN=3` (disable mid-frame, change the pattern, re-enable);
- `tb_review_edge_cases` with initiator/target drive counts of 4/4, 4/8, 8/4, 2/4 and 1/8, then with `GPIO_ENABLE` cleared at 1000, 2000, 3000, 3500 and 4100 ns to check that the bus always parks on a frame boundary.

That is 25 simulations. In the last run, all 25 passed with 0 compile errors and 0 warnings.

From `sim/` in a shell:

```bash
cd sim
vsim -c -do "do run.do; quit -f"
```

To view the loopback waveforms in the ModelSim GUI from `sim/`:

```tcl
do run.do
vsim work.tb_sgpio_loopback
do wave_loopback.do
run -all
```

To run one testbench, or one parameter set, after `run.do` has compiled the library:

```bash
vsim -c work.tb_sgpio_clk_gen -do "run -all; quit -f"
vsim -c -gND=8 -gSCEN=1 work.tb_review_nd_sweep -do "run -all; quit -f"
vsim -c -gNI=4 -gNT=8 -gMODE=0 work.tb_review_edge_cases -do "run -all; quit -f"
```

Expected output from `run.do` (trimmed):

```text
# PASS: tb_sgpio_clk_gen
# PASS: tb_sgpio_fsm
# PASS: tb_sgpio_serializer
# PASS: tb_sgpio_regfile
# PASS: tb_sgpio_blink_gen
# PASS: tb_sgpio_activity
# PASS: tb_sgpio_initiator_top
# PASS: tb_sgpio_target
# PASS: tb_sgpio_loopback (All 8 tests passed)
# ND=4 frames=10 monitor_errors=0 | tgt act=1010 loc=1100 err=0100 vendor=5
# ND=4 target LED mismatches=0
# PASS: tb_review_nd_sweep (ND=4 SCEN=1)
# SCEN2 blink: data changes=723, changes outside 'shortly after rise' window=0
# PASS: tb_review_nd_sweep (ND=4 SCEN=2)
# after disable: sclk=0 sload=0 sdata=1  target synced=1
# PASS: tb_review_nd_sweep (ND=4 SCEN=3)
# INTEROP init=4 target=8 mismatches=0
# PASS: tb_review_edge_cases (NI=4 NT=8 MODE=0 STOP=3000)
# DISABLE STOP=3500 ok
# PASS: tb_review_edge_cases (NI=4 NT=4 MODE=1 STOP=3500)
# SFF-8485 VERIFICATION SUITE REGRESSION COMPLETE
```

The loopback testbench runs these 8 tests: reset levels, frame transmission with a Figure 6 trace, register update between frames, activity stretching over the bus, mid-frame disable, re-enable after disable, recovery from a mid-stream reset, and the 64 ms reset timeout.

### Waveforms

These are from `tb_sgpio_loopback` with the [`wave_loopback.do`](sim/wave_loopback.do) layout. More captures, including the regression transcript, are in [`docs/screenshots/`](docs/screenshots/).

The whole 13.7 us run, covering all 8 tests:

![Loopback overview](docs/screenshots/sim_wave_loopback_full.png)

From 1000 to 3500 ns, right after `CFG[0] = 0C800000` enables the bus. The target syncs on the first frame, picks up vendor bits `C`, and latches the LEDs (`1001`, `1010`, `1100`) at the end of the first complete frame, around 2070 ns:

![First frames, zoomed](docs/screenshots/sim_wave_loopback_zoom.png)

From 7800 to 10500 ns. Writing `CFG[0] = 00000000` at 7850 ns lets the current frame finish, then `SClock` and `SLoad` park low. `CFG[0] = 05800000` at 9250 ns restarts the bus with vendor bits `5`, and the target picks the stream back up without a reset:

![Mid-frame disable and re-enable](docs/screenshots/sim_wave_loopback_disable.png)

## FPGA build

Built with Intel Quartus Prime Lite 20.1.1 (Build 720) for the Cyclone IV E `EP4CE22F17C6` on a DE0-Nano. The top-level entity is `sgpio_fpga_top` with `NUM_DRIVES=4`, `CLK_DIV=500`, `BASE_DIV=781_250` and `TIMEOUT_CYCLES=3_200_000`, constrained to 50 MHz in [`fpga/sgpio.sdc`](fpga/sgpio.sdc). These figures are from the 16 Dec 2026 build.

| Metric | Result | Available or target |
|---|---|---|
| Logic elements | 369 | 22,320 (2%) |
| Combinational functions | 364 | 22,320 (2%) |
| Dedicated logic registers | 215 | 22,320 (under 1%) |
| I/O pins | 26 | 154 (17%), all assigned in `fpga/sgpio.qsf` |
| Memory bits | 0 | 608,256 |
| Embedded 9-bit multipliers | 0 | 132 |
| Fmax, slow 1200 mV 85 C | 157.31 MHz | 50 MHz |
| Setup slack, slow 1200 mV 85 C | +13.643 ns | TNS 0.000 |
| Hold slack, slow 1200 mV 85 C | +0.358 ns | TNS 0.000 |

Timing closes at every corner Quartus checks (slow 85 C, slow 0 C and fast 0 C). Sharing the `1/64 s` prescaler and replacing the multipliers with tick counters brought the design down from 656 logic elements in the first full build.

To rebuild from `fpga/`:

```bash
quartus_sh --flow compile sgpio
```

The demo top level, [`fpga/sgpio_fpga_top.v`](fpga/sgpio_fpga_top.v), connects the initiator straight to a target on the same chip. After reset, a small sequencer writes `CFG[1]`, `TX[0]` and then `CFG[0]` to turn the bus on. The four DIP switches drive `raw_activity`, and the target's LED outputs go to on-board LEDs and the GPIO header, so you can watch the decoded state and probe the bus at the same time.

## Register map

The internal bus is 32 bits wide, with SFF-8485 Byte 0 in bits `[7:0]` and Byte 3 in bits `[31:24]`.

| Address | Register | Bits |
|---|---|---|
| `2'b00` | `CFG[0]` (Table 14) | `[7:0]` reserved; `[11:8]` `VERSION` = 0; `[15:12]` reserved; `[19:16]` `GP_REGISTER_COUNT` = 0; `[22:20]` `CFG_REGISTER_COUNT` = 2; `[23]` `GPIO_ENABLE`; `[31:24]` `SUPPORTED_DRIVE_COUNT` = `NUM_DRIVES` (read-only) |
| `2'b01` | `CFG[1]` (Table 15) | `[7:0]` reserved; `[11:8]` `BLINK_RATE_A`; `[15:12]` `BLINK_RATE_B`; `[19:16]` `MAX_ACT_ON`; `[23:20]` `FORCE_ACT_OFF`; `[27:24]` `STRETCH_ACT_ON`; `[31:28]` `STRETCH_ACT_OFF` |
| `2'b10` | `TX[0]` | Drive bytes in Table 24 Note 4 order: `[31:24]` drive 0, `[23:16]` drive 1, `[15:8]` drive 2, `[7:0]` drive 3 |
| `2'b11` | `TX[1]` | Same order for drives 4 to 7 |

Each TX drive byte holds activity in `[7:5]`, locate in `[4:3]` and error in `[2:0]` (Table 24).

One extension outside the spec: a write to `CFG[0]` also loads `wr_data[27:24]` into `vendor_bits` (`L0..L3`). Byte 3 is read-only in SFF-8485, so reads still return `SUPPORTED_DRIVE_COUNT`. This lets a normal-mode test drive the vendor bits. They reset to `4'h0`, per Clause 8.3.

## Scope decisions

1. `GPIO_RX`, `SDataIn` and the GP registers are left out. Clause 7.4 makes `SDataIn` optional, so `sgpio_target` holds `sdata_out_pin` at `1'b1` and the initiator only has transmit registers.
2. Activity modes `100b` and `101b` both map to `stretched_act` on an active-high `raw_activity`. The design does not tell start-of-frame from end-of-frame packet boundaries (Table 25).
3. All stretch and blink timing shares one free-running `tick_64th` strobe instead of using a prescaler per drive. Since `raw_activity` can arrive at any phase of that tick, the first stretch interval can be up to `1/64 s` (about 15.6 ms) shorter than the rest.
4. The target accepts a sync pulse (`sload_sync && zero_cnt >= 5`) at any time, so it can resync after power-up or a reset in the middle of a stream. It only updates `led_act`, `led_loc`, `led_err` and `frame_received` when `stream_synced && drive_cnt >= 3 && bit_cnt == 2`, which keeps a partial first frame off the LEDs.
5. `fpga/sgpio.qsf` uses 3.3-V LVTTL push-pull outputs, which is fine for a single-board loopback and for probing the GPIO header. A real multi-initiator backplane with wired-OR lines would need open-drain buffers (`altiobuf`, or drive low and release to high-Z) and external pull-up resistors.
