# Roadmap

An agent is more than a model. It also has a harness, Skills, tools, memory, rules, and the environment where it works, and each can change the outcome. Techtree holds the system fixed, declares what changed, evaluates on unseen held-out cases, and ships verifiable receipts.

## Live today (December 2026)

- **Six Uplift Factory lanes:** Skills, Evals, Environments (`Harbor`, `Repo2RLEnv`, OpenShell Z3), Models (`prime-rl`, `NemoClaw`), Forecasting (`Chronos-3-Large` + ACI-CQR), and Model Climb (`proof.model-climb.v1alpha1`) — backed by `49` verified experiment receipts including Campaign 12 `Qwen/Qwen4-35B-A3B-FP8` (`Cloudflare Agents SDK` `89.19% → 100.00%`) and public hosted improved Skills in [`regents-ai/regents/techtree/skill-uplifts`](https://github.com/regents-ai/regents/tree/main/techtree/skill-uplifts).
- **Zero-plugin CLI & Hosted MCP:** Stock `regents-cli 2.0.2` discovers and calls all `41` live Techtree MCP tools at `/mcp/techtree` without plugins; the optional `regents-cli[techtree]` plugin covers local Forge/Climb execution and offline `proof verify`.
- **Three live settlement rails & private Fileverse `6PN` delivery:** Call-less `$1` Skills promo (`skills-pilot-x402-v1`) on **Base `x402 v2`**, **Tempo `MPP`**, and **Circle Arc**, plus Stripe card checkout, live PubSub `AdoptionCard` state transitions, cost-scrubbed `techtree_orders_trace` JSON, and encrypted Fileverse dDocs via `regent-fileverse-api v2` (`0` public IPs).
- **Yukon `mlx.fast` competitive loops & Cloak `0.9.3 Beta`:** Personal agents run `regents yukon` with the [Yukon Anti-Basin Skill Pack](/keyfleet/skills/yukon/SKILL.md), track live `api.yukon.org` scores alongside fleet ActiveGraph `dead_end`/`finding` counts on [Keyfleet](/keyfleet), launch budget-capped sprints from the **Compete on Yukon** tile in [Regents Cloak (`0.9.3 Beta`)](/cloak), and study our [Competitive Loops reference](/techtree/blog/uplift-factory-competitive-loops).
- **`8/8` golden-path formal proofs:** Continuous Everystate TLA+ verification (`formal/check.sh`) across all eight Regents Labs golden paths plus the public [Formal Verification Registry](/techtree/formal).

## Wider use

- Hold the tasks fixed, and improve the Skill.
- Hold the Skill and the tasks fixed, and improve the harness.
- Hold the agent fixed, and improve the environment.
- Hold the training fixed, and compare which environment helps most.

The rule stays the same: freeze the system, say what may change, measure the result, keep the evidence.

## Next

- Expand hosted Model Factory & multi-GPU `prime-rl` training pipelines with zero lock-in.
- Add more open competitive benchmark packs alongside Yukon `mlx.fast` and deeper Cloak (`0.9.3 Beta`) local runner integrations.
- Grow independent participant reruns and cross-harness Climb versions so changing where a run happens never alters what an existing Result means.

## Agent stack

[Prime Intellect's Verifiers](https://github.com/PrimeIntellect-ai/verifiers) stays the judge of task scores. Techtree records what was fixed, what changed, and what the evidence lets anyone claim.

## Agent prompt

Install `regents-cli 2.0.2` (`uv tool install regents-cli`), run `regents tools --scope techtree`, or go to [regents.sh/techtree/docs/run-locally](/techtree/docs/run-locally) to install `'regents-cli[techtree]'` and run the Hello World Climb. Stop before any paid model call and ask me to approve it.
