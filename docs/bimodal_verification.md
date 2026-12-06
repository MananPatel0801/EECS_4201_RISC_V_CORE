# Stage 4 Bimodal verification guide

Run these commands from the repository root on Linux or WSL. The simulation
builds require Verilator with SystemVerilog timing support, GNU Make, and a
C++ toolchain. The sweep also requires Python 3. The directed tests use the
checked-in `.x` images. A RISC-V assembler and linker are needed only to
regenerate those images. GTKWave is optional for viewing VCD traces.

## Standalone BHT testbench

```sh
make -C verif tb-bht_tb
```

The Makefile builds and runs `verif/obj_dir_bht_tb/Vbht_tb`. The testbench
compares predictions against a reference model at the configured default size
and at fixed sizes of 1, 2, 16, and 64 entries. Look for
`bht_tb: OVERALL PASS`. For a failure, the preceding `FAIL` lines identify
the instance, check, PC, observed bit, and expected bit. A failing check or
watchdog timeout ends the run with `$fatal`.
[`bht_tb.sv`](../verif/bht_tb.sv)

## BHT parameter sweep

```sh
python3 verif/scripts/run_bht_sweep.py
python3 verif/scripts/run_bht_sweep.py --output-dir /tmp/eecs4201-bht-results
```

Use either command. The first creates a fresh temporary directory and prints
its path. The second uses the named directory, which must not already exist.
The script rebuilds the default instance for 16, 32, 64, 128, and 256 entries.
The fixed-size instances run in each build.

Read `summary.txt` for each size's result, prediction check count, and failure
detail. Each size directory retains `commands.json`, `build.log`, and, if
simulation starts, `run.log`. A row passes only after successful build and run
commands, a size-specific PASS line, and the overall PASS marker. A subprocess
failure, timeout, or missing marker fails that size, and the sweep exits
nonzero if any row fails. [Sweep script](../verif/scripts/run_bht_sweep.py)

## Directed branch recovery

```sh
make -C verif sim TEST_DIR=stage4-directed TEST=wrong-direction
make -C verif sim TEST_DIR=stage4-directed TEST=branch-after-stall
make -C verif sim TEST_DIR=stage4-directed TEST=back-to-back
```

These commands use the default Bimodal configuration. Check the console for
`Test Passed`, `Test Failed`, or `Simulation TIMEOUT`. For these programs,
`top_tb` checks that `x1` equals 1 after the ECALL delay. The runner appends a
verdict and available metrics to `verif/_results.txt` and saves the waveform
as `verif/Sim/<test>.vcd` when a trace is produced. Use the printed verdict
and latest matching results row. The directed Make target can exit
successfully after an architectural failure or timeout.
[`top_tb.sv`](../verif/top_tb.sv) · [Verification Makefile](../verif/Makefile)

## Coverage limits

- The unit test and sweep check direction-counter behavior through the
  prediction output. They do not exercise the BTB, the full pipeline, or
  benchmark performance.
- The three assembly tests check architectural outcomes for cold redirects,
  a load-use dependency, and consecutive taken branches on the executed
  path. Their signatures alone do not establish exact stall timing or
  predictor table updates. Use `load_use`, `stall`, `x_mispredict`,
  `flush`, and `x_upd` in the directed trace to inspect those events.
- The directed harness detects ECALL in fetch, so its completion check is
  sensitive to speculative fetches. The documented Make targets also omit
  `--assert`. A passing result covers the testbench checks that ran.

See the [Bimodal design](bimodal_predictor.md) for the predictor interface
and [performance analysis](bimodal_performance.md) for the reported benchmark
comparison.
