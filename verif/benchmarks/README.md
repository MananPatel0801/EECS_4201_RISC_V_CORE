# Stage 4 Branch Predictor Benchmarks

This directory contains directed benchmarks for evaluating the Stage 4 branch predictor.

## Positive cases

- `bp_loop` - simple repeated loop with a backward conditional branch
- `bp_nested` - nested loops to exercise repeated branch behavior
- `bp_calls` - repeated function calls and returns
- `bp_sort` - branch-heavy sorting workload
- `bp_ras_multicall` - one leaf function called from four call sites and a two-level call chain called from two sites; the return target changes from call to call, so the BTB alone mispredicts most returns and a return-address stack should predict them. The call sites and function bodies are spaced so the measured branches do not share a BTB slot, which isolates the RAS effect from BTB aliasing

## Stress / negative cases

- `bp_pattern` - alternating or difficult-to-predict branch outcomes
- `bp_alias` - branches designed to exercise predictor table aliasing

The benchmarks are used to compare correctness, CPI, stalls, flushes, and predictor behavior against the Stage 2 baseline.
