"""PPO training of the player agent and the directors."""

from __future__ import annotations

import logging
from collections.abc import Callable

import numpy as np
import torch
from stable_baselines3 import PPO
from stable_baselines3.common.callbacks import BaseCallback
from stable_baselines3.common.utils import set_random_seed

from metal_water.env import make_env
from metal_water.export import export_policy_to_json
from metal_water.paths import MODELS_DIR, ensure_dirs, run_dir

PLAYER_SCENE = "res://scenes/train_player.tscn"
DIRECTOR_SCENE = "res://scenes/train_director.tscn"

PLAYER_ACTION_REPEAT = 8
DIRECTOR_ACTION_REPEAT = 30

PLAYER_N_STEPS = 256
DIRECTOR_N_STEPS = 64
TARGET_KL = 0.02
BEST_MIN_EPISODES = 50

log = logging.getLogger("metal_water")


class _SaveBest(BaseCallback):
    """Save the model each time the rolling mean episode reward is a new best.

    Judged on SB3's buffer of the last 100 training episodes, after
    BEST_MIN_EPISODES episodes.
    """

    def __init__(self, path: str) -> None:
        super().__init__()
        self.path = path
        self.best = -np.inf

    def _on_step(self) -> bool:
        return True

    def _on_rollout_end(self) -> None:
        buffer = self.model.ep_info_buffer
        if buffer is None or len(buffer) < BEST_MIN_EPISODES:
            return
        mean = float(np.mean([info["r"] for info in buffer]))
        if mean > self.best:
            self.best = mean
            self.model.save(self.path)
            log.info("new best rolling reward %.3f at %d steps", mean, self.num_timesteps)


def _configure_logging(verbose: bool) -> None:
    logging.basicConfig(level=logging.INFO if verbose else logging.WARNING, format="%(message)s")


def _train_ppo(
    *,
    scene: str,
    run_id: str,
    model_name: str,
    timesteps: int,
    seed: int,
    speedup: int,
    show: bool,
    verbose: bool,
    action_repeat: int,
    n_steps: int,
    processes: int,
    extra_args: dict[str, str] | None = None,
    on_trained: Callable[[PPO], None] | None = None,
    resume: bool = False,
) -> None:
    """Train PPO on ``scene``, keep the best checkpoint and pass it to ``on_trained``.

    With ``resume``, training continues from the saved ``model_name`` for
    ``timesteps`` more steps. The Godot processes are always stopped.
    """
    _configure_logging(verbose)
    ensure_dirs()
    set_random_seed(seed)
    torch.set_num_threads(1)
    directory = run_dir(run_id)

    env, stop = make_env(
        scene,
        seed=seed,
        processes=processes,
        speedup=speedup,
        show=show,
        action_repeat=action_repeat,
        monitor_path=str(directory / "monitor.csv"),
        extra_args=extra_args,
    )
    path = str(MODELS_DIR / model_name)
    try:
        if resume:
            model = PPO.load(path, env=env, tensorboard_log=str(directory / "tb"))
        else:
            model = PPO(
                "MultiInputPolicy",
                env,
                n_steps=n_steps,
                batch_size=512,
                target_kl=TARGET_KL,
                ent_coef=1e-4,
                verbose=1 if verbose else 0,
                tensorboard_log=str(directory / "tb"),
            )
        log.info("training '%s' for %d steps (seed=%d)", run_id, timesteps, seed)
        best = _SaveBest(path)
        model.learn(
            total_timesteps=timesteps,
            tb_log_name=run_id,
            callback=best,
            reset_num_timesteps=not resume,
        )
        if best.best == -np.inf:
            model.save(path)
        else:
            model = PPO.load(path)
        if on_trained is not None:
            on_trained(model)
        log.info("saved '%s' (best rolling reward %.3f) to %s", model_name, best.best, MODELS_DIR)
    finally:
        env.close()
        stop()


def train_player_agent(
    *,
    timesteps: int,
    seed: int,
    speedup: int,
    show: bool,
    verbose: bool,
    processes: int,
    resume: bool = False,
) -> None:
    """Train the player agent and export ``player_policy.json`` for the frozen player."""
    _train_ppo(
        scene=PLAYER_SCENE,
        run_id=f"player-s{seed}",
        model_name="player_ppo",
        timesteps=timesteps,
        seed=seed,
        speedup=speedup,
        show=show,
        verbose=verbose,
        action_repeat=PLAYER_ACTION_REPEAT,
        n_steps=PLAYER_N_STEPS,
        processes=processes,
        on_trained=lambda model: export_policy_to_json(model, MODELS_DIR / "player_policy.json"),
        resume=resume,
    )


def train_director_agent(
    *,
    objective: str,
    timesteps: int,
    seed: int,
    speedup: int,
    show: bool,
    verbose: bool,
    processes: int,
) -> None:
    """Train the ``objective`` director and export its JSON policy for the human game."""
    _train_ppo(
        scene=DIRECTOR_SCENE,
        run_id=f"director-{objective}-s{seed}",
        model_name=f"director_{objective}_ppo",
        timesteps=timesteps,
        seed=seed,
        speedup=speedup,
        show=show,
        verbose=verbose,
        action_repeat=DIRECTOR_ACTION_REPEAT,
        n_steps=DIRECTOR_N_STEPS,
        processes=processes,
        extra_args={"objective": objective},
        on_trained=lambda model: export_policy_to_json(
            model, MODELS_DIR / f"director_{objective}_policy.json"
        ),
    )
