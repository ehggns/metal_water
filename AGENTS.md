Metal Water is a Godot 4.6 bullet heaven game with reinforcement-learning difficulty directors. The README is the map of the game rules, the design and the commands.

The human decides what this project must do and why: the goals, the game rules, the experiment and what is published. The agent is the long-term maintainer of the code and decides how the code does it: the structure, the names, the refactors and the tests. The spec is the request, the README, and the tests with the replay reference. If the spec is silent or conflicts with the request, the agent stops and asks. The agent proposes a change to the spec and does not make it alone. The agent checks its work against the spec and reports what it checked.

Before you report a change as done, run `mise run test`, `mise run replay` and `mise run check`. If a game rule changed on purpose, the replay must fail. Then record a new reference in the same commit.

Use ASD-STE100 (Simplified Technical English) as a guide for all text written for users, including explanations, instructions, documentation, and messages. Use short sentences, simple words, and active voice. Use the same term for the same concept. Explain technical terms when first used. Give one instruction per step, and make each required action clear.

Apply the same pattern and rules for pt-BR (portuguese brazilian).
