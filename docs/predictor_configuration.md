# Stage 4 predictor configuration

## Build settings

These settings are evaluated when the simulator builds the RTL. Size limits
describe valid RTL parameters. Large tables can require additional simulator
or synthesis resources.

| Define | Default | Supported values and effect |
| --- | ---: | --- |
| `BP_ENABLE` | 1 | `0` or `1`. At `0`, fetch proceeds sequentially until EX redirects it. Predictor update enables remain driven by EX outcomes. |
| `BP_BHT_ENTRIES` | 32 | Positive power of two. One entry uses index zero. The chosen word-PC index must fit within the 30 available bits. |
| `BP_BTB_ENTRIES` | 32 | Power of two, at least two, subject to the tag/index width limit below. |
| `BP_BTB_TAG_BITS` | `30 - $clog2(BP_BTB_ENTRIES)` (25 at 32 entries) | At least one, with `$clog2(BP_BTB_ENTRIES) + BP_BTB_TAG_BITS + 2 <= 32`. The default covers all of PC[31:2], so BTB entries never alias. A smaller value saves storage but lets PCs that share index and tag bits use each other's entry. |
| `BP_RAS_DEPTH` | 4 | Power of two, at least two. |
| `BP_RAS_ENABLE` | 1 | `0` or `1`. At `0`, a predicted return uses its BTB target. The RTL still instantiates and updates the stack. |
| `BP_PREDECODE` | 1 | `0` or `1`. At `1`, fetch checks the fetched opcode and follows a prediction only for a branch, JAL or JALR; any other instruction falls through to PC + 4 even on a BTB hit. At `0`, fetch uses the predictor output unchanged. |
| `WF_EN` | 1 | Use `0` or `1`. At `1`, decode can read a matching same-cycle WB value. At `0`, the core stalls decode on that match. |

[`bp_pkg.sv`](../code/bp_pkg.sv) · [`constants.svh`](../code/constants.svh) ·
[`branch_predictor.sv`](../code/branch_predictor.sv) · [`btb.sv`](../code/btb.sv) ·
[`ras.sv`](../code/ras.sv)

## Compare configurations

Run from the repository root with the tools in the
[verification guide](bimodal_verification.md). These commands use the same
benchmark image and the default geometry and write-first setting. Run them
sequentially and save any waveforms you want to compare before the next run.
The Makefile names the waveform by test, so repeats can overwrite it.

```sh
# Bimodal
EXTRA_FLAGS= make -C verif run TEST_DIR=stage4-benchmarks TEST=bp_pattern

# Prediction disabled
EXTRA_FLAGS='-DBP_ENABLE=0' make -C verif run TEST_DIR=stage4-benchmarks TEST=bp_pattern
```

Change one setting at a time and keep the image and remaining settings fixed.

- **Capacity.** Vary `BP_BHT_ENTRIES` with BTB geometry and RAS settings
  held fixed.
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
