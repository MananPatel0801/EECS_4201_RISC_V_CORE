# Stage 4 Bimodal and Gshare performance

## Repository-reported results

The [benchmark results table](../verif/benchmarks/README.md#results) reports passing runs for seven workloads. This comparison uses the default two-bit Gshare history. The disabled baseline sets `BP_ENABLE=0`, so fetch proceeds sequentially until EX redirects it.

Across all seven workloads, the Bimodal configuration reduces total cycles from **7,466 to 5,308**, a **28.9% reduction**. It improves six workloads and ties the disabled baseline on `bp_alias`. This comparison enables the BTB and return prediction along with Bimodal direction prediction, so it measures the combined predictor.

Two-bit Gshare reduces the total further to **4,836 cycles**, **8.9% below Bimodal**. Bimodal has fewer cycles and reported mispredicts on five workloads. Gshare's gains on the other two outweigh those five differences. The cycle differences below are calculated from the existing table.

| Workload | Cycles saved by Bimodal vs. disabled | Gshare minus Bimodal cycles |
| --- | ---: | ---: |
| `bp_loop` | 34 | +4 |
| `bp_nested` | 48 | +4 |
| `bp_calls` | 110 | +4 |
| `bp_ras_multicall` | 1,674 | +4 |
| `bp_sort` | 44 | +10 |
| `bp_pattern` | 248 | −246 |
| `bp_alias` | 0 | −252 |

## Why the workloads differ

These explanations follow from the RTL and benchmark structure. The reported runs have aggregate mispredict counts, so they do not identify which individual branches account for every difference.

- **Loops and call workloads.** The backward branches in `bp_loop`, `bp_nested`, `bp_calls`, and `bp_ras_multicall` are usually taken. Bimodal concentrates a branch's training in one counter. Gshare can spread that training across several counters as the resolved history varies, adding warm-up misses. The direction selector only changes conditional prediction, so these results do not establish a difference in how the two modes predict calls or returns.
- **Sorting.** `bp_sort` mixes loop control with a data-dependent compare-and-swap branch over a small, fixed input. Bimodal can reuse training by PC on this short run. Gshare's additional history contexts have fewer chances to repeat. The comparison supports a result for this workload and input. [Sorting workload](../verif/benchmarks/bp_sort.S)
- **Alternating outcomes.** `bp_pattern` alternates taken and not taken at one PC, giving a single Bimodal counter opposing updates. Gshare can use the recurring history contexts to select different counters. The reported mispredict count drops from 131 to 8. [Pattern workload](../verif/benchmarks/bp_pattern.S)
- **Aliasing.** `bp_alias` maps an always-taken branch and an always-not-taken branch to the same Bimodal index, so their updates counteract each other. With different history at lookup, Gshare can hash the two PCs to different counters. The reported mispredict count drops from 384 to 258. Gshare's hash can still collide when different PC/history combinations produce the same index. [Aliasing workload](../verif/benchmarks/bp_alias.S)

## Hardware trade-offs and future selection

At the same entry count, both direction tables use two-bit counters. Bimodal indexes with PC bits alone. Gshare adds an XOR in the lookup and update paths, a global history register, and saved lookup history carried through the pipeline so EX trains the counter that IF read. EX updates history with resolved outcomes, which avoids rollback state and leaves closely spaced predictions with older history. The benchmark table reports cycles and mispredicts. Area, clock period, and power would need separate measurements. [Bimodal design](bimodal_predictor.md) · [Gshare RTL](../code/gshare.sv)

A future tournament predictor could maintain both predictors and use a per-branch chooser trained when their predictions disagree. That could preserve Bimodal's advantage on strongly biased branches while using Gshare for branches that benefit from history. The chooser would add storage, update logic, and its own warm-up cost. The benchmark results motivate evaluating that design. The current RTL selects one direction source at build time through `BP_USE_GSHARE`. [Direction selector](../code/branch_predictor.sv)
