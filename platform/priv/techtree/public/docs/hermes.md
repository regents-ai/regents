# Use Hermes

[Hermes](https://github.com/NousResearch/hermes-agent) can interact with all `41` live Techtree Hosted MCP tools through stock zero-plugin `regents-cli 2.0.2` (`regents tools --scope techtree`, `regents call ... --scope techtree`) or run local Forge/Climb steps through the optional `regents-cli[techtree]` plugin. Give it the instruction on [Run locally](/techtree/docs/run-locally).

Hermes may prepare commands and explain their output. Techtree still stops before every model call and waits for your approval.

The Techtree plugin for Hermes adds slash commands for the Hello World Climb and for publishing its Results. The [agent guide](/techtree/agents.md) names its install command; in a fresh Hermes session, enter `/techtree setup`.
