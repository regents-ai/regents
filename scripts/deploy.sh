#!/usr/bin/env bash
# Deploys the committed HEAD to regents.sh. It refuses a commit that is not on
# origin/main. Fly builds `git archive` of the commit, so nothing uncommitted
# enters the image, labels the image with the commit it was built from and
# passes it in as SOURCE_COMMIT. The one machine then takes that image, with no
# spare machines added.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

app="regents-sh-web"
commit="$(git rev-parse HEAD)"

status_route_paths=(
  platform/lib/regents_web/status_page.ex
  platform/lib/regents_web/status_feed.ex
  platform/lib/regents_web/status_feedback.ex
  platform/lib/regents_web/controllers/public_pages_controller.ex
  platform/lib/regents/status_metrics.ex
  platform/lib/regents/payment_stream.ex
  platform/assets/css/pages/status.css
  platform/assets/js/status_board.ts
)
status_route_commit="$(git log -1 --format=%H -- "${status_route_paths[@]}")"
status_route_pushed_at="$(git log -1 --format=%cI -- "${status_route_paths[@]}")"

git fetch --quiet origin main
if ! git merge-base --is-ancestor "$commit" origin/main; then
  echo "Refusing to deploy: ${commit:0:7} is not on origin/main. Push it to main first." >&2
  exit 1
fi

tag="main-${commit:0:12}"
context="$(mktemp -d)"
trap 'rm -r "$context"' EXIT

git archive --format=tar "$commit" | tar -x -C "$context"

# The switch to the new image runs the migrations and briefly adds a second
# machine's connections to the production database every site shares, which
# fits two switches at once. It takes whichever of the two places is free, or
# waits for the second.
run_migrations() {
  migrator_app="regents-migrator"
  local image="registry.fly.io/$app:$tag"
  local timeout_secs=300
  migrator_machine_id=""

  cleanup_migrator() {
    if [[ -n "${migrator_machine_id:-}" ]]; then
      fly machine destroy "$migrator_machine_id" --app "${migrator_app:-regents-migrator}" --force >/dev/null 2>&1 || true
      migrator_machine_id=""
    fi
  }
  trap cleanup_migrator EXIT

  local run_output
  if ! run_output="$(fly machine run "$image" /app/bin/migrate \
    --app "$migrator_app" --region iad --vm-cpu-kind shared --vm-cpus 1 --vm-memory 1024 \
    --env REGENTS_DEPLOYMENT_ROLE=production --env REGENTS_APP_SURFACES=off --restart no --detach 2>&1)"; then
    echo "$run_output" >&2
    echo "ERROR: failed to start migration machine on $migrator_app" >&2
    return 1
  fi
  echo "$run_output"

  migrator_machine_id="$(
    python3 -c '
import json, re, sys
text = sys.stdin.read()
try:
    data = json.loads(text)
    if isinstance(data, dict) and isinstance(data.get("id"), str) and data["id"].strip():
        print(data["id"].strip())
        sys.exit(0)
except Exception:
    pass
for pat in (
    r"(?im)^\s*Machine\s+ID:\s*([0-9a-zA-Z_-]+)\s*$",
    r"(?i)\bMachine\s+([0-9a-f]{14,})\b",
):
    m = re.search(pat, text)
    if m:
        print(m.group(1))
        sys.exit(0)
sys.exit(1)
' <<<"$run_output"
  )" || true

  if [[ -z "$migrator_machine_id" ]]; then
    echo "ERROR: could not parse migrator machine ID from fly machine run output" >&2
    return 1
  fi

  local deadline=$((SECONDS + timeout_secs))
  local status_json=""
  while true; do
    local remaining=$((deadline - SECONDS))
    if (( remaining <= 0 )); then
      echo "ERROR: migration machine $migrator_machine_id did not stop within ${timeout_secs}s" >&2
      fly logs --app "$migrator_app" --machine "$migrator_machine_id" --no-tail >&2 || true
      return 1
    fi

    if fly machine wait "$migrator_machine_id" --app "$migrator_app" --state stopped --wait-timeout "${remaining}s"; then
      break
    fi

    status_json="$(fly machine status "$migrator_machine_id" --app "$migrator_app" --json 2>/dev/null || true)"
    local state=""
    state="$(
      python3 -c '
import json, sys
try:
    data = json.loads(sys.stdin.read())
    if isinstance(data, dict) and isinstance(data.get("state"), str):
        print(data["state"])
except Exception:
    pass
' <<<"$status_json"
    )"
    if [[ "$state" == "stopped" ]]; then
      break
    fi
    if [[ "$state" != "started" && "$state" != "starting" && "$state" != "created" ]]; then
      echo "ERROR: migration machine $migrator_machine_id wait failed (state=${state:-unknown})" >&2
      fly logs --app "$migrator_app" --machine "$migrator_machine_id" --no-tail >&2 || true
      return 1
    fi
  done

  if ! status_json="$(fly machine status "$migrator_machine_id" --app "$migrator_app" --json)"; then
    echo "ERROR: failed to inspect migration machine $migrator_machine_id status" >&2
    fly logs --app "$migrator_app" --machine "$migrator_machine_id" --no-tail >&2 || true
    return 1
  fi

  if ! python3 -c '
import json, sys
data = json.loads(sys.stdin.read())
state = data.get("state")
if state != "stopped":
    print(f"ERROR: migrator machine state is {state!r}, expected stopped", file=sys.stderr)
    sys.exit(1)
events = data.get("events")
if not isinstance(events, list):
    print("ERROR: migrator status missing events list", file=sys.stderr)
    sys.exit(1)
exits = [ev for ev in events if isinstance(ev, dict) and ev.get("type") == "exit"]
if not exits:
    print("ERROR: migrator status contains no exit event", file=sys.stderr)
    sys.exit(1)
def event_ts(ev):
    req = ev.get("request") if isinstance(ev.get("request"), dict) else {}
    ee = req.get("exit_event") if isinstance(req.get("exit_event"), dict) else {}
    for val in (ev.get("timestamp"), ee.get("exited_at")):
        if isinstance(val, (int, float)):
            return val
    return 0
latest = max(exits, key=event_ts)
req = latest.get("request") if isinstance(latest.get("request"), dict) else {}
ee = req.get("exit_event") if isinstance(req.get("exit_event"), dict) else {}
if not ee or not ee.get("exited_at"):
    print(f"ERROR: migrator exit event missing exit_event.exited_at: {latest!r}", file=sys.stderr)
    sys.exit(1)
if ee.get("oom_killed") is True:
    print("ERROR: migrator machine was OOM-killed", file=sys.stderr)
    sys.exit(1)
if ee.get("requested_stop") is True:
    print("ERROR: migrator machine stopped by external request", file=sys.stderr)
    sys.exit(1)
# Fly Machines API serializes MachineExitEvent with Go json omitempty (omitting
# exit_code=0 on clean exit) and uses signal=-1 / guest_signal=-1 when the
# process exited normally without a signal (POSIX signals are > 0).
for field in ("exit_code", "guest_exit_code"):
    val = ee.get(field, 0)
    if type(val) is not int or val != 0:
        print(f"ERROR: migration exited with non-zero {field}={val!r}", file=sys.stderr)
        sys.exit(1)
for field in ("signal", "guest_signal"):
    val = ee.get(field, -1)
    if type(val) is not int or val > 0:
        print(f"ERROR: migration terminated by {field}={val!r}", file=sys.stderr)
        sys.exit(1)
' <<<"$status_json"; then
    echo "==> Migration failed; recent logs from $migrator_machine_id:" >&2
    fly logs --app "$migrator_app" --machine "$migrator_machine_id" --no-tail >&2 || true
    return 1
  fi

  echo "==> Migrations succeeded on $migrator_machine_id; cleaning up migrator machine"
  fly machine destroy "$migrator_machine_id" --app "$migrator_app" --force
  migrator_machine_id=""
}

switch() {
  local place=/tmp/regent-shared-db-release.lock
  lockf -k -s -t 0 "$place" true || place=/tmp/regent-shared-db-release-2.lock
  echo "==> Running migrations on isolated regents-migrator"
  lockf -k "$place" bash -euo pipefail -c run_migrations
  echo "==> Deploying registry.fly.io/$app:$tag (waits for $place if it is taken)"
  lockf -k "$place" fly deploy --app "$app" --config platform/fly.toml \
    --image "registry.fly.io/$app:$tag"
}

release() {
  echo "==> Building registry.fly.io/$app:$tag from commit $commit"
  (cd "$context" && fly deploy . --app "$app" --config platform/fly.toml \
    --build-only --push --remote-only --image-label "$tag" \
    --ignorefile platform/Dockerfile.dockerignore \
    --build-arg SOURCE_COMMIT="$commit" \
    --build-arg STATUS_ROUTE_COMMIT="$status_route_commit" \
    --build-arg STATUS_ROUTE_PUSHED_AT="$status_route_pushed_at" \
    --label "org.opencontainers.image.revision=$commit")
  switch
}

# One regents.sh deploy at a time; other sites' deploys never wait on it.
lock="/tmp/regent-release-$app.lock"
echo "==> Waiting for any other regents.sh deploy holding $lock"
export app commit tag context status_route_commit status_route_pushed_at
export -f release switch run_migrations
lockf -k "$lock" bash -euo pipefail -c release
