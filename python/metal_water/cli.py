"""The ``metal-water`` command line: one subcommand per pipeline step."""

from __future__ import annotations

from enum import StrEnum
from pathlib import Path
from typing import Annotated

import typer

app = typer.Typer(
    add_completion=False,
    no_args_is_help=True,
    help="Metal Water: train the player agent and the two directors, evaluate, analyze.",
)


class Objective(StrEnum):
    """Director objective: selects the reward strategy inside Godot."""

    safe_pressure = "safe_pressure"
    near_miss = "near_miss"


class EvalCondition(StrEnum):
    """Evaluation condition: a trained director, or the authored game (baseline)."""

    safe_pressure = "safe_pressure"
    near_miss = "near_miss"
    baseline = "baseline"


@app.command("train-player")
def train_player(
    timesteps: Annotated[int, typer.Option(help="Total environment steps to train.")] = 1_000_000,
    seed: Annotated[int, typer.Option(help="RNG seed for reproducibility.")] = 1,
    speedup: Annotated[int, typer.Option(help="Physics speed-up factor for training.")] = 8,
    show: Annotated[bool, typer.Option(help="Render the Godot window while training.")] = False,
    processes: Annotated[
        int, typer.Option(help="Parallel Godot processes (each runs 8 arenas, one CPU core).")
    ] = 4,
    resume: Annotated[
        bool, typer.Option(help="Continue from the saved player model for --timesteps more steps.")
    ] = False,
    verbose: Annotated[bool, typer.Option("--verbose", "-v", help="Narrate progress.")] = False,
) -> None:
    """Phase 1: train the player agent with PPO and export its frozen policy."""
    from metal_water.training import train_player_agent

    train_player_agent(
        timesteps=timesteps,
        seed=seed,
        speedup=speedup,
        show=show,
        verbose=verbose,
        processes=processes,
        resume=resume,
    )


@app.command("train-director")
def train_director(
    objective: Annotated[
        Objective, typer.Option(help="Director objective.")
    ] = Objective.safe_pressure,
    timesteps: Annotated[int, typer.Option(help="Total environment steps to train.")] = 500_000,
    seed: Annotated[int, typer.Option(help="RNG seed for reproducibility.")] = 1,
    speedup: Annotated[int, typer.Option(help="Physics speed-up factor for training.")] = 8,
    show: Annotated[bool, typer.Option(help="Render the Godot window while training.")] = False,
    processes: Annotated[
        int, typer.Option(help="Parallel Godot processes (each runs 8 arenas, one CPU core).")
    ] = 4,
    verbose: Annotated[bool, typer.Option("--verbose", "-v", help="Narrate progress.")] = False,
) -> None:
    """Phase 2: train a difficulty director against the frozen player."""
    from metal_water.training import train_director_agent

    train_director_agent(
        objective=objective.value,
        timesteps=timesteps,
        seed=seed,
        speedup=speedup,
        show=show,
        verbose=verbose,
        processes=processes,
    )


@app.command("evaluate")
def evaluate(
    objective: Annotated[
        EvalCondition, typer.Option(help="Director to evaluate; baseline = no director.")
    ] = EvalCondition.safe_pressure,
    episodes: Annotated[int, typer.Option(help="Episodes to roll out and log.")] = 20,
    seed: Annotated[int, typer.Option(help="RNG seed for reproducibility.")] = 100,
    speedup: Annotated[int, typer.Option(help="Physics speed-up factor.")] = 4,
    show: Annotated[bool, typer.Option(help="Render the Godot window.")] = False,
    force: Annotated[
        bool, typer.Option("--force", help="Overwrite an existing run for this objective+seed.")
    ] = False,
    record: Annotated[
        Path | None,
        typer.Option(help="Write the run to this video file (.avi) instead of saving run data."),
    ] = None,
    verbose: Annotated[bool, typer.Option("--verbose", "-v", help="Narrate progress.")] = False,
) -> None:
    """Run a director deterministically and log one proxy row per step to data/runs."""
    from metal_water.evaluate import evaluate_director

    evaluate_director(
        objective=objective.value,
        episodes=episodes,
        seed=seed,
        speedup=speedup,
        show=show,
        force=force,
        record=record,
        verbose=verbose,
    )


@app.command("analyze")
def analyze(
    verbose: Annotated[bool, typer.Option("--verbose", "-v", help="Narrate progress.")] = False,
) -> None:
    """Compare the baseline and director runs and write tables and a plot to data/reports."""
    from metal_water.analysis import build_report

    build_report(verbose=verbose)


if __name__ == "__main__":
    app()
