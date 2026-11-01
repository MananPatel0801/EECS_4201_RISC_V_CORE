# Stage 4 Branch Predictor Benchmarks

This directory contains directed benchmarks for evaluating the Stage 4 branch predictor.

## Positive cases

- `bp_loop` - simple repeated loop with a backward conditional branch
- `bp_nested` - nested loops to exercise repeated branch behavior
- `bp_calls` - repeated function calls and returns
- `bp_sort` - branch-heavy sorting workload

## Stress / negative cases

- `bp_pattern` - alternating or difficult-to-predict branch outcomes
- `bp_alias` - branches designed to exercise predictor table aliasing

The benchmarks are used to compare correctness, CPI, stalls, flushes, and predictor behavior against the Stage 2 baseline.