# Keyfleet

[Open Keyfleet](https://regents.sh/keyfleet) · [Shared setup](../README.md#quickstart) · [Agent instructions](AGENTS.md)

A Personal Fleet gives its owner a private workspace. Start at the [fleet picker](lib/regents_web/keyfleet/live/personal_fleets_live.ex), follow [fleet creation](lib/regents/keyfleet/fleets/changes/build_personal_fleet.ex) and check [who can enter](lib/regents/keyfleet/access.ex).

| Find | Start here |
| --- | --- |
| Core and web boundaries | [Regents.Keyfleet](lib/regents/keyfleet.ex) and [RegentsWeb.Keyfleet](lib/regents_web/keyfleet.ex) |
| Tasks and persistence | [Workspace graph](lib/regents/keyfleet/graph/) and [notebooks](lib/regents/keyfleet/notebooks.ex) |
| Browser | [Scripts](assets/js/) and [styles](assets/css/) |
| Agent access | [Tools](lib/regents_web/keyfleet/agent_tools.ex) for `/mcp/workspace` and `/mcp/keyfleet` |
| Product data | [Tool descriptions](priv/tool_manifest.json) and [migrations](priv/migrations/) |
| Shared setup | [Router](../lib/regents_web/router.ex) and [product registry](../lib/regents/products.ex) |

## Verify a change

From the repository root, use the [local setup](../README.md#quickstart) and a disposable PostgreSQL database. Run these checks from `platform/`.

```sh
mix test keyfleet/test/regents/keyfleet/personal_fleet_access_test.exs keyfleet/test/regents_web/keyfleet_personal_routes_test.exs
mix test test/golden_paths/keyfleet_workspace_loop_e2e_test.exs
```

Create a Personal Fleet locally, add a task and reopen it. An unrelated account and an agent paired to that account must not see the private workspace.

## Independent components

The [notebook worker](notebook-hub/) builds separately. From this folder, use Node 24.22.1 and Docker to run `notebook-hub/scripts/check.sh`.

Build and check the [card renderer](key-art/) from this folder. It uses the [same trait table](priv/trait_tables/) as the site.

The [graph and gateway](https://github.com/regents-ai/keyfleet/tree/main/platform) and [installable skills](https://github.com/regents-ai/keyfleet/tree/main/skills) still build or install from the Keyfleet repository. The website ships from Regents.

Follow the [Keyfleet contracts](../../contracts/keyfleet/) for the product builds and [Regents contracts](../../contracts/) for shared source. Confirm the deployment record before using a contract address.
