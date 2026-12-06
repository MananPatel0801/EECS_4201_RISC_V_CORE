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

## C benchmarks

Self-checking C programs built for RV32I with no libc or libgcc, ending with
the same ECALL convention as the `bp_*` programs (`x1 = 1` on pass).
`./build.sh` rebuilds the `-O0` images committed here; copies for the harness
are in `verif/tests/stage4-extended/`:

```
make sim TEST_DIR=stage4-extended -C verif/
```

Each is sized to stay under the testbench's 10000-cycle limit.

Branch-heavy:

- `bsearch` - many binary searches over a sorted array
- `qsort` - recursive quicksort
- `list_bst` - linked-list walk, recursive BST insert and in-order traversal
- `interp` - bytecode interpreter around a `switch` (gcc emits a jump table with an indirect `jr` at `-O2`, a compare chain at `-O0`)
- `interp_o2` - `interp.c` built at `-O2`, so the dispatch goes through the jump table
- `strops` - `strlen`/`strcmp` style loops
- `sieve` - Sieve of Eratosthenes
- `nqueens` - backtracking, first solution of 6 queens

Return-address stack:

- `fib2` - recursive Fibonacci with two call sites
- `helpers` - one small helper called from five call sites
- `deep_rec` - recursion 32 deep from two call sites, overflows small stacks
- `mutual` - two mutually recursive functions

## Running the predictor matrix

```
verif/scripts/run_matrix.sh [--quick] [--only=<group>] [competition_dir]
```

Writes `results/<timestamp>/matrix.csv` (one row per test) and `matrix.md`
(geomean CPI and totals per group). Configs run one at a time with
`make clean` before each; do not start a second run or `make` in the same
checkout. `competition_dir` is a local folder of competition `.x` files and is
skipped if absent.

- Main matrix: `WF_EN` 0/1 x predictor off, BHT+BTB, BHT+BTB+RAS, gshare (2-bit history)
- Sweeps at `WF_EN=0`: RAS depth 2/4/6/8/16 and gshare history 0-5 (`--quick` skips these)
- `--only=competition|stage4|new-branch|new-ras` runs the main matrix for one group

`ras.sv` only accepts power-of-two depths, so depth 6 is listed as not built.

## gshare

`code/gshare.sv` is a second direction predictor for conditional branches.
It indexes its 2-bit counters with `pc[IDX_W+1:2] ^ history`, where the
history register holds the outcomes of the last `GHR_BITS` resolved
conditional branches (default 2). The history is updated in EX when a
branch resolves, not speculatively at fetch, so a flush never touches it:
wrong-path branches are squashed before they reach EX. The history each
branch was looked up with travels down the pipeline in `bp_pred_t.ghr` and
comes back in `bp_update_t.ghr`, so the update trains the same counter the
prediction read.

The BHT is the default. `USE_GSHARE` switches direction prediction to
gshare, and gshare is only built when it is selected:

```
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif                                  # BHT (default)
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif EXTRA_FLAGS="-DBP_USE_GSHARE=1"  # gshare, 2 bits
make run TEST_DIR=stage4-benchmarks TEST=bp_pattern -C verif EXTRA_FLAGS="-DBP_USE_GSHARE=1 -DBP_GHR_BITS=3"
```

With gshare on, `GHR_BITS` must be at most log2(`BHT_ENTRIES`).

## Results

Cycles / mispredicts for each benchmark. "Stage 2" is `BP_EN = 0` (every
branch predicted not taken). All runs pass.

| Benchmark          | Stage 2  | BHT      | gshare, 2 bits (default) | gshare, 3 bits | gshare, 5 bits |
|--------------------|----------|----------|--------------------------|----------------|----------------|
| `bp_alias`         | 1685/384 | 1685/384 | 1433/258                 | 1433/258       | 1435/259       |
| `bp_calls`         | 230/59   | 120/4    | 124/6                    | 126/7          | 130/9          |
| `bp_loop`          | 88/19    | 54/2     | 58/4                     | 60/5           | 64/7           |
| `bp_nested`        | 184/31   | 136/7    | 140/9                    | 144/11         | 152/15         |
| `bp_pattern`       | 1235/255 | 987/131  | 741/8                    | 741/8          | 745/10         |
| `bp_ras_multicall` | 3616/849 | 1942/12  | 1946/14                  | 1948/15        | 1952/17        |
| `bp_sort`          | 428/44   | 384/22   | 394/27                   | 390/25         | 416/38         |
| **Total cycles**   | 7466     | 5308     | 4836                     | 4842           | 4894           |

gshare wins clearly on `bp_pattern` and `bp_alias`, where a branch's
outcome depends on the branches before it. It loses a few cycles on the
simple loops, because each new history value starts on a fresh, untrained
counter before it warms up. A longer history makes that warm-up cost
bigger, which is why 2 bits is the best setting here. Neither predictor
wins everywhere, which is the case for a tournament predictor that picks
between them per branch.
