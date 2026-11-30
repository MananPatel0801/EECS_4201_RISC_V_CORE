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

## gshare

`code/gshare.sv` is a second direction predictor for conditional branches.
It indexes its 2-bit counters with `pc[IDX_W+1:2] ^ history`, where the
history register holds the outcomes of the last `GHR_BITS` resolved
conditional branches. The history is updated in EX (not speculatively), and
the history each branch was looked up with travels down the pipeline in
`bp_pred_t.ghr` and comes back in `bp_update_t.ghr`, so the update trains
the same counter the prediction read.

The BHT and gshare are both always trained. `USE_GSHARE` picks which one
predicts direction:

```
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif                                  # BHT (default)
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif EXTRA_FLAGS="-DBP_USE_GSHARE=1"  # gshare
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif EXTRA_FLAGS="-DBP_USE_GSHARE=1 -DBP_GHR_BITS=3"
```

## Results

Cycles / mispredicts for each benchmark. "Stage 2" is `BP_EN = 0` (every
branch predicted not taken). All runs pass.

| Benchmark          | Stage 2  | BHT      | gshare, 3 bits | gshare, 5 bits (default) |
|--------------------|----------|----------|----------------|--------------------------|
| `bp_alias`         | 1685/384 | 1685/384 | 1433/258       | 1435/259                 |
| `bp_calls`         | 230/59   | 120/4    | 126/7          | 130/9                    |
| `bp_loop`          | 88/19    | 54/2     | 60/5           | 64/7                     |
| `bp_nested`        | 184/31   | 136/7    | 144/11         | 152/15                   |
| `bp_pattern`       | 1235/255 | 987/131  | 741/8          | 745/10                   |
| `bp_ras_multicall` | 3616/849 | 1942/12  | 1948/15        | 1952/17                  |
| `bp_sort`          | 428/44   | 384/22   | 390/25         | 416/38                   |
| **Total cycles**   | 7466     | 5308     | 4842           | 4894                     |

gshare wins clearly on `bp_pattern` and `bp_alias`, where a branch's
outcome depends on the branches before it. It loses a few cycles on the
simple loops, because each new history value starts on a fresh, untrained
counter before it warms up. Neither predictor wins everywhere, which is
the case for a tournament predictor that picks between them per branch.
