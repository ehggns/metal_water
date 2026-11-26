#!/usr/bin/env bash
# Seeded replay: 3 baseline episodes (seed 900) of the frozen player must match
# tests/replay_reference.csv byte for byte. Usage: bash tests/replay.sh [--record]
set -euo pipefail
cd "$(dirname "$0")/.."
REFERENCE=tests/replay_reference.csv
POLICY=data/models/player_policy.json
RUN=data/runs/director-baseline-eval-s900

policy_sha=$(sha256sum "$POLICY" | cut -d' ' -f1)
if [[ "${1:-}" != "--record" && "$policy_sha" != "$(cat "$REFERENCE.policy-sha256")" ]]; then
  echo "replay: $POLICY is not the player the reference was recorded with."
  echo "replay: restore it with `git checkout data/models` or run with --record."
  exit 1
fi

timeout 120 "$GODOT_BIN" --headless --path . --import >/dev/null 2>&1 || true
trap 'rm -rf "$RUN"' EXIT
uv run metal-water evaluate --objective baseline --episodes 3 --seed 900 --speedup 12 --force >/dev/null 2>&1

if [[ "${1:-}" == "--record" ]]; then
  cp "$RUN/metrics.csv" "$REFERENCE"
  echo "$policy_sha" > "$REFERENCE.policy-sha256"
  echo "replay: recorded $(($(wc -l < "$REFERENCE") - 1)) rows"
elif cmp -s "$RUN/metrics.csv" "$REFERENCE"; then
  echo "replay: identical ($(($(wc -l < "$REFERENCE") - 1)) rows)"
else
  echo "replay: DIFFERENT from the reference. First differing lines:"
  diff "$REFERENCE" "$RUN/metrics.csv" | head -6 || true
  exit 1
fi
