"""Deterministic evaluation runs that write one proxy row per step to disk."""

from __future__ import annotations

import json
import logging
import time
from importlib.metadata import PackageNotFoundError, version
from pathlib import Path
from typing import Any, cast

import numpy as np
import pandas as pd
from stable_baselines3 import PPO

from metal_water.env import make_env
from metal_water.paths import MODELS_DIR, RUNS_DIR, ensure_dirs, run_dir
from metal_water.training import DIRECTOR_ACTION_REPEAT

EVAL_SCENE = "res://scenes/eval_director.tscn"

log = logging.getLogger("metal_water")


def evaluate_director(
    *,
    objective: str,
    episodes: int,
    seed: int,
    speedup: int,
    show: bool,
    verbose: bool,
    force: bool = False,
    record: Path | None = None,
) -> None:
    """Run a director for ``episodes`` episodes and write metrics.csv and manifest.json.

    The run goes to ``data/runs/director-<objective>-eval-s<seed>/``. ``objective="baseline"``
    loads no model, so Godot keeps the default levers (the authored game). With
    ``record``, Godot writes the run to that video file and no run data is saved.

    Raises:
        FileExistsError: the run directory has data and ``force`` is False.
        FileNotFoundError: the director model is missing.
    """
    logging.basicConfig(level=logging.INFO if verbose else logging.WARNING, format="%(message)s")
    ensure_dirs()

    run_id = f"director-{objective}-eval-s{seed}"
    existing = RUNS_DIR / run_id
    if record is None and not force and existing.exists() and any(existing.iterdir()):
        raise FileExistsError(f"{existing} already contains a run; pass --force to overwrite")

    model_path = MODELS_DIR / f"director_{objective}_ppo"
    model: PPO | None = None
    if objective != "baseline":
        if not model_path.with_suffix(".zip").exists():
            raise FileNotFoundError(f"no trained director at {model_path}.zip; train it first")
        model = PPO.load(str(model_path))

    env, stop = make_env(
        EVAL_SCENE,
        seed=seed,
        speedup=speedup,
        show=show or record is not None,
        action_repeat=DIRECTOR_ACTION_REPEAT,
        extra_args={"objective": objective},
        movie=str(record.resolve()) if record else None,
    )

    rows: list[dict[str, float]] = []
    try:
        obs = env.reset()
        episode = 0
        step = 0
        while episode < episodes:
            if model is None:
                action = np.zeros_like([env.action_space.sample()] * env.num_envs)
            else:
                action, _ = model.predict(cast(Any, obs), deterministic=True)
            obs, rewards, dones, infos = env.step(action)
            info = infos[0] or {}
            row: dict[str, float] = {
                "episode": float(episode),
                "step": float(step),
                "reward": float(rewards[0]),
            }
            row.update(
                {
                    key: float(value)
                    for key, value in info.items()
                    if isinstance(value, (int, float))
                }
            )
            rows.append(row)
            step += 1
            if bool(dones[0]):
                log.info("episode %d ended after %d steps", episode, step)
                episode += 1
                step = 0
    finally:
        env.close()
        stop()

    if record is not None:
        log.info("wrote the video to %s", record)
        return
    directory = run_dir(run_id)
    pd.DataFrame(rows).to_csv(directory / "metrics.csv", index=False)
    _write_manifest(
        directory,
        objective=objective,
        seed=seed,
        episodes=episodes,
        steps=len(rows),
        model=str(model_path) if model is not None else "none",
    )
    log.info("wrote %d rows to %s", len(rows), directory / "metrics.csv")


def _write_manifest(
    directory: Path,
    *,
    objective: str,
    seed: int,
    episodes: int,
    steps: int,
    model: str,
) -> None:
    """Write the run configuration and tool versions for reproducibility."""
    manifest = {
        "run_type": "director-eval",
        "objective": objective,
        "seed": seed,
        "episodes": episodes,
        "steps": steps,
        "model": model,
        "created_unix": time.time(),
        "versions": {pkg: _safe_version(pkg) for pkg in ("godot-rl", "stable-baselines3", "torch")},
    }
    (directory / "manifest.json").write_text(json.dumps(manifest, indent=2))


def _safe_version(package: str) -> str:
    try:
        return version(package)
    except PackageNotFoundError:
        return "unknown"
