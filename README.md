# Metal Water

**Metal Water: Game Feel Emergente em Bullet Heavens: Diretor Adaptativo Avaliado por Agente de RL**

Metal Water is a top-down survival game ("bullet heaven") in Godot 4.6.3 and GDScript. A
reinforcement-learning (RL) **director** changes six difficulty values during a run. There are
two directors. They use the same code and different reward functions:

| Director | Reward target |
|---|---|
| `safe_pressure` | Player HP between 40% and 80% while many enemies are active. |
| `near_miss` | Player HP below 15% without death, and random large XP drops (jackpots). |

A PPO **player agent** plays the game. After training, its policy is frozen. The directors
train and are evaluated against this frozen player. The **baseline** is the game without a
director.

---

## Quick start

You need the Godot 4.6.3 binary and [`mise`](https://mise.jdx.dev).

```bash
cp .env.example .env                   # set GODOT_BIN to the Godot binary
mise install                           # install Python 3.12 and uv
mise run sync                          # create the Python environment

mise run start                         # play (WASD/arrows, auto-fire, R to restart)
mise run start-director safe_pressure  # play with a trained director (or: near_miss)
mise run demo safe_pressure            # show the player agent against a director
```

The trained models are in `data/models/`.

---

## Contents

1. [Game rules](#1-game-rules)
2. [Architecture](#2-architecture)
3. [RL system](#3-rl-system)
4. [Operation](#4-operation)
5. [Tests](#5-tests)
6. [Extension points](#6-extension-points)
7. [Layout and data](#7-layout-and-data)

---

## 1. Game rules

A run is five minutes long.

**Controls:** WASD or arrows move the leader. Weapons fire automatically. In the level-up
menu, WASD or arrows select and Space or Enter confirm. The mouse also operates the menu. **R**
restarts after the run ends.

**Squad:**

- The Assault leader starts alone. Three specialists wait at fixed SOS positions: Sniper east,
  Engineer north, Medic south.
- To rescue a specialist, the leader stops near it for 0.6 s. Movement or distance resets the
  rescue. The squad has a maximum of three members.
- Rescued specialists move in a fixed triangle with the leader. One outer collision circle
  keeps enemies out of the squad.
- The squad has one shared HP pool (80 at the start). Only a rescued Medic heals: 12 HP every
  6 s.
- Weapons:
  - Assault: a three-bullet burst in the movement direction, 14 to 20 damage per bullet.
  - Sniper: a slow piercing shot at the nearest enemy.
  - Engineer: a seven-pellet cone.
  - Medic: a low-damage handgun.

**Enemies:** Scrappers chase. Rifles keep a distance and shoot. Shields are slow contact
enemies. Brutes are slow and have high HP. Enemies do not overlap each other or the squad. A
maximum of 256 enemies are active. The game removes enemies at more than 1600 px from the
leader.

| Time | Change |
|---|---|
| 0:00 | Scrappers only, tier 1 |
| 0:30 | Rifles start |
| 1:00 | 75% tier 1, 25% tier 2 |
| 1:15 | Shields start |
| 2:30 | Brutes start |
| 3:00 | 55% tier 1, 30% tier 2, 15% tier 3 |
| 5:00 | Extraction (victory) |

The base spawn rate increases from 0.8 to 1.8 enemies per second. Each rescue increases the
spawn rate. Tiers 2 and 3 (violet and crimson) have more speed, damage and HP.

**XP and upgrades:**

| Tier | Drop chance | Canister |
|---|---|---|
| 1 | 65% | blue 100% |
| 2 | 75% | blue 70%, silver 30% |
| 3 | 85% | blue 40%, silver 40%, gold 20% |

- Blue, silver and gold canisters give 1, 3 and 6 XP. The value is multiplied by
  `2^(1 + 2·t/300)` at the kill: 2× at the start, 8× at extraction.
- Levels cost 5, 6, 7… XP. Each level opens a paused menu with a maximum of three upgrades.
- Squad upgrades (six ranks): maximum HP, speed, pickup radius, XP gain, armor, luck.
- Weapon upgrades (nine ranks), only for rescued roles: damage, cooldown, range and the
  mechanics of each role. The Medic healing is a separate upgrade.
- One menu slot has a 75% chance to show an upgrade that the player has.

**End of a run:** five minutes alive gives `MISSION COMPLETE`. Zero HP gives
`MISSION FAILED`.

---

## 2. Architecture

### 2.1 Principles

1. **One set of rules.** The human game, the training and the evaluation use the same
   simulation code. Only the driver of the arena changes (§2.6).
2. **One job for each file.** The file name identifies the rule.
3. **Simulation and presentation are separate.** The simulation changes the state in fixed
   steps. The presentation (sprites, effects, floor, HUD) only reads the state.
4. **Deterministic.** One seeded random generator, in a fixed order. The same seed gives the
   same run (§2.7).
5. **No unnecessary layers.** Parts are helper objects, not nodes. Rules without state are
   static functions.

### 2.2 Overview

```
Game (game.gd)                 human session: camera, director, logging, timer, restart
 ├─ Hud (hud.gd)               screen: labels, SOS pointers, level-up menu    [view]
 └─ Arena (arena.gd)           run state, mode, step order, agent queries
     ├─ Player, Enemy, Squadmate, Projectile, XPOrb   entities (nodes)
     ├─ Spawner (spawner.gd)   pacing, enemy roles/tiers, XP drops, 6 levers  [rules]
     ├─ arena.squad    Squad   rescue, following, healing, shared HP          [rules]
     ├─ arena.combat   Combat  firing, bullets, hits, contact, kills, drops   [rules]
     ├─ Crowd (static)         enemy separation                               [rules]
     ├─ Upgrades (static)      upgrade list, offer, apply                     [rules]
     ├─ arena.effects  Effects flashes, hits, damage numbers, death anim.    [view]
     └─ WorldView (static)     floor and props                                [view]
Agents (godot_rl_agents AIController2D)
 ├─ PlayerAgent (player_agent.gd)     observation, action, reward of the player
 ├─ DirectorAgent (director_agent.gd) observation, 6 levers, objective reward
 │   └─ SafePressureObjective / NearMissObjective (DirectorObjective strategy)
 └─ MLPPolicy (mlp_policy.gd)         runs an exported policy in Godot
Python (python/metal_water)                  PPO training, evaluation, analysis (metal-water CLI)
```

### 2.3 Physics tick

All rules run in `_physics_process` at 60 Hz. All rates are multiplied by `delta`. One
`Arena._simulate(delta)` tick has this order:

1. Stop if the level-up menu is open.
2. Increase `run_time`. Move the leader (`Player.tick_movement`).
3. `squad.update`: move the followers; advance the rescues.
4. `spawner.update_rate`: the spawn curve and the squad bonus.
5. Remove distant enemies. Spawn new enemies (`spawner.tick`, `spawner.create_enemy`).
6. Move the enemies (`Enemy.tick`). Separate them (`Crowd.separate`).
7. Fire: rifles (`combat.fire_enemy`), the leader (`combat.fire_player`), the specialists
   (`combat.fire_squadmate`). Heal (`squad.heal`).
8. `combat.resolve_projectiles`: move the bullets and apply hits. Kills drop canisters.
9. `combat.resolve_contact`: contact enemies damage the shared HP.
10. Move and collect canisters. Add the pending levels.
11. End the episode at death, extraction (`RUN_DURATION`) or the step limit. Otherwise, show
    the pending upgrades. Agents select a random upgrade immediately.

This order is part of the rules. A change of the order changes the rules.

### 2.4 Parts

| Part | File | Job | Main API |
|---|---|---|---|
| Arena | `arena.gd` | Run state, mode, step order, upgrade sequence, queries | `reset_episode`, `choose_upgrade`, `nearest_*`, `proxy_snapshot`, `rng` |
| Spawner | `spawner.gd` | Spawns, timing, drops; the 6 director levers | `update_rate`, `tick`, `create_enemy`, `pick_kind`, `pick_tier`, `roll_drop`, `reset` |
| Squad | `squad.gd` | SOS specialists, rescue, following, healing, shared HP | `size`, `following`, `nearest_waiting`, `update`, `heal`, `damage` |
| Combat | `combat.gd` | Firing, swept hits on a grid, contact damage, kills, drops | `fire_*`, `resolve_projectiles`, `resolve_contact`, `kill`, `enemy_death` |
| Crowd | `crowd.gd` | No overlap between enemies, or between enemies and the squad | `separate` |
| Upgrades | `upgrades.gd` | Upgrade list, offer, apply | `available`, `offer`, `apply`, `rank_damage` |
| Effects | `effects.gd` | Muzzle flashes, hit sparks, damage numbers, death animation | `muzzle`, `hit`, `damage_number`, `enemy_death`, `enabled` |
| WorldView | `world_view.gd` | Floor and props from a hash of (cell, seed) | `draw`, `props_in`, `chunk_of` |
| Hud | `hud.gd` | Human screen and level-up menu input | `refresh`, `update_sos_pointers`, `refresh_upgrade_menu` |
| Game | `game.gd` | Human session: camera, director, logging, timer, restart | none |
| EvalView | `eval_view.gd` | Evaluation window: camera, overlay with director and levers | none |

- `Squad`, `Combat` and `Effects` have state. They are `RefCounted` objects that
  `Arena._ready` creates.
- `Crowd`, `Upgrades` and `WorldView` have no state. They are static functions.
- No part is a node. The scene tree is the same in all modes.
- Rule constants are in the file of the rule. There are no separate configuration files.

### 2.5 Rules and presentation

- An entity keeps its sprite and `_draw` in its node. The drawing code only reads the state.
  The rule code does not read view data (sprite frames, tweens, colors).
- The XP drop is a rule. The rule calculates the position and the time of the canister.
  `Effects.enemy_death` plays the animation at that position.
- `arena.effects.enabled = false` disables the effects. The seeded replay (§5) does not
  change.

### 2.6 Modes

`Arena.mode` selects the driver of the arena:

| Mode | Scene | Driver | After the run |
|---|---|---|---|
| `HUMAN` | `game.tscn` | Keyboard | Waits for **R** |
| `PLAYER_TRAINING` | `train_player.tscn` (8 arenas) | Python controls `PlayerAgent` | Resets |
| `DIRECTOR` | `director_arena.tscn` (in `train_director.tscn` and `eval_director.tscn`) | Python controls `DirectorAgent`; the frozen player plays | Resets |

`Arena.proxy_snapshot()` gives one row of measurements (HP, damage, kills, lever values and
more). The evaluation and the human game write these rows to `metrics.csv`.

### 2.7 Determinism

- **One random source.** `Arena.rng` uses the arena seed and `--env_seed`. All rules use it,
  in the order of §2.3. A code change must keep the order of the draws.
- **No physics engine.** A collision is a distance check (`distance_squared_to`). Bullets use
  swept checks (`Projectile.hit_fraction`). A fast bullet cannot pass through an enemy
  between two ticks.
- **`queue_free()` is not immediate.** A killed node stays in `get_children()` until the end
  of the frame. Loops skip nodes where `is_queued_for_deletion()` is true. This prevents two
  hits or two drops from one dead enemy.

---

## 3. RL system

### 3.1 Bridge

[godot_rl_agents](https://github.com/edbeeching/godot_rl_agents) (in `addons/`) connects
Godot to Python over a local socket.

- An `AIController2D` node defines the agent: `get_obs()`, `get_action_space()`,
  `set_action(action)`, `get_reward()` and a `done` flag.
- A `Sync` node sends the observations to Python and applies the actions at each step.
- Python ([Stable-Baselines3](https://stable-baselines3.readthedocs.io) PPO) calculates the
  actions. Godot runs the simulation.
- Training uses 80 parallel arenas: 10 headless Godot processes × 8 arenas, one CPU core for
  each process.

### 3.2 Phase 1: player agent (`player_agent.gd`)

- **Observation (56 values):** HP, level, squad size, time, the 8 nearest enemies, the 4
  nearest hostile bullets, the nearest XP canister and the nearest SOS specialist. Positions
  are relative to the leader.
- **Action:** a move direction and a separate **stop** value. A rescue needs a 0.6 s stop.
  PPO action noise prevents short stops, so the stop value is separate.
- **Reward:** +0.01 per step alive, +0.1 per XP, +0.1 per kill, −0.02 per HP lost, +5 per
  rescue, +5 for extraction, −1 for death. Small rewards for movement toward the nearest SOS
  position and canister.
- **Curriculum:** in training, 50% of the episodes start at a random point between the start
  and an SOS position (`Arena.CURRICULUM_P`). The evaluation always uses the normal start.
- **Upgrades:** the agent selects a random upgrade.
- Training: 4M steps. Then the policy is frozen.

### 3.3 Phase 2: director (`director_agent.gd`)

Every 0.5 s, the director reads 13 values (HP, recent damage and kills, enemy count, time,
squad, level and the current levers) and sets the six levers:

| Lever | Range | Default |
|---|---|---|
| Spawn multiplier | 0.25× to 3.0× | 1.0× |
| Enemy HP multiplier | 0.5× to 2.5× | 1.0× |
| Enemy speed multiplier | 0.6× to 1.5× | 1.0× |
| XP drop size | 0.5× to 2.0× | 1.0× |
| XP drop variance | 0 to 1 | 0 |
| Jackpot probability (5× XP drop) | 0 to 0.35 | 0 |

Each lever multiplies the authored value. The default values give the baseline.
`DirectorAgent.observe` and `DirectorAgent.apply` are static. The human game uses the same
observation and lever mapping as the training. Training: 600k steps for each director.

### 3.4 Rewards (strategy object)

`director_objective.gd` defines the interface. `safe_pressure_objective.gd` and
`near_miss_objective.gd` implement it. Python sends `--objective safe_pressure|near_miss` to
Godot.

- **`safe_pressure`:** `safe(HP) × pressure`, −5 for death.
  - `safe` is 1.0 for HP from 40% to 80%. It decreases to 0 at 15% HP and at full HP.
  - `pressure` is the number of active enemies divided by 60, maximum 1.0.
  - An empty arena gives 0. Low HP gives 0. Both terms are necessary.
- **`near_miss`:** +0.01 per interval, +2.0 for a near miss (HP below 15% and alive), +0.3 per
  jackpot, −3 for death.

### 3.5 Frozen player in Godot

During Phase 2, the player policy runs in Godot. The addon uses ONNX for this, but ONNX needs
the .NET build of Godot. `export.py` writes the policy network to JSON. `mlp_policy.gd` runs
it in GDScript (matrix products and `tanh`). The output is equal to the PyTorch output. The
frozen player decides every 8 frames, as in training.

### 3.6 Data flow

```
TRAINING (Phase 1 or 2)
  Python (SB3 PPO)  ◄── sockets ──►  Godot (10 headless processes × 8 arenas)
     └── data/models/<name>_ppo.zip and <name>_policy.json

EVALUATION
  Python runs a director (or none: baseline) ── socket ──► Godot (frozen player)
     └── one row per step → data/runs/<id>/metrics.csv (+ manifest.json)

ANALYSIS
  Python reads the CSVs → data/reports/comparison.csv, differences.csv, comparison.png
```

The analysis gives each measurement a 95% bootstrap interval (`scipy.stats.bootstrap`). It
resamples episodes, not steps, because the steps of one episode are not independent. It also
gives the difference between each director and the baseline. **Quiet time** is the fraction of
time after 20 s with fewer than 20 active enemies.

| Module (`python/metal_water/`) | Job |
|---|---|
| `cli.py` | The `metal-water` command: `train-player`, `train-director`, `evaluate`, `analyze` |
| `env.py` | Starts N headless Godot processes and connects SB3 to them |
| `training.py` | PPO (target KL, best checkpoint, `--resume`), then the JSON export |
| `export.py` | Policy network to JSON for `MLPPolicy` |
| `evaluate.py` | Deterministic runs of the baseline or a director to `metrics.csv` |
| `analysis.py` | Comparison tables, bootstrap intervals and a plot |
| `paths.py` | Locations of data, models and runs |

---

## 4. Operation

### Setup

- The Godot 4.6.3 binary. Set its path in `GODOT_BIN` (see `.env.example`).
- [`mise`](https://mise.jdx.dev). It installs Python 3.12 and `uv`.

```bash
cp .env.example .env
mise install
mise run sync
```

### Play

```bash
mise run start                         # the game without a director
mise run start-debug                   # with the debug HUD
mise run start-director safe_pressure  # with a director (or near_miss); the HUD shows the levers
```

Each run writes `metrics.csv` (evaluation format) and a `self_report.json` template to
`data/runs/human-<director>-<id>/`. If a director model is missing, the game logs an error and
plays without a director.

### Play on Windows

To play, Windows needs only Godot 4.6.3. It does not need Python or `mise`. The controls are
in section 1.

**With the start files:**

1. Download the standard version of Godot 4.6.3 for Windows (not the .NET version) and unpack
   it.
2. Put `Godot_v4.6.3-stable_win64.exe` in the folder that contains the project folder. If
   Godot is in a different place, set `GODOT_BIN` to its full path.
3. Double-click a file in `windows/`: `baseline.bat`, `safe_pressure.bat` or `near_miss.bat`.
   The two director files show the debug HUD with the lever values.

- The first start is slow, because Godot imports the art.
- Windows can show a warning for a downloaded script file. Select "More info", then "Run
  anyway".

**With WSL2:** use the Linux version of Godot. Copy Godot and the project to the Linux home
folder. Then start the game:

```bash
chmod +x ~/Godot_v4.6.3-stable_linux.x86_64
cd ~/metal_water
~/Godot_v4.6.3-stable_linux.x86_64 --path . res://scenes/game.tscn -- --director=near_miss --debug-hud
```

Without the text after `game.tscn`, the game runs without a director.

### Train, evaluate, analyze

`tools/rerun_pipeline.sh` runs all steps in sequence and logs to `data/rerun.log`:

```bash
bash tools/rerun_pipeline.sh                 # player, both directors, evaluation, analysis
SKIP_PLAYER=1 bash tools/rerun_pipeline.sh   # keep the player in data/models
PROCESSES=6 bash tools/rerun_pipeline.sh     # fewer Godot processes
```

Time on a CPU with 6 cores and 12 threads, with 10 processes: player 1.5 h, each director
1.4 h, evaluation 25 min. Each step separately:

```bash
mise run train-player -- --timesteps 4000000 --processes 10 -v
mise run train-player -- --resume --timesteps 1000000 --processes 10 -v
mise run train-director -- --objective safe_pressure --timesteps 600000 --processes 10 -v
mise run train-director -- --objective near_miss --timesteps 600000 --processes 10 -v
mise run evaluate -- --objective baseline --episodes 30 --seed 100 --force
mise run evaluate -- --objective safe_pressure --episodes 30 --seed 100 --force
mise run evaluate -- --objective near_miss --episodes 30 --seed 100 --force
mise run analyze
```

Training overwrites the models in `data/models/`. `--help` shows the options of each command:
`--speedup N`, `--show`, `--seed N`, `-v`.

### Record a video

`--record FILE` shows the evaluation window and writes each frame to `FILE` with Godot's Movie
Maker. The camera follows the player, and an overlay shows the director, time, HP, squad and
the six levers. A recorded run saves no data in `data/runs/`. With the same seed, all runs
start the same way, so the videos can be shown side by side:

```bash
mise run evaluate -- --objective near_miss --episodes 1 --seed 100 --speedup 1 --record near_miss.avi
ffmpeg -i near_miss.avi -c:v libx264 -crf 20 near_miss.mp4   # the .avi file is large
```

---

## 5. Tests

```bash
mise run test             # all Godot tests (mise run test -- squad runs a subset)
mise run replay           # seeded replay: the rules did not change
mise run check            # Python: ruff lint, format check, ty type check
```

- `mise run test` imports the project, parses all scripts in `scripts/` and `tests/`, and runs
  each `tests/*_test.gd` headless with a 300 s limit. A test fails on an error exit code or an
  `ERROR` line.
- `mise run replay` runs the frozen player for 3 baseline episodes (seed 900). It compares each
  row of `metrics.csv` with `tests/replay_reference.csv`, byte for byte. The reference stores
  the SHA-256 hash of its player. With a different player, the check stops.
- After an intentional rule change, the replay must fail. Examine the difference. Then record
  a new reference with `mise run replay -- --record` in the same commit.

---

## 6. Extension points

- **Enemy role:** add it to `Enemy.Kind` and `Enemy.ARCHETYPES`. Add a death sheet in
  `Effects.DEATH_TEXTURES`. Schedule it in `Spawner.pick_kind`.
- **Upgrade:** add an entry in `Upgrades.available`. If necessary, add a case in
  `Upgrades.apply`.
- **Director lever:** add a property and a row in `Spawner.LEVERS` (property, range, default,
  log name). The action mapping, the observation, the logs and the reset use this table.
  Retrain the directors.
- **Director objective:** add a `DirectorObjective` subclass, its name in
  `DirectorAgent.OBJECTIVES` and in the Python `Objective` enum.

---

## 7. Layout and data

```
metal_water/
├── project.godot                 # Godot project (input map, settings)
├── addons/godot_rl_agents/       # RL bridge (AIController2D, Sync)
├── assets/                       # sprites, effects and environment art
├── scenes/
│   ├── game.tscn                 #   human game (camera, HUD, one arena)
│   ├── arena.tscn                #   one game instance, used in all modes
│   ├── train_player.tscn         #   8 arenas + Sync: player training
│   ├── director_arena.tscn       #   one arena with the frozen player and a director
│   ├── train_director.tscn       #   8 director arenas + Sync: director training
│   └── eval_director.tscn        #   1 director arena + camera and overlay: evaluation and video
├── scripts/                      # game code, one job for each file (§2.4)
├── tests/                        # Godot tests and the seeded replay
├── tools/rerun_pipeline.sh       # all pipeline steps
├── windows/                      # start files for the human game on Windows
├── python/metal_water/                  # the metal-water command (§3.6)
├── mise.toml, pyproject.toml, uv.lock
└── data/
    ├── models/                   # trained player and directors (in git)
    ├── runs/                     # evaluation, training and human runs (generated)
    └── reports/                  # analysis output (generated)
```

- `data/models/`: `player_policy.json` (frozen player),
  `director_{safe_pressure,near_miss}_policy.json` (used by the game), and the `*_ppo.zip`
  checkpoints (used by Python).
- `data/runs/<id>/`: `metrics.csv` (one row per step) and `manifest.json` (configuration and
  tool versions). Training runs also have `monitor.csv` (one row per episode) and TensorBoard
  logs.
- `data/reports/`: `comparison.csv`, `differences.csv`, `comparison.png`.

**Reading order:** `scripts/arena.gd` (step order), `scripts/player_agent.gd` and
`scripts/director_agent.gd` (RL interface), then `scripts/safe_pressure_objective.gd` and
`scripts/near_miss_objective.gd` (the only difference between the two directors).
