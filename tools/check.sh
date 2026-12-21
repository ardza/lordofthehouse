#!/usr/bin/env bash
# Full headless check: import, parse every script, run smoke test.
# Usage: tools/check.sh   (needs `godot` 4.8 on PATH)
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --headless --import --path . >/tmp/lotH_import.log 2>&1
out=$("$GODOT" --headless --path . -s res://tools/smoke_test.gd 2>&1)
echo "$out" | grep -vE '^\s*$|ALSA|audio driver|AudioDriver|dummy driver|at: (init_output_device|initialize)' 
if echo "$out" | grep -qE 'SCRIPT ERROR|Parse Error|Compile Error|SMOKE TEST FAILED'; then
  echo "CHECK: FAILED"; exit 1
fi
echo "$out" | grep -q 'SMOKE TEST PASSED' || { echo "CHECK: FAILED (no pass line)"; exit 1; }
echo "CHECK: OK"
