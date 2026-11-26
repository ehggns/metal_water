"""Compare the baseline, safe_pressure and near_miss evaluation runs.

Reads only ``data/runs``. Each metric gets a 95% percentile-bootstrap interval
over episodes (not steps, which are correlated within an episode), and each
director gets its difference from the baseline with an interval.
"""

from __future__ import annotations

import json
import logging
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from scipy.stats import bootstrap

from metal_water.paths import REPORTS_DIR, RUNS_DIR

NEAR_MISS_HP = 0.15

QUIET_ENEMIES = 20
QUIET_AFTER_S = 20.0

STEP_SECONDS = 0.5

PLOT_PROXIES = [
    "extraction_rate",
    "hp_frac_mean",
    "hp_frac_std",
    "near_miss_rate",
    "jackpot_prob_mean",
]

CONDITION_ORDER = ["baseline", "safe_pressure", "near_miss"]

CI_METRICS = {
    "extraction_rate": ("won", "one"),
    "survival_s_mean": ("survival_s", "one"),
    "final_squad_mean": ("squad", "one"),
    "final_level_mean": ("level", "one"),
    "hp_frac_mean": ("hp_frac_sum", "steps"),
    "near_miss_rate": ("near_miss_sum", "steps"),
    "quiet_time": ("quiet_sum", "late_sum"),
    "jackpot_prob_mean": ("jackpot_prob_sum", "steps"),
    "reward_mean": ("reward_sum", "steps"),
}
CONFIDENCE = 0.95
BOOTSTRAP_SEED = 0

log = logging.getLogger("metal_water")


def build_report(*, verbose: bool) -> None:
    """Write comparison.csv, differences.csv and comparison.png to data/reports."""
    logging.basicConfig(level=logging.INFO if verbose else logging.WARNING, format="%(message)s")

    frame = _load_eval_runs()
    summary, episodes = _summarize(frame)
    differences = _differences(episodes)

    REPORTS_DIR.mkdir(parents=True, exist_ok=True)
    summary.to_csv(REPORTS_DIR / "comparison.csv")
    differences.to_csv(REPORTS_DIR / "differences.csv", index=False)
    _plot(summary, REPORTS_DIR / "comparison.png")

    log.info("wrote report to %s", REPORTS_DIR)
    print(summary.to_string())
    print(differences.to_string(index=False))


def _load_eval_runs() -> pd.DataFrame:
    """All evaluation rows, labeled with their objective and run."""
    frames: list[pd.DataFrame] = []
    for directory in sorted(RUNS_DIR.glob("director-*-eval-*")):
        csv = directory / "metrics.csv"
        if not csv.exists():
            continue
        manifest_path = directory / "manifest.json"
        objective = "unknown"
        if manifest_path.exists():
            objective = json.loads(manifest_path.read_text()).get("objective", "unknown")
        frame = pd.read_csv(csv)
        frame["objective"] = objective
        frame["run"] = directory.name
        frames.append(frame)

    if not frames:
        raise FileNotFoundError("no eval runs found; run `metal-water evaluate` first")
    return pd.concat(frames, ignore_index=True)


def _summarize(frame: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Per-objective means with intervals, and the per-episode table that they resample."""
    frame = frame.copy()
    near_miss = (frame["min_hp_frac"] < NEAR_MISS_HP) & (frame["dead"] == 0.0)
    frame["near_miss"] = near_miss.astype(float)
    late = frame["time"] >= QUIET_AFTER_S
    frame["late"] = late.astype(float)
    frame["quiet"] = (late & (frame["enemies"] < QUIET_ENEMIES)).astype(float)

    keys = ["objective", "run", "episode"]
    episodes = frame.groupby(keys).agg(
        steps=("step", "size"),
        won=("won", "max"),
        squad=("squad", "last"),
        level=("level", "last"),
        **{
            f"{col}_sum": (col, "sum")
            for col in ["hp_frac", "near_miss", "quiet", "late", "jackpot_prob", "reward"]
        },
    )
    episodes["survival_s"] = episodes["steps"] * STEP_SECONDS
    episodes["one"] = 1.0
    outcome = episodes.groupby(level="objective")

    grouped = frame.groupby("objective")
    summary = pd.DataFrame(
        {
            "episodes": outcome["won"].size(),
            "extraction_rate": outcome["won"].mean(),
            "survival_s_mean": outcome["survival_s"].mean(),
            "final_squad_mean": outcome["squad"].mean(),
            "final_level_mean": outcome["level"].mean(),
            "hp_frac_mean": grouped["hp_frac"].mean(),
            "hp_frac_std": grouped["hp_frac"].std(),
            "near_miss_rate": grouped["near_miss"].mean(),
            "quiet_time": grouped["quiet"].sum() / grouped["late"].sum(),
            "jackpot_prob_mean": grouped["jackpot_prob"].mean(),
            "xp_var_mean": grouped["xp_var"].mean(),
            "jackpots_per_step": grouped["jackpots"].mean(),
            "spawn_mult_mean": grouped["spawn_mult"].mean(),
            "spawn_rate_mean": grouped["spawn_rate"].mean(),
            "hp_mult_mean": grouped["hp_mult"].mean(),
            "speed_mult_mean": grouped["speed_mult"].mean(),
            "xp_size_mean": grouped["xp_size"].mean(),
            "enemies_mean": grouped["enemies"].mean(),
            "reward_mean": grouped["reward"].mean(),
        }
    )
    for objective, rows in outcome:
        for metric, columns in CI_METRICS.items():
            low, high = _ci([_pair(rows, columns)])
            summary.loc[objective, [f"{metric}_lo", f"{metric}_hi"]] = low, high
    order = [name for name in CONDITION_ORDER if name in summary.index]
    return summary.loc[order + [name for name in summary.index if name not in order]], episodes


def _differences(episodes: pd.DataFrame) -> pd.DataFrame:
    """Director minus baseline for each interval metric; ``clear`` marks an interval without 0."""
    by_objective = dict(tuple(episodes.groupby(level="objective")))
    if "baseline" not in by_objective:
        return pd.DataFrame()
    base = by_objective["baseline"]
    rows = []
    for objective in [name for name in CONDITION_ORDER if name != "baseline"]:
        if objective not in by_objective:
            continue
        for metric, columns in CI_METRICS.items():
            if metric == "reward_mean" and objective != "safe_pressure":
                continue
            director, baseline = _pair(by_objective[objective], columns), _pair(base, columns)
            diff = _weighted(*director) - _weighted(*baseline)
            low, high = _ci([director, baseline])
            rows.append(
                {
                    "director": objective,
                    "metric": metric,
                    "difference": diff,
                    "ci_lo": low,
                    "ci_hi": high,
                    "clear": bool(low > 0 or high < 0),
                }
            )
    return pd.DataFrame(rows)


def _pair(rows: pd.DataFrame, columns: tuple[str, str]) -> tuple[np.ndarray, np.ndarray]:
    return rows[columns[0]].to_numpy(float), rows[columns[1]].to_numpy(float)


def _weighted(num: np.ndarray, den: np.ndarray) -> float:
    return float(num.sum() / den.sum())


def _ci(groups: list[tuple[np.ndarray, np.ndarray]]) -> tuple[float, float]:
    """95% percentile-bootstrap interval over episodes.

    One group: the interval of its weighted mean. Two groups: of group 0 minus group 1,
    each resampled on its own. Percentile, not BCa: BCa fails on constant samples.
    """
    if any(len(num) < 2 for num, _ in groups):
        return float("nan"), float("nan")

    def statistic(*indices: np.ndarray, axis: int = -1) -> np.ndarray:
        means = [
            num[index.astype(int)].sum(axis=axis) / den[index.astype(int)].sum(axis=axis)
            for (num, den), index in zip(groups, indices, strict=True)
        ]
        return means[0] - means[1] if len(means) == 2 else means[0]

    result = bootstrap(
        tuple(np.arange(len(num)) for num, _ in groups),
        statistic,
        vectorized=True,
        confidence_level=CONFIDENCE,
        method="percentile",
        rng=np.random.default_rng(BOOTSTRAP_SEED),
    )
    return float(result.confidence_interval.low), float(result.confidence_interval.high)


def _plot(summary: pd.DataFrame, path: Path) -> None:
    plt.switch_backend("Agg")
    available = [column for column in PLOT_PROXIES if column in summary.columns]
    values = summary[available].T
    errors = np.zeros((len(summary.index), 2, len(available)))
    for i, objective in enumerate(summary.index):
        for j, column in enumerate(available):
            if f"{column}_lo" in summary.columns:
                center = summary.loc[objective, column]
                errors[i, 0, j] = center - summary.loc[objective, f"{column}_lo"]
                errors[i, 1, j] = summary.loc[objective, f"{column}_hi"] - center
    axis = values.plot(kind="bar", figsize=(10, 5), yerr=errors, capsize=3)
    axis.set_title("Baseline vs. safe_pressure vs. near_miss director: structural proxies (95% CI)")
    axis.set_ylabel("value")
    axis.set_xlabel("proxy")
    plt.xticks(rotation=20, ha="right")
    plt.tight_layout()
    plt.savefig(path, dpi=120)
    plt.close()
