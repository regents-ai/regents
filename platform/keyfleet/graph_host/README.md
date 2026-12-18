# Keyfleet graph host

The [Regents writer](../lib/regents/keyfleet/graph/writer.ex) starts a Python process for each fleet. Each process owns its SQLite file. Keep one writer per fleet. The [projectors](../lib/regents/keyfleet/graph/projectors.ex) copy committed events to PostgreSQL. The [private listener](../lib/regents/keyfleet/graph/listener.ex) uses the existing fleet and operation checks.

From this directory run `uv sync --locked --no-dev`, then `.venv/bin/python -I -m keyfleet_graph --help`. Use a new local directory for a rehearsal. Opening a log with different starting goals can change the log.

## Offline Linux build

From `platform/keyfleet/`, use a separate supply directory per architecture. Each contains `SUPPLY-ADDENDUM.txt`, `UV-CACHE.tar` and `PYTHON-CACHE.tar`. Use the recorded lockfile, interpreter and archive hashes to identify the inputs. [The sealing script](../scripts/seal-graph-host-supply.sh) can prepare a new supply in a separate directory when dependencies change.

Set `SUPPLY` to one of those directories and `ARCH` to its architecture, either `amd64` or `arm64`.

```sh
context=$(mktemp -d)
tar -xf "$SUPPLY/UV-CACHE.tar" -C "$context"
tar -xf "$SUPPLY/PYTHON-CACHE.tar" -C "$context"
docker build --platform "linux/$ARCH" --build-context "supply=$context" -f Dockerfile.graph .
```

This builds the Python host. The live graph and gateway still ship from the existing Keyfleet release. Keep that release running until both services have passed a joint rehearsal. The website owns database migrations.
