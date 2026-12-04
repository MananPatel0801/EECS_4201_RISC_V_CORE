#!/usr/bin/env bash
# Predictor / register-file matrix. Configs run strictly one at a time (they
# share verif/obj_dir), with `make clean` before each.
# Usage: verif/scripts/run_matrix.sh [--quick] [--only=<group>] [competition_dir]
#   --quick          main matrix only (no RAS depth or gshare history sweeps)
#   --only=<group>   main matrix for one group: competition, stage4 (includes
#                    branch-6), new-branch or new-ras
#   competition_dir  folder of competition .x files; skipped if absent
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIF="$ROOT/verif"
TESTS="$VERIF/tests"

QUICK=0
ONLY=""
COMP=""
for a in "$@"; do
    case "$a" in
        --quick) QUICK=1 ;;
        --only=competition|--only=stage4|--only=new-branch|--only=new-ras) ONLY="${a#--only=}"; QUICK=1 ;;
        -*) echo "usage: $0 [--quick] [--only=<group>] [competition_dir]" >&2; exit 2 ;;
        *) COMP="$a" ;;
    esac
done
if [ -n "$COMP" ] && [ -d "$COMP" ]; then
    COMP="$(cd "$COMP" && pwd)"
else
    echo "competition: ${COMP:-no folder given}, skipping"
    COMP=""
fi

OUT="$ROOT/results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT/logs" "$OUT/run"
CSV="$OUT/matrix.csv"
MD="$OUT/matrix.md"
echo "sweep,config,wf_en,group,test,result,cycles,instructions,cpi,tb_cpi,mispredicts,stalls,squashes" > "$CSV"

# top_tb prints CPI to 2 decimals only; this counts retired instructions the
# same way it does, so cycles/instructions is exact. top_tb is not modified.
cat > "$OUT/insn_count.sv" <<'SV'
module insn_count(input logic clk, input logic reset, input logic [31:0] wb_pc);
    int unsigned n = 0;
    always_ff @(posedge clk) if (!reset && wb_pc != '0) n <= n + 1;
    final $display("Retired insns : %0d", n);
endmodule
bind rv_core insn_count insn_count_i(.clk(clk), .reset(reset), .wb_pc(wb_wb1.pc_i));
SV

NEW_BRANCH="bsearch qsort list_bst interp interp_o2 strops sieve nqueens"
NEW_RAS="fib2 helpers deep_rec mutual"
BRANCH6="bp_alias bp_calls bp_loop bp_nested bp_pattern bp_sort"

FAILED=0

# field <label> <log>: the number after "label :"
field() { sed -n "s/^$1[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p" "$2" | tail -n1; }

# want <group>: true unless --only picked another one
want() { [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }

# run_test <group[ group]> <x file>   (uses SWEEP, CFG, WF)
run_test() {
    local groups="$1" x="$2" name log result cyc ins cpi row g
    name="$(basename "$x" .x)"
    log="$OUT/logs/$SWEEP.$CFG.wf$WF.$name.log"
    (cd "$OUT/run" && "$VERIF/obj_dir/Vtop_tb" +MEM_PATH="$x" > "$log" 2>&1) || true
    rm -f "$OUT/run/"*.vcd
    result=FAIL
    grep -q "Test Passed" "$log" && result=PASS
    grep -q "TIMEOUT" "$log" && result=TIMEOUT
    [ "$result" = PASS ] || { FAILED=1; echo "  $name: $result (see $log)"; }
    cyc="$(field 'Total Cycles' "$log")"
    ins="$(field 'Retired insns' "$log")"
    cpi=""
    [ -n "$cyc" ] && cpi="$(awk -v c="$cyc" -v i="$ins" 'BEGIN { printf "%.6f", c / i }')"
    row="$name,$result,$cyc,$ins,$cpi,$(field 'Final CPI' "$log"),$(field Mispredicts "$log"),$(field Stalls "$log"),$(field Squashes "$log")"
    for g in $groups; do echo "$SWEEP,$CFG,$WF,$g,$row" >> "$CSV"; done
}

# run_config <sweep> <config name> <WF_EN> <verilator defines>
run_config() {
    SWEEP="$1" CFG="$2" WF="$3"
    local defs="$4" x n groups
    echo "== $SWEEP: $CFG, WF_EN=$WF"
    make -s clean -C "$VERIF" > /dev/null
    # EXTRA_FLAGS goes in through the environment so the Makefile's += still applies.
    if ! EXTRA_FLAGS="$defs $OUT/insn_count.sv" make compile-tb -C "$VERIF" WF_EN="$WF" QUIET_BUILD=1 \
            > "$OUT/logs/$SWEEP.$CFG.wf$WF.build.log" 2>&1; then
        echo "  build failed (see $OUT/logs/$SWEEP.$CFG.wf$WF.build.log)"
        echo "$SWEEP,$CFG,$WF,-,-,BUILD_FAIL,,,,,,," >> "$CSV"
        return
    fi
    if [ -n "$COMP" ] && want competition; then
        for x in "$COMP"/*.x; do run_test competition "$x"; done
    fi
    if want stage4; then
        for x in "$TESTS"/stage4-benchmarks/*.x; do
            n="$(basename "$x" .x)"
            groups=stage4-7
            case " $BRANCH6 " in *" $n "*) groups="branch-6 stage4-7" ;; esac
            run_test "$groups" "$x"
        done
    fi
    if want new-branch; then
        for n in $NEW_BRANCH; do run_test new-branch "$TESTS/stage4-extended/$n.x"; done
    fi
    if want new-ras; then
        for n in $NEW_RAS; do run_test new-ras "$TESTS/stage4-extended/$n.x"; done
    fi
}

for wf in 0 1; do
    run_config main bp-off     "$wf" "-DBP_ENABLE=0"
    run_config main bht-btb    "$wf" "-DBP_RAS_ENABLE=0"
    run_config main bht-btb-ras "$wf" ""
    run_config main gshare-h2  "$wf" "-DBP_USE_GSHARE=1 -DBP_GHR_BITS=2"
done
if [ "$QUICK" = 0 ]; then
    # ras.sv only accepts powers of two, so depth 6 is reported as BUILD_FAIL.
    for d in 2 4 6 8 16; do run_config ras-depth "depth-$d" 0 "-DBP_RAS_DEPTH=$d"; done
    for h in 0 1 2 3 4 5; do run_config gshare-hist "hist-$h" 0 "-DBP_USE_GSHARE=1 -DBP_GHR_BITS=$h"; done
fi
make -s clean -C "$VERIF" > /dev/null
rm -rf "$OUT/run"

# Markdown: one summary table per group (rows = configs), then per-test rows.
# "CPI" is the geomean of exact CPIs; "CPI (TB)" is the geomean of top_tb's
# 2-decimal CPIs, the method behind the earlier project numbers.
{
    echo "# Matrix results ($(git -C "$ROOT" rev-parse --short HEAD))"
    awk -F, '
    NR == 1 { next }
    $6 == "BUILD_FAIL" { bad[++nb] = $1 " " $2 " (WF_EN=" $3 ")"; next }
    {
        g = $4; k = $1 SUBSEP $2 SUBSEP $3 SUBSEP g
        if (!(g in gseen)) { gseen[g] = 1; gorder[++ng] = g }
        if (!(k in n)) { n[k] = 0; korder[++nk] = k }
        total[k]++
        if ($6 != "PASS") next
        n[k]++; lg[k] += log($9); lt[k] += log($10)
        cyc[k] += $7; ins[k] += $8; mis[k] += $11; st[k] += $12; sq[k] += $13
    }
    END {
        for (i = 1; i <= ng; i++) {
            print "\n## " gorder[i] "\n"
            print "| sweep | config | WF_EN | pass | CPI | CPI (TB) | cycles | instructions | mispredicts | stalls | squashes |"
            print "|---|---|---|---|---|---|---|---|---|---|---|"
            for (j = 1; j <= nk; j++) {
                k = korder[j]; split(k, p, SUBSEP)
                if (p[4] != gorder[i]) continue
                printf "| %s | %s | %s | %d/%d | %s | %s | %d | %d | %d | %d | %d |\n", p[1], p[2], p[3], n[k], total[k],
                    n[k] ? sprintf("%.4f", exp(lg[k] / n[k])) : "-",
                    n[k] ? sprintf("%.4f", exp(lt[k] / n[k])) : "-",
                    cyc[k], ins[k], mis[k], st[k], sq[k]
            }
        }
        if (nb) { print "\n## Configs that did not build\n"; for (i = 1; i <= nb; i++) print "- " bad[i] }
    }' "$CSV"
    echo
    echo "## Per test"
    echo
    echo "| sweep | config | WF_EN | group | test | result | cycles | instructions | CPI | mispredicts | stalls | squashes |"
    echo "|---|---|---|---|---|---|---|---|---|---|---|---|"
    # branch-6 rows repeat stage4-7 rows
    awk -F, 'NR > 1 && $4 != "branch-6" && $6 != "BUILD_FAIL" {
        printf "| %s | %s | %s | %s | %s | %s | %s | %s | %.4f | %s | %s | %s |\n", $1, $2, $3, $4, $5, $6, $7, $8, $9, $11, $12, $13 }' "$CSV"
} > "$MD"

echo "wrote $CSV"
echo "wrote $MD"
exit "$FAILED"
