"""Run Techtree OrderLifecycle TLA+ model checks and live trace conformance via Everystate.

Usage:
  check.py                  run all 5 OrderLifecycle model configs + 2 conformance fixtures
  check.py --trace FILE     also verify a live JSONL trace conforms to hardened OrderLifecycle.cfg
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODELS = HERE / "models"
CONFORMANCE = HERE / "conformance"
EVERYSTATE = HERE / "node_modules" / ".bin" / "everystate"

MODEL_CHECKS = [
    ("OrderLifecycle", "OrderLifecycle", "ok", None),
    ("OrderLifecycle", "OrderLifecycleUnsafeCancel", "invariant", "PaidOrderNeverCancelled"),
    ("OrderLifecycle", "OrderLifecycleUnsafeQuoteExpiry", "invariant", "PaidQuoteNotExpired"),
    ("OrderLifecycle", "OrderLifecycleUnsafeDeliver", "invariant", "SingleProjectPerOrder"),
    ("OrderLifecycle", "OrderLifecycleUnsafeLane", "invariant", "ProjectMatchesOrderLane"),
    ("OrderPilotLifecycle", "OrderPilotLifecycle", "ok", None),
    ("OrderPilotLifecycle", "OrderLifecycleUnsafeRefundActive", "invariant", "RefundOnlyWhenClosedAndPaid"),
    ("OrderPilotLifecycle", "OrderLifecycleUnsafeStartUnapproved", "invariant", "StartRequiresApprovals"),
]

CONFORM_FIXTURES = [
    ("order-valid.jsonl", "OrderLifecycle", "OrderLifecycle", 0, "ok"),
    ("order-stale-cancel-bug.jsonl", "OrderLifecycle", "OrderLifecycle", 20, "non_conforming"),
    ("order-stale-cancel-bug.jsonl", "OrderLifecycle", "OrderLifecycleUnsafeCancel", 12, "invariant"),
    ("pilot-valid.jsonl", "OrderPilotLifecycle", "OrderPilotLifecycle", 0, "ok"),
    ("pilot-refund-active-bug.jsonl", "OrderPilotLifecycle", "OrderPilotLifecycle", 20, "non_conforming"),
    ("pilot-refund-active-bug.jsonl", "OrderPilotLifecycle", "OrderLifecycleUnsafeRefundActive", 12, "invariant"),
]

EXIT = {"ok": 0, "invariant": 12, "liveness": 13}


def resolve_everystate() -> Path:
    env_bin = os.environ.get("EVERYSTATE_BIN")
    if env_bin and Path(env_bin).is_file():
        return Path(env_bin)
    if EVERYSTATE.is_file():
        return EVERYSTATE
    raise SystemExit(
        f"everystate binary not found at {EVERYSTATE}; run `npm ci --ignore-scripts` in {HERE}"
    )


def run_cmd(cmd: list[str], cwd: Path) -> tuple[int, dict, float]:
    t0 = time.perf_counter()
    proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    dt = time.perf_counter() - t0
    lines = [ln for ln in (proc.stdout + "\n" + proc.stderr).splitlines() if ln.strip()]
    if not lines:
        raise RuntimeError(f"everystate produced no output (exit {proc.returncode}): {cmd}")
    payload = json.loads(lines[-1])
    return proc.returncode, payload, dt


def check_models(bin_path: Path) -> list[str]:
    failures: list[str] = []
    print("Techtree OrderLifecycle — Everystate model checking")
    for spec, cfg, wanted_status, wanted_prop in MODEL_CHECKS:
        code, res, dt = run_cmd(
            [str(bin_path), "-json", "-workers", "1", "-config", f"{cfg}.cfg", f"{spec}.tla"],
            cwd=MODELS,
        )
        broken = res.get("name", "-") if res.get("status") != "ok" else "-"
        print(
            f"  {cfg:<36} status={res.get('status'):<10} broken={broken:<26} "
            f"distinct={res.get('distinct', '-'):<5} depth={res.get('depth', '-'):<3} {dt:.3f}s"
        )
        if code != EXIT[wanted_status] or res.get("status") != wanted_status:
            failures.append(f"{cfg}: expected {wanted_status} (exit {EXIT[wanted_status]}), got {res} (exit {code})")
        if wanted_prop and res.get("name") != wanted_prop:
            failures.append(f"{cfg}: expected broken invariant {wanted_prop}, got {res.get('name')}")
    return failures


def check_conformance_fixtures(bin_path: Path) -> list[str]:
    failures: list[str] = []
    print("\nTechtree OrderLifecycle — Everystate trace conformance fixtures")
    for fname, spec, cfg, wanted_code, label in CONFORM_FIXTURES:
        code, res, dt = run_cmd(
            [
                str(bin_path),
                "conform",
                "-json",
                "-trace",
                str(CONFORMANCE / fname),
                "-config",
                str(MODELS / f"{cfg}.cfg"),
                str(MODELS / f"{spec}.tla"),
            ],
            cwd=HERE,
        )
        print(
            f"  {fname:<30} cfg={cfg:<28} exit={code:<2} status={res.get('status'):<16} "
            f"line={res.get('line', '-')} {dt:.3f}s"
        )
        if code != wanted_code:
            failures.append(f"{fname} ({cfg}): expected exit {wanted_code} ({label}), got {code}: {res}")
    return failures


def check_live_traces(bin_path: Path, traces: list[Path]) -> list[str]:
    failures: list[str] = []
    print("\nTechtree OrderLifecycle — Live trace conformance")
    for trace in traces:
        code, res, dt = run_cmd(
            [
                str(bin_path),
                "conform",
                "-json",
                "-trace",
                str(trace),
                "-config",
                str(MODELS / "OrderLifecycle.cfg"),
                str(MODELS / "OrderLifecycle.tla"),
            ],
            cwd=HERE,
        )
        print(
            f"  {trace.name:<36} exit={code:<2} status={res.get('status'):<10} "
            f"steps={res.get('steps', '-')} {dt:.3f}s"
        )
        if code != 0 or res.get("status") != "conforms":
            failures.append(f"live trace {trace}: non-conforming (exit {code}): {res}")
    return failures


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--trace", action="append", default=[], type=Path, help="Live JSONL trace to verify")
    parser.add_argument("--traces-only", action="store_true", help="Only verify --trace files")
    args = parser.parse_args()

    bin_path = resolve_everystate()
    failures: list[str] = []
    if not args.traces_only:
        failures.extend(check_models(bin_path))
        failures.extend(check_conformance_fixtures(bin_path))
    if args.trace:
        failures.extend(check_live_traces(bin_path, args.trace))

    if failures:
        print("\nFAILURES:", file=sys.stderr)
        for item in failures:
            print(f"  - {item}", file=sys.stderr)
        return 1
    print("\nEVERYSTATE_TECHTREE_FORMAL_PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
