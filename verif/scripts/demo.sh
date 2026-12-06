#!/usr/bin/env bash
# Branch predictor demo. Builds one config at a time (they share verif/obj_dir),
# with `make clean` before each, and prints side-by-side tables.
# Usage: verif/scripts/demo.sh [--trace]
#   (no option)  four comparison tables, about a minute
#   --trace      per-cycle trace of helpers (cycles 58-100), RAS off then on. Before
#                cycle 63 the BTB is still cold and both runs are identical; at 63
#                the first return is fetched.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIF="$ROOT/verif"
TESTS="$VERIF/tests"
TRACE=0
case "${1:-}" in
    "") ;;
    --trace) TRACE=1 ;;
    *) echo "usage: $0 [--trace]" >&2; exit 2 ;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"; make -s clean -C "$VERIF" > /dev/null 2>&1 || true' EXIT
mkdir -p "$WORK/run"

# top_tb has no mispredict counter and prints CPI to 2 decimals; this bound
# module counts retired instructions and EX mispredicts. top_tb is not modified.
cat > "$WORK/demo_count.sv" <<'SV'
module demo_count(input logic clk, input logic reset, input logic [31:0] wb_pc, input logic mispredict);
    int unsigned n = 0, m = 0;
    always_ff @(posedge clk) if (!reset) begin
        if (wb_pc != '0) n <= n + 1;
        if (mispredict) m <= m + 1;
    end
    final $display("Retired insns : %0d\nMispredicts   : %0d", n, m);
endmodule
bind rv_core demo_count demo_count_i(.clk(clk), .reset(reset), .wb_pc(wb_wb1.pc_i), .mispredict(x_mispredict));
SV

# build <wf> <defines>
build() {
    make -s clean -C "$VERIF" > /dev/null
    if ! EXTRA_FLAGS="$2 $WORK/demo_count.sv" make compile-tb -C "$VERIF" WF_EN="$1" QUIET_BUILD=1 \
            > "$WORK/build.log" 2>&1; then
        cat "$WORK/build.log" >&2; exit 1
    fi
}

field() { sed -n "s/^$1[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p" "$2" | tail -n1; }

# measure <key> <x file>: runs the built sim, stores "cycles cpi mispredicts stalls squashes" in $WORK/<key>
measure() {
    local log="$WORK/$1.log" cyc ins
    (cd "$WORK/run" && "$VERIF/obj_dir/Vtop_tb" +MEM_PATH="$2" > "$log" 2>&1) || true
    rm -f "$WORK/run/"*.vcd
    grep -q "Test Passed" "$log" || { echo "FAIL: $1 ($2), see $log" >&2; cat "$log" >&2; exit 1; }
    cyc="$(field 'Total Cycles' "$log")"; ins="$(field 'Retired insns' "$log")"
    echo "$cyc $(awk -v c="$cyc" -v i="$ins" 'BEGIN{printf "%.3f", c/i}') $(field Mispredicts "$log") $(field Stalls "$log") $(field Squashes "$log")" > "$WORK/$1"
}

# row <title> <key-A> <key-B>
table() {
    local a b
    printf '\n%s\n' "$1"
    printf '  %-22s %8s %7s %12s %7s %9s\n' config cycles CPI mispredicts stalls squashes
    for k in "$2:$3" "$4:$5"; do
        set -- $(cat "$WORK/${k%%:*}")
        printf '  %-22s %8s %7s %12s %7s %9s\n' "${k#*:}" "$1" "$2" "$3" "$4" "$5"
    done
}

QSORT="$TESTS/stage4-extended/qsort.x"
HELPERS="$TESTS/stage4-extended/helpers.x"
PATTERN="$TESTS/stage4-benchmarks/bp_pattern.x"
LOOP="$TESTS/stage4-benchmarks/bp_loop.x"

if [ "$TRACE" = 1 ]; then
    for cfg in "RAS off:-DBP_RAS_ENABLE=0" "RAS on:"; do
        echo "=== helpers, ${cfg%%:*}, cycles 58-100 (WF_EN=0) ==="
        build 0 "${cfg#*:} -DBP_TRACE"
        (cd "$WORK/run" && "$VERIF/obj_dir/Vtop_tb" +MEM_PATH="$HELPERS" +TRACE_START=58 +TRACE_CYCLES=43 | grep -E '^( *[0-9]+ \||cyc \|)')
        rm -f "$WORK/run/"*.vcd
        echo
    done
    exit 0
fi

echo "building and running 5 configs, one at a time..."
build 0 "-DBP_ENABLE=0";                      measure qsort_off "$QSORT"
build 0 "-DBP_RAS_ENABLE=0";                  measure qsort_bhtbtb "$QSORT"; measure helpers_noras "$HELPERS"
build 0 "";                                   measure helpers_ras "$HELPERS"; measure pattern_bimodal "$PATTERN"; measure loop_wf0 "$LOOP"
build 0 "-DBP_USE_GSHARE=1 -DBP_GHR_BITS=2";  measure pattern_gshare "$PATTERN"
build 1 "";                                   measure loop_wf1 "$LOOP"

table "a) qsort, WF_EN=0"          qsort_off "predictor off"        qsort_bhtbtb "BHT+BTB"
table "b) helpers, WF_EN=0"        helpers_noras "RAS off (BHT+BTB)" helpers_ras "RAS on"
table "c) bp_pattern, WF_EN=0"     pattern_bimodal "bimodal (default)" pattern_gshare "gshare, 2-bit history"
table "d) bp_loop, default predictor" loop_wf0 "WF_EN=0"            loop_wf1 "WF_EN=1"
