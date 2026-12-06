# Stage 4 predictor configuration

## Build settings

These settings are evaluated when the simulator builds the RTL. Size limits
describe valid RTL parameters. Large tables can require additional simulator
or synthesis resources.

| Define | Default | Supported values and effect |
| --- | ---: | --- |
| `BP_ENABLE` | 1 | `0` or `1`. At `0`, fetch proceeds sequentially until EX redirects it. Predictor update enables remain driven by EX outcomes. |
| `BP_USE_GSHARE` | 0 | `0` selects Bimodal. `1` elaborates Gshare and selects it for conditional direction. |
| `BP_BHT_ENTRIES` | 32 | Positive power of two. One entry uses index zero. The chosen word-PC index must fit within the 30 available bits. This size applies to both direction tables. |
| `BP_GHR_BITS` | 2 | With Gshare selected, `0` through `$clog2(BP_BHT_ENTRIES)` inclusive. Zero uses PC-only indexing. The bound is checked when Gshare is elaborated. |
| `BP_BTB_ENTRIES` | 32 | Power of two, at least two, subject to the tag/index width limit below. |
| `BP_BTB_TAG_BITS` | 8 | At least one, with `$clog2(BP_BTB_ENTRIES) + BP_BTB_TAG_BITS + 2 <= 32`. |
| `BP_RAS_DEPTH` | 4 | Power of two, at least two. |
| `BP_RAS_ENABLE` | 1 | `0` or `1`. At `0`, a predicted return uses its BTB target. The RTL still instantiates and updates the stack. |
| `WF_EN` | 1 | Use `0` or `1`. At `1`, decode can read a matching same-cycle WB value. At `0`, the core stalls decode on that match. |

[`bp_pkg.sv`](../code/bp_pkg.sv) · [`constants.svh`](../code/constants.svh) ·
[`branch_predictor.sv`](../code/branch_predictor.sv) · [`btb.sv`](../code/btb.sv) ·
[`ras.sv`](../code/ras.sv) · [`gshare.sv`](../code/gshare.sv)

## Compare configurations

Run from the repository root with the tools in the
[verification guide](bimodal_verification.md). These commands use the same
benchmark image and the default geometry and write-first setting. Run them
sequentially and save any waveforms you want to compare before the next run.
The Makefile names the waveform by test, so repeats can overwrite it.

```sh
# Bimodal
EXTRA_FLAGS= make -C verif run TEST_DIR=stage4-benchmarks TEST=bp_pattern

# Gshare, two history bits
EXTRA_FLAGS='-DBP_USE_GSHARE=1 -DBP_GHR_BITS=2' make -C verif run TEST_DIR=stage4-benchmarks TEST=bp_pattern

# Prediction disabled
EXTRA_FLAGS='-DBP_ENABLE=0' make -C verif run TEST_DIR=stage4-benchmarks TEST=bp_pattern
```

Change one setting at a time and keep the image and remaining settings fixed.

- **Direction or capacity.** Toggle `BP_USE_GSHARE` to compare direction
  algorithms. Keep BTB geometry, RAS settings, and direction-table capacity
  fixed. For a direction-table size sweep, vary `BP_BHT_ENTRIES` and use a
  Gshare history length that fits every tested size. For a history sweep,
  hold the table size fixed.
- **Return targets.** Compare `BP_RAS_ENABLE=1` and `0` with prediction enabled
  on `bp_ras_multicall`. This measures RAS target selection against the BTB
  fallback. Change `BP_RAS_DEPTH` separately to study capacity.
- **BTB geometry.** Vary either entry count or tag width and record the other.
  There is no independent BTB bypass setting. `BP_ENABLE=0` disables all
  fetch predictions, so that baseline measures the combined predictor effect.
- **WB-to-decode bypass.** Add `WF_EN=0` as a Make argument and compare against
  `WF_EN=1` with identical predictor flags. Compare stall counts alongside
  total cycles. Record the test verdict and configuration with each result.

The examples put `EXTRA_FLAGS` in the **environment before** `make`, so the
Makefile can append its own stall/flush defines and any `WF_EN` argument.
Putting `EXTRA_FLAGS=…` **after** `make` makes it a command-line override
and replaces those additions, including `-DWF_EN=…`. The standalone
`tb-%` recipe does not pass `EXTRA_FLAGS` to Verilator. Use the
[parameter sweep](bimodal_verification.md#bht-parameter-sweep) for standalone
BHT size experiments. [Verification Makefile](../verif/Makefile)
