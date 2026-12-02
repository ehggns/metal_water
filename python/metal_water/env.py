"""Godot environments for Stable-Baselines3.

Starts headless Godot processes on consecutive ports and connects godot-rl's
``StableBaselinesGodotEnv`` to them. Each process runs on one CPU core.
"""

from __future__ import annotations

import os
import subprocess
from collections.abc import Callable, Sequence
from functools import partial

from godot_rl.core.godot_env import GodotEnv
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv
from stable_baselines3.common.vec_env import VecEnv, VecMonitor

from metal_water.paths import PROJECT_ROOT, godot_bin

DEFAULT_PORT = int(os.environ.get("METAL_WATER_PORT", "11008"))


def launch_godot(
    scene: str,
    *,
    port: int,
    seed: int,
    speedup: int,
    show: bool,
    action_repeat: int = 8,
    extra_args: dict[str, str] | None = None,
    movie: str | None = None,
) -> subprocess.Popen:
    """Start the Godot binary on ``scene`` with the training flags.

    Args:
        scene: ``res://`` path of the scene.
        port: TCP port of the scene's Sync node.
        seed: environment seed (``--env_seed``).
        speedup: physics speed-up factor.
        show: open a window; otherwise run headless without rendering.
        action_repeat: physics frames each action is held.
        extra_args: more ``--key=value`` flags for the scene's agents.
        movie: write every rendered frame to this file (Godot Movie Maker).

    Returns:
        The running Godot process.
    """
    cmd: list[str] = [
        str(godot_bin()),
        "--path",
        str(PROJECT_ROOT),
        scene,
        f"--port={port}",
        f"--env_seed={seed}",
        f"--speedup={speedup}",
        f"--action_repeat={action_repeat}",
    ]
    if not show:
        cmd += ["--headless", "--disable-render-loop"]
    if movie:
        cmd += ["--write-movie", movie]
    for key, value in (extra_args or {}).items():
        cmd.append(f"--{key}={value}")
    return subprocess.Popen(cmd)


class _ParallelGodotEnv(StableBaselinesGodotEnv):
    """``StableBaselinesGodotEnv`` over Godot processes that this module starts.

    Sync connects once, about 1 s after start, so each process starts just before
    its port listens. Sets the same fields as godot-rl 0.8.2's constructor.
    """

    def __init__(self, launch: Sequence[Callable[[], subprocess.Popen]], port: int) -> None:
        self.procs: list[subprocess.Popen] = []
        self.envs = []
        try:
            for index, start in enumerate(launch):
                self.procs.append(start())
                self.envs.append(
                    GodotEnv(env_path="debug", port=port + index, convert_action_space=True)
                )
        except Exception:
            self.kill()
            raise
        self.n_parallel = len(self.envs)
        self._check_valid_action_space()
        self.results = None

    def kill(self) -> None:
        """Terminate every Godot process and wait for it to exit."""
        for proc in self.procs:
            proc.terminate()
        for proc in self.procs:
            proc.wait()


def make_env(
    scene: str,
    *,
    port: int = DEFAULT_PORT,
    seed: int = 0,
    speedup: int = 8,
    show: bool = False,
    action_repeat: int = 8,
    processes: int = 1,
    monitor_path: str | None = None,
    extra_args: dict[str, str] | None = None,
    movie: str | None = None,
) -> tuple[VecEnv, Callable[[], None]]:
    """Start ``processes`` Godot instances and return ``(env, stop)``.

    Process ``i`` uses port ``port + i`` and seed ``seed + i``. The caller calls
    ``env.close()`` and then ``stop()``.
    """
    launch = [
        partial(
            launch_godot,
            scene,
            port=port + index,
            seed=seed + index,
            speedup=speedup,
            show=show,
            action_repeat=action_repeat,
            extra_args=extra_args,
            movie=movie,
        )
        for index in range(processes)
    ]
    parallel = _ParallelGodotEnv(launch, port)
    env: VecEnv = VecMonitor(parallel, filename=monitor_path)
    return env, parallel.kill
