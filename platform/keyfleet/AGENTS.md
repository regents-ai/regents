# Keyfleet changes

Read the [product map](README.md), [platform conventions](../AGENTS.md) and [repository instructions](../../AGENTS.md). Run Mix from `platform/` with the shared project.

- Keep authorization in Keyfleet actions. Resolve the actor from the actual session or pairing. Check membership before disclosing a private fleet or its contents.
- Preserve the separate graph and gateway release. Check access changes on open notebook sessions and Git requests. Verify one stored change after an interrupted write and replay.
- Run the focused checks in the product map. For browser tools, run `mix assets.build` before `npm run test:webmcp`. Check both hosted endpoints and the Yukon guide used by Cloak.
- Work with isolated fixtures. Production access, changes to identity or permissions, deployment and signing require explicit approval.
