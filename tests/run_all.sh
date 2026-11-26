#!/usr/bin/env bash
# Run every Godot test headless. A test fails on a non-zero exit (124 = timeout) or an ERROR line.
# Usage: bash tests/run_all.sh [name_filter]
cd "$(dirname "$0")/.."
timeout 120 "$GODOT_BIN" --headless --path . --import >/dev/null 2>&1
failed=0
for script in scripts/*.gd tests/*.gd; do
  if timeout 60 "$GODOT_BIN" --headless --path . --check-only --script "res://$script" 2>&1 | grep -q "ERROR"; then
    echo "FAIL $script (does not parse)"
    failed=1
  fi
done
[[ $failed -eq 0 ]] || { echo "Parse errors: tests not run."; exit 1; }
for test in tests/*_test.gd; do
  [[ -n "${1:-}" && "$test" != *"$1"* ]] && continue
  output=$(timeout 300 "$GODOT_BIN" --headless --path . --script "res://$test" 2>&1)
  code=$?
  if [[ $code -ne 0 ]] || grep -q "ERROR" <<<"$output"; then
    echo "FAIL $test (exit $code)"
    grep -E "ERROR|FAIL" <<<"$output" | head -5 | sed 's/^/     /'
    failed=1
  else
    echo "ok   $test"
  fi
done
exit $failed
