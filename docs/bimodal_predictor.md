# Stage 4 Bimodal branch predictor

The Bimodal branch history table (BHT) is the core's default direction predictor
for conditional branches. [`bht.sv`](../code/bht.sv) learns each indexed branch's
recent taken/not-taken bias with two bits per entry. It supplies a direction in
the fetch cycle, while the branch target buffer (BTB) supplies the target and
identifies the kind of control flow.

## Counter behavior

Each counter resets to weakly not taken (`01`). A resolved taken outcome
increments the counter toward `11`. A resolved not-taken outcome decrements it
toward `00`. Both endpoints saturate. The most significant bit gives
`pred_taken_o`.

| State | Prediction | Next if taken | Next if not taken |
| --- | --- | --- | --- |
| `00` | Strongly not taken | `01` | `00` |
| `01` (reset) | Weakly not taken | `10` | `00` |
| `10` | Weakly taken | `11` | `01` |
| `11` | Strongly taken | `11` | `10` |

Two bits give the predictor hysteresis. A frequently taken loop can reach
`11`, absorb a single not-taken exit by moving to `10`, and still predict
taken when the loop is entered again. A single-bit last-outcome predictor would
flip on that exit.

## PC indexing and configuration

For a power-of-two table with more than one entry, the index is
`PC[IDX_W+1:2]`, where `IDX_W = $clog2(ENTRIES)`. Word-aligned instruction
addresses leave the bottom two bits unused. The default 32-entry table uses
`PC[6:2]` and stores 64 counter bits. The one-entry configuration maps every
PC to index zero.

The BHT stores untagged counters. Two branch PCs separated by 128 bytes, for
example, share a counter in the default configuration. Branches with opposing
biases can undo each other's training. Increasing the table size uses more
storage and can reduce index collisions.

| Setting | Default | Effect |
| --- | --- | --- |
| `BP_BHT_ENTRIES` | `32` | Sets `bp_pkg::BHT_ENTRIES`, which the top level passes to `bht.ENTRIES`. Use a positive power of two, including one. |
| `BP_USE_GSHARE` | `0` | Selects the BHT as the conditional direction source. Setting it to `1` selects Gshare at build time. |
| `BP_ENABLE` | `1` | Enables fetch predictions. Setting it to `0` makes fetch proceed sequentially until EX redirects it. |

[`bp_pkg.sv`](../code/bp_pkg.sv) defines the build settings and the fixed
two-bit counter encoding.

## Fetch, resolution, and training

1. **Fetch.** [`branch_predictor.sv`](../code/branch_predictor.sv) sends the
   fetch PC to the BHT and BTB in parallel. With prediction enabled and the
   BHT selected, a BTB hit of kind `BR_COND` combines the BHT direction with
   the stored target. A BTB miss or a conditional not-taken prediction
   falls through to `PC + 4` during normal fetch.
2. **Pipeline.** [`rv_core.sv`](../code/rv_core.sv) carries the combined
   prediction with the instruction in `f_d_pred` and `d_x_pred`. EX compares
   the saved direction with the actual outcome and checks the target when
   taken. A mismatch redirects fetch to the actual target or fall-through
   address and squashes the two younger pipeline slots.
3. **Training.** EX sends the resolved PC and outcome in `x_upd`.
   `bht_upd_valid` is true for resolved conditional branches, so both taken
   and not-taken outcomes train the counter indexed by the EX PC. The BTB
   writes an entry only for resolved taken control flow. This allows a cold
   taken conditional branch to train the BHT and populate the BTB on the
   same edge.

BHT lookup is combinational. Reset and training occur on the rising clock
edge. When fetch samples a prediction on the same edge that EX updates that
counter, fetch sees the old value. A lookup after the edge sees the updated
value.
