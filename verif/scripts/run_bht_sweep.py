#!/usr/bin/env python3
"""Run independent BHT correctness configurations with installed Verilator.

From the repository root in Linux/WSL:
    python3 verif/scripts/run_bht_sweep.py

Each build sets BP_BHT_ENTRIES for bht_tb's default instance. Its existing
fixed-size regression instances also run, unchanged. No integrated predictor
performance is measured. Logs, binaries, commands and summary.txt are retained
in a fresh temporary directory, or a fresh --output-dir supplied by the user.
An integrated predictor sweep can later reuse this per-configuration build/log
pattern; it will need its own testbench and performance measurements.
"""

import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def positive_int(value):
    number = int(value)
    if number <= 0:
        raise argparse.ArgumentTypeError("must be positive")
    return number


def run_logged(command, cwd, log, timeout):
    """Return a diagnostic on failure; keep subprocess output out of the table."""
    try:
        with log.open("w", encoding="utf-8") as stream:
            result = subprocess.run(command, cwd=cwd, stdout=stream,
                                    stderr=subprocess.STDOUT, timeout=timeout)
        if result.returncode:
            return f"exit {result.returncode}; see {log.name}"
    except subprocess.TimeoutExpired:
        return f"timeout after {timeout}s; see {log.name}"
    except OSError as error:
        return str(error)
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path,
                        help="new directory for retained results (must not exist)")
    parser.add_argument("--verilator", default="verilator")
    parser.add_argument("--jobs", type=positive_int, default=2)
    parser.add_argument("--build-timeout", type=positive_int, default=600)
    parser.add_argument("--run-timeout", type=positive_int, default=60)
    args = parser.parse_args()
    verilator = shutil.which(args.verilator)
    if not verilator:
        parser.error("Verilator not found; run in an existing Linux/WSL toolchain")
    root = Path(__file__).resolve().parents[2]
    testbench = root / "verif/bht_tb.sv"
    if not testbench.is_file() or not (root / "code/bht.sv").is_file():
        parser.error("expected code/bht.sv and verif/bht_tb.sv beside this helper")
    if args.output_dir:
        output = args.output_dir.resolve()
        output.mkdir(parents=True, exist_ok=False)
    else:
        output = Path(tempfile.mkdtemp(prefix="eecs4201-bht-sweep-"))
    print(f"Results: {output}", flush=True)
    print("Correctness only; fixed-size regression instances also run.", flush=True)
    rows = []
    # Rebuild bht_tb for each BP_BHT_ENTRIES value. Only its default
    # instance changes size. The 1-, 2-, 16-, and 64-entry instances
    # run in every build.
    for size in (16, 32, 64, 128, 256):
        case = output / str(size)
        case.mkdir()
        binary = case / "obj/Vbht_tb"
        # Older Verilator releases need this raised to elaborate the
        # synchronous array-reset loop at the larger sweep sizes.
        command = [verilator, "--binary", "-sv", "--timing",
                   "--unroll-count", "256",
                   "--timescale", "1ns/1ps", "--top-module", "bht_tb",
                   f"-DBP_BHT_ENTRIES={size}", "-y", str(root / "code"),
                   "+librescan", f"-I{root / 'verif'}", str(testbench),
                   "--Mdir", str(case / "obj"), "-o", "Vbht_tb",
                   "-j", str(args.jobs)]
        (case / "commands.json").write_text(json.dumps(
            {"build": command, "run": [str(binary)]}, indent=2) + "\n",
            encoding="utf-8")
        print(f"BHT[{size}]: building and running...", flush=True)
        # Build and simulation have separate logs and timeouts. A failed
        # build skips simulation for this size.
        error = run_logged(command, case, case / "build.log", args.build_timeout)
        checks = "-"
        if error is None:
            error = run_logged([str(binary)], case, case / "run.log", args.run_timeout)
        if error is None:
            # Require both the PASS line for the requested size and the
            # overall marker, which includes the fixed-size instances.
            # The check count comes from the size-specific PASS line.
            text = (case / "run.log").read_text(encoding="utf-8", errors="replace")
            match = re.search(rf"^BHT\[{size}\]: PASS \((\d+) prediction checks\)$",
                              text, re.MULTILINE)
            if not match or "bht_tb: OVERALL PASS" not in text:
                error = "missing size-specific or overall PASS; see run.log"
            else:
                checks = match.group(1)
        # A subprocess error or missing PASS marker fails this row.
        # Continue the sweep so the summary covers all requested sizes.
        status = "FAIL" if error else "PASS"
        rows.append(f"{size:>7}  {status:<6}  {checks:>10}  {error or 'completed'}")
        summary = "BHT correctness sweep (no performance measurements)\n"
        summary += "Entries  Result      Checks  Detail\n" + "\n".join(rows) + "\n"
        (output / "summary.txt").write_text(summary, encoding="utf-8")
        print(rows[-1], flush=True)
    print(f"Summary: {output / 'summary.txt'}", flush=True)
    return int(any("FAIL" in row for row in rows))


if __name__ == "__main__":
    raise SystemExit(main())
