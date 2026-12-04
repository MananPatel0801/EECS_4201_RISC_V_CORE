#!/usr/bin/env bash
# Builds the C benchmarks into .x images (one 32-bit word per line).
# Usage: ./build.sh [-O0|-O2] [out_dir]   (default: -O0, this directory)
# The committed .x files are the -O0 build.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OPT="${1:--O0}"
OUT="${2:-$HERE}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"
# No libgcc and no libc are linked, so an accidental * / % or memcpy fails here.
for c in "$HERE"/*.c; do
    n=$(basename "$c" .c)
    riscv64-elf-gcc -march=rv32i -mabi=ilp32 "$OPT" -ffreestanding -fno-builtin \
        -fno-tree-loop-distribute-patterns -Wall -Wextra -nostdlib -static \
        -Wl,--no-relax -T "$HERE/link.ld" "$HERE/crt0.S" "$c" -o "$TMP/$n.elf"
    riscv64-elf-objcopy -O binary "$TMP/$n.elf" "$TMP/$n.bin"
    hexdump -v -e '1/4 "%08x\n"' "$TMP/$n.bin" > "$OUT/$n.x"
    words=$(wc -l < "$OUT/$n.x")
    # main_memory.sv loads only the first 1000 words
    [ "$words" -le 1000 ] || { echo "$n: $words words, over the 1000-word load limit" >&2; exit 1; }
done
