"""Export a trained policy's actor network to JSON for the in-engine ``MLPPolicy``."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import torch
from stable_baselines3 import PPO


def export_policy_to_json(model: PPO, out_path: Path) -> None:
    """Write the actor network (hidden layers and action-mean head) to ``out_path``.

    Each layer is ``{"w": [out][in], "b": [out], "act": "tanh|relu|linear"}``. The
    value network and the log-std are left out: the frozen player is deterministic.
    """
    modules = list(model.policy.mlp_extractor.policy_net) + [model.policy.action_net]

    layers: list[dict[str, Any]] = []
    for module in modules:
        if isinstance(module, torch.nn.Linear):
            layers.append(
                {
                    "w": module.weight.detach().cpu().numpy().tolist(),
                    "b": module.bias.detach().cpu().numpy().tolist(),
                    "act": "linear",
                }
            )
        elif isinstance(module, torch.nn.Tanh):
            layers[-1]["act"] = "tanh"
        elif isinstance(module, torch.nn.ReLU):
            layers[-1]["act"] = "relu"

    payload = {
        "format": "metal-water-mlp-v1",
        "input_size": len(layers[0]["w"][0]),
        "output_size": len(layers[-1]["b"]),
        "layers": layers,
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload))
