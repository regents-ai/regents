#!/usr/bin/env python3
"""Path-scoped golden-path test & formal proof runner (ADR-0001 & ADR-0003).

Maps changed files via golden-paths.json:
  - Touches 0 golden paths and 0 core/guard files -> runs fast guards only (< 2s).
  - Touches N golden paths (no core/guard files)  -> runs formal specs, drift lock,
    seeded-DB E2E, fuzz, and unit tests ONLY for those N paths.
  - Touches any core or protected guard file (or --all) -> runs ALL 8 golden paths
    (all formal specs, all seeded-DB E2E + fuzz suites, and full `mix precommit`).

Usage:
  scripts/run-affected-tests.py --base origin/main
  scripts/run-affected-tests.py --files path/a.ex path/b.ex --dry-run
  scripts/run-affected-tests.py --all
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def matches(rel_path: str, patterns: list[str]) -> bool:
    for pat in patterns:
        if pat.endswith("/"):
            if rel_path.startswith(pat):
                return True
        elif rel_path == pat:
            return True
    return False


def git_changed_files(base_ref: str) -> list[str]:
    proc = subprocess.run(
        ["git", "diff", "--name-only", f"{base_ref}...HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        proc = subprocess.run(
            ["git", "diff", "--name-only", base_ref],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
    files = {ln.strip() for ln in proc.stdout.splitlines() if ln.strip()}
    if base_ref == "HEAD":
        st = subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True)
        for ln in st.stdout.splitlines():
            if len(ln) > 3:
                files.add(ln[3:].strip().split(" -> ")[-1])
    return sorted(files)


def classify_changes(registry: dict, changed_files: list[str]) -> tuple[bool, list[dict]]:
    core_patterns = registry.get("core_patterns", []) + registry.get("protected_guards", [])
    full_run = any(matches(f, core_patterns) for f in changed_files)

    if full_run:
        return True, registry.get("paths", [])

    affected: list[dict] = []
    for item in registry.get("paths", []):
        owners = item.get("owners", []) + [item["e2e_test"], item["fuzz_test"]] + item.get("unit_tests", [])
        if any(matches(f, owners) for f in changed_files):
            affected.append(item)
    return False, affected


def run_step(label: str, cmd: list[str], cwd: Path) -> None:
    t0 = time.perf_counter()
    print(f"\n==> [{label}] {' '.join(cmd)}", flush=True)
    proc = subprocess.run(cmd, cwd=cwd)
    dt = time.perf_counter() - t0
    if proc.returncode != 0:
        print(f"FAILED [{label}] after {dt:.1f}s (exit {proc.returncode})", file=sys.stderr)
        raise SystemExit(proc.returncode)
    print(f"OK [{label}] in {dt:.1f}s", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Run path-scoped golden-path proofs & tests.")
    parser.add_argument("--base", default=None, help="Git base ref to diff against")
    parser.add_argument("--files", nargs="*", default=None, help="Explicit changed files list")
    parser.add_argument("--all", action="store_true", help="Force full run across all 8 golden paths")
    parser.add_argument("--dry-run", action="store_true", help="Print plan as JSON and exit 0")
    args = parser.parse_args()

    registry = json.loads((ROOT / "golden-paths.json").read_text(encoding="utf-8"))

    if args.all:
        changed_files: list[str] = []
        full_run = True
        affected = registry["paths"]
    else:
        if args.files is not None:
            changed_files = args.files
        elif args.base:
            changed_files = git_changed_files(args.base)
        else:
            changed_files = git_changed_files("HEAD")
        full_run, affected = classify_changes(registry, changed_files)

    affected_ids = [p["id"] for p in affected]
    test_files: list[str] = []
    seen_tests: set[str] = set()
    for p in affected:
        for t in [p["e2e_test"], p["fuzz_test"], *p.get("unit_tests", [])]:
            rel_from_platform = t.removeprefix("platform/")
            if rel_from_platform not in seen_tests:
                seen_tests.add(rel_from_platform)
                test_files.append(rel_from_platform)

    plan = {
        "changed_count": len(changed_files),
        "full_run": full_run,
        "affected_paths": affected_ids,
        "test_files": test_files,
        "fast_noop": (not full_run and len(affected_ids) == 0),
    }

    if args.dry_run:
        print(json.dumps(plan, indent=2))
        return 0

    # Always run fast unbypassable guards first
    guard_cmd = ["python3", "scripts/check-guards.py"]
    if args.base:
        guard_cmd.extend(["--base", args.base])
    run_step("guards", guard_cmd, ROOT)

    drift_cmd = ["python3", "scripts/check-formal-drift.py"]
    if args.files is not None:
        drift_cmd.extend(["--files", *args.files])
    elif args.base:
        drift_cmd.extend(["--base", args.base])
    run_step("formal-drift-lock", drift_cmd, ROOT)

    if plan["fast_noop"]:
        print("\nFAST_PATH_OK: change touches 0 golden paths and 0 core files; skipped heavy DB/TLA+ suites.")
        return 0

    # Formal TLA+ + broken mutant configs + fixtures for affected paths
    formal_cmd = ["sh", "formal/check.sh"]
    if not full_run:
        for pid in affected_ids:
            formal_cmd.extend(["--path", pid])
    run_step(f"formal ({'all' if full_run else ','.join(affected_ids)})", formal_cmd, ROOT)

    # Scoped or full ExUnit tests (seeded-DB E2E + DB trace conformance + fuzz + unit)
    run_step(
        f"exunit ({len(test_files)} files)",
        ["mix", "test", *test_files],
        ROOT / "platform",
    )

    # Full core/guard changes also run full platform precommit (credo, sobelow, xref, contracts)
    if full_run:
        run_step("platform-precommit", ["mix", "precommit"], ROOT / "platform")

    print(
        f"\nAFFECTED_CHECK_OK: mode={'full' if full_run else 'scoped'} paths={','.join(affected_ids)} tests={len(test_files)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
