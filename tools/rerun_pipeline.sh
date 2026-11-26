#!/usr/bin/env bash
# The whole experiment: train the player and both directors, evaluate, analyze.
# Env: PLAYER_STEPS, DIRECTOR_STEPS, PROCESSES, EPISODES, SKIP_PLAYER=1 (keep data/models player).
set -euo pipefail

cd "$(dirname "$0")/.."
PLAYER_STEPS="${PLAYER_STEPS:-4000000}"
DIRECTOR_STEPS="${DIRECTOR_STEPS:-600000}"
PROCESSES="${PROCESSES:-10}"
EPISODES="${EPISODES:-30}"
LOG="data/rerun.log"
mkdir -p data
: > "$LOG"

run() {
  echo "=== $(date '+%H:%M:%S') START: $* ===" | tee -a "$LOG"
  if mise exec -- uv run metal-water "$@" >>"$LOG" 2>&1; then
    echo "=== $(date '+%H:%M:%S') OK:    $* ===" | tee -a "$LOG"
  else
    echo "=== $(date '+%H:%M:%S') FAIL:  $* (exit $?) ===" | tee -a "$LOG"
    exit 1
  fi
}

if [[ -z "${SKIP_PLAYER:-}" ]]; then
  run train-player    --timesteps "$PLAYER_STEPS" --processes "$PROCESSES" -v
fi
run train-director  --objective safe_pressure --timesteps "$DIRECTOR_STEPS" --processes "$PROCESSES" -v
run train-director  --objective near_miss --timesteps "$DIRECTOR_STEPS" --processes "$PROCESSES" -v
for condition in baseline safe_pressure near_miss; do
  run evaluate --objective "$condition" --episodes "$EPISODES" --seed 100 --speedup 12 --force -v
done
run analyze -v

echo "=== $(date '+%H:%M:%S') PIPELINE COMPLETE ===" | tee -a "$LOG"
