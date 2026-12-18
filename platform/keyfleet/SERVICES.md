# Keyfleet services

The [website](../README.md) owns the database migrations. The [Keyfleet release](lib/regents/application/keyfleet.ex) runs as two separate processes. The website sends graph requests over the private network. Its release never starts this image. Keep the Git store and [notebook worker](notebook-hub/) separate.

| Process | Responsibility | Local proof |
| --- | --- | --- |
| `graph` | One writer per fleet, projection and private listener on port 4400 | Reopen a copy, compare the log, check that a second writer is refused and confirm the website can restart independently. |
| `gateway` | [Git](lib/regents_web/keyfleet/plugs/code_gateway.ex), [notebooks](lib/regents_web/keyfleet/plugs/notebook_gateway.ex), [open connections](lib/regents_web/keyfleet/notebook_socket.ex) and their two job queues | Check a disposable Git project, notebook handoff and refusal after sign-out or loss of pairing. |

## Build from a clean checkout

Prepare the matching [graph supply](graph_host/) for the target architecture. From the repository root, set `ARCH` to `arm64` or `amd64` and `SUPPLY` to the directory with the two verified archives.

```sh
context=$(mktemp -d)
host=$(mktemp -d)
tar -xf "$SUPPLY/UV-CACHE.tar" -C "$context"
tar -xf "$SUPPLY/PYTHON-CACHE.tar" -C "$context"
docker build --platform "linux/$ARCH" --build-context "supply=$context" \
  --output "type=local,dest=$host" \
  -f platform/keyfleet/Dockerfile.graph platform/keyfleet
docker build --platform "linux/$ARCH" --target keyfleet \
  --build-context "graph-runtime=$host" --build-arg SOURCE_COMMIT="$(git rev-parse HEAD)" \
  -f platform/Dockerfile .
```

The default Docker target remains the website. The Keyfleet target runs `bin/keyfleet start`. Its [runtime configuration](../config/keyfleet.exs) selects one process with `KEYFLEET_PROCESS`. Both need the approved Regents database connection and the same notebook signing configuration. Use disposable inputs for rehearsals.

Keep `graph` private. Give it a writable copy of the fleet logs at `/data/graph`. A second writer must never use the active volume. The gateway uses `PORT`, the website's `PHX_HOST`, `PRIVY_APP_ID` and session configuration, the shared SIWA verifier, `KEYFLEET_CODE_NODE` and the `KEYFLEET_HUB_FLEETS` mapping. It publishes the existing verification keys at `/.well-known/hub-jwks.json`. For an open notebook, the gateway listens on the session's digest topic through PostgreSQL and rechecks the sign-in when the website revokes it. Use the same database for both services. Agents need a request for the `regents` audience. A legacy `keyfleet` receipt cannot authorize a Regents account.

## Switching and recovery

Keep the existing service in place during local rehearsals. Verify old and new clients separately. Check the issuer and key IDs against an isolated hub and code store. Save and reopen a private notebook after restoring a copy. Check pending jobs and compare a known Git commit after restart. Confirm that switching the website leaves the graph writer running.

For an approved switch, record the old image and the last projected event before stopping the writer. Start only one replacement. Compare the head, access decisions and pending jobs. To recover, stop that replacement, restore the compatible image and verify the same records before returning traffic. Do not reverse the shared database or replay a completed job.
