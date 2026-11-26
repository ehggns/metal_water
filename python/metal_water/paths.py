"""Where the project, the Godot binary and the generated data are."""

from __future__ import annotations

import os
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[2]

DATA_DIR = PROJECT_ROOT / "data"
RUNS_DIR = DATA_DIR / "runs"
MODELS_DIR = DATA_DIR / "models"
REPORTS_DIR = DATA_DIR / "reports"


def godot_bin() -> Path:
    """The Godot binary: ``$GODOT_BIN``, or the 4.6.3 binary next to the project."""
    env = os.environ.get("GODOT_BIN")
    if env:
        return Path(env)
    return PROJECT_ROOT.parent / "Godot_v4.6.3-stable_linux.x86_64"


def godot_port() -> int:
    """The first Sync port: ``$METAL_WATER_PORT``, or 11008."""
    return int(os.environ.get("METAL_WATER_PORT", "11008"))


def run_dir(run_id: str) -> Path:
    """The directory of run ``run_id``, created when missing."""
    directory = RUNS_DIR / run_id
    directory.mkdir(parents=True, exist_ok=True)
    return directory


def ensure_dirs() -> None:
    """Create the runs, models and reports directories when missing."""
    for directory in (RUNS_DIR, MODELS_DIR, REPORTS_DIR):
        directory.mkdir(parents=True, exist_ok=True)
