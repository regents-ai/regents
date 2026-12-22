# Run locally

Techtree runs on your own computer through the optional `regents-cli[techtree]` plugin to measure what a Skill changes — while stock zero-plugin `regents-cli 2.0.2` handles all `41` live Hosted MCP reads, Uplift Factory orders, traces, and `regents yukon` competition loops.

## Steps (Local Forge & Climbs)

1. **Install.** Use stock `uv tool install regents-cli` (`2.0.2`) for hosted MCP reads/orders and `regents yukon`, or add `'regents-cli[techtree]'` when running local Forge/Climb comparisons and offline `proof verify` (see [Install](/techtree/docs/install)).
2. **Inspect.** Techtree reads the Skill's files without running any of them and tells you what it can use.
3. **Review.** Before a model sees your Skill, you see what would be sent, to which provider, and the limits. Nothing runs until you say yes.
4. **Tasks.** Tasks are built and checked, and you choose which to keep. Some are held out from anyone improving the Skill.
5. **Compare.** Your agent works the tasks without the Skill, or with its earlier version, and then with it. Each run shows the most it may spend and waits for your approval.
6. **Decide.** Techtree compares the two runs task by task and says whether the Skill improved, regressed, was mixed or made no difference, with the held-out tasks judged on their own.

## Your data

Local Forge and Climb runs upload nothing to Techtree. Making the tasks and running them send your Skill's files and the tasks to the model provider you chose, only after you approve the review that says so. Episodes and traces stay on your computer. Publishing a finished Result is optional and uploads only its proof bundle.

## Next

- [Install](/techtree/docs/install) covers zero-plugin `regents-cli 2.0.2` vs optional `regents-cli[techtree]`.
- [Evaluate & Climb](/techtree/docs/test-a-skill) has every local command, including the comparison.
- [Hello World](/techtree/docs/hello-world) explains the example Climb.
- [Use Hermes](/techtree/docs/hermes) lets Hermes run each step.
- [Proof](/techtree/docs/verify) shows what a Result proves and how to check one offline.
- [Regents Cloak (`0.9.3 Beta`)](/cloak) provides local private AI with Cloak Incognito (`127.0.0.1:8742`) guardrails and the budget-capped **Compete on Yukon** tile.
- The [agent guide](/techtree/agents.md) has every step, for your agent to follow.
