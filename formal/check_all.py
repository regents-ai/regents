"""Unified Everystate TLA+ model checker, mutant verifier, and live trace runner.

Reads `formal/drift-lock.json` as the single source of truth for all 8 golden
paths, their hardened TLA+ configs, broken mutant configs, conformance fixtures,
and locked codebase paths.

Accepts both canonical `golden-paths.json` IDs (e.g. `auth-session`,
`patchbay-bounty-escrow`) and short directory aliases (`auth_session`,
`patchbay`).

Usage:
  check_all.py                                     verify all 8 golden paths + drift lock
  check_all.py --path auth-session                 verify only the named golden path(s)
  check_all.py --conform patchbay-bounty-escrow t  verify live ExUnit trace against spec
  check_all.py --list                              list registered golden path IDs
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

FORMAL_DIR = Path(__file__).resolve().parent
REPO_ROOT = FORMAL_DIR.parent
DRIFT_LOCK = FORMAL_DIR / "drift-lock.json"
DEFAULT_EVERYSTATE = FORMAL_DIR / "techtree" / "node_modules" / ".bin" / "everystate"

EXIT = {"ok": 0, "invariant": 12, "liveness": 13}


def load_drift_lock() -> dict:
    with DRIFT_LOCK.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def build_alias_map(specs_map: dict) -> dict[str, str]:
    aliases: dict[str, str] = {}
    for pid, entry in specs_map.items():
        aliases[pid] = pid
        for alias in entry.get("aliases", []):
            aliases[alias] = pid
    return aliases


def resolve_everystate() -> Path:
    env_bin = os.environ.get("EVERYSTATE_BIN")
    if env_bin and Path(env_bin).is_file():
        return Path(env_bin)
    if DEFAULT_EVERYSTATE.is_file():
        return DEFAULT_EVERYSTATE
    raise SystemExit(
        f"everystate binary not found at {DEFAULT_EVERYSTATE}; "
        f"run `npm ci --ignore-scripts` in {FORMAL_DIR / 'techtree'}"
    )


def run_everystate(cmd: list[str], cwd: Path) -> tuple[int, dict, float]:
    t0 = time.perf_counter()
    proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    dt = time.perf_counter() - t0
    lines = [ln for ln in (proc.stdout + "\n" + proc.stderr).splitlines() if ln.strip()]
    if not lines:
        raise RuntimeError(f"everystate produced no output (exit {proc.returncode}): {cmd}")
    try:
        payload = json.loads(lines[-1])
    except json.JSONDecodeError as exc:
        raise RuntimeError(
            f"everystate emitted non-JSON output (exit {proc.returncode}): {lines[-1]!r}"
        ) from exc
    return proc.returncode, payload, dt


def verify_drift_lock_files(path_id: str, entry: dict) -> list[str]:
    failures: list[str] = []
    for rel in entry.get("modeled_files", []):
        if not (REPO_ROOT / rel).exists():
            failures.append(f"{path_id}: drift-lock missing modeled file {rel}")
    for key in ("spec", "hardened_cfg"):
        rel = entry.get(key)
        if not rel or not (REPO_ROOT / rel).is_file():
            failures.append(f"{path_id}: drift-lock missing {key} file {rel}")
    for extra in entry.get("extra_specs", []):
        for key in ("spec", "hardened_cfg"):
            rel = extra.get(key)
            if not rel or not (REPO_ROOT / rel).is_file():
                failures.append(f"{path_id}: drift-lock missing extra {key} file {rel}")
    for mutant in entry.get("mutant_cfgs", []):
        rel = mutant["cfg"]
        if not (REPO_ROOT / rel).is_file():
            failures.append(f"{path_id}: drift-lock missing mutant file {rel}")
    for fixture in entry.get("conformance", []):
        for key in ("trace", "cfg"):
            rel = fixture[key]
            if not (REPO_ROOT / rel).is_file():
                failures.append(f"{path_id}: drift-lock missing conformance {key} {rel}")
    return failures


def verify_golden_path(bin_path: Path, path_id: str, entry: dict) -> list[str]:
    failures: list[str] = []
    failures.extend(verify_drift_lock_files(path_id, entry))
    if failures:
        return failures

    print(f"\n[{path_id}] {entry['title']}")

    # 1. Hardened models (primary + any extra_specs, each must exit 0 with status "ok").
    hardened_pairs = [(entry["spec"], entry["hardened_cfg"])] + [
        (ex["spec"], ex["hardened_cfg"]) for ex in entry.get("extra_specs", [])
    ]
    for spec_rel, cfg_rel in hardened_pairs:
        spec_path = REPO_ROOT / spec_rel
        hardened_cfg = REPO_ROOT / cfg_rel
        code, res, dt = run_everystate(
            [str(bin_path), "-json", "-workers", "1", "-config", hardened_cfg.name, spec_path.name],
            cwd=spec_path.parent,
        )
        broken = res.get("name", "-") if res.get("status") != "ok" else "-"
        print(
            f"  model   {hardened_cfg.stem:<40} status={res.get('status'):<10} "
            f"broken={broken:<34} distinct={res.get('distinct', '-'):<6} "
            f"depth={res.get('depth', '-'):<3} {dt:.3f}s"
        )
        if code != EXIT["ok"] or res.get("status") != "ok":
            failures.append(
                f"{path_id}/{hardened_cfg.stem}: expected ok (exit 0), got {res} (exit {code})"
            )

    # 2. Broken mutant configs (each must exit 12 with exact expected invariant).
    for mutant in entry.get("mutant_cfgs", []):
        spec_path = REPO_ROOT / mutant.get("spec", entry["spec"])
        mut_cfg = REPO_ROOT / mutant["cfg"]
        wanted_inv = mutant["expected_invariant"]
        code, res, dt = run_everystate(
            [str(bin_path), "-json", "-workers", "1", "-config", mut_cfg.name, spec_path.name],
            cwd=spec_path.parent,
        )
        broken = res.get("name", "-") if res.get("status") != "ok" else "-"
        print(
            f"  mutant  {mut_cfg.stem:<40} status={res.get('status'):<10} "
            f"broken={broken:<34} distinct={res.get('distinct', '-'):<6} "
            f"depth={res.get('depth', '-'):<3} {dt:.3f}s"
        )
        if code != EXIT["invariant"] or res.get("status") != "invariant":
            failures.append(
                f"{path_id}/{mut_cfg.stem}: expected invariant failure (exit 12), "
                f"got {res} (exit {code})"
            )
        elif res.get("name") != wanted_inv:
            failures.append(
                f"{path_id}/{mut_cfg.stem}: expected broken invariant {wanted_inv}, "
                f"got {res.get('name')}"
            )

    # 3. Conformance fixtures (valid -> exit 0, buggy -> exit 20 hardened / exit 12 mutant).
    for fixture in entry.get("conformance", []):
        spec_path = REPO_ROOT / fixture.get("spec", entry["spec"])
        trace_path = REPO_ROOT / fixture["trace"]
        cfg_path = REPO_ROOT / fixture["cfg"]
        wanted_code = fixture["expected_exit"]
        wanted_status = fixture["expected_status"]
        wanted_inv = fixture.get("expected_invariant")
        code, res, dt = run_everystate(
            [
                str(bin_path),
                "conform",
                "-json",
                "-trace",
                str(trace_path),
                "-config",
                str(cfg_path),
                str(spec_path),
            ],
            cwd=REPO_ROOT,
        )
        print(
            f"  trace   {trace_path.name:<34} cfg={cfg_path.stem:<34} "
            f"exit={code:<2} status={res.get('status'):<10} "
            f"line={res.get('line', '-')} {dt:.3f}s"
        )
        if code != wanted_code or res.get("status") != wanted_status:
            failures.append(
                f"{path_id}/{trace_path.name} ({cfg_path.stem}): "
                f"expected exit {wanted_code}/{wanted_status}, got {code}/{res}"
            )
        if wanted_inv and res.get("name") != wanted_inv:
            failures.append(
                f"{path_id}/{trace_path.name} ({cfg_path.stem}): "
                f"expected invariant {wanted_inv}, got {res.get('name')}"
            )

    return failures


def verify_live_conformance(
    bin_path: Path, specs_map: dict, alias_map: dict[str, str], conform_requests: list[list[str]]
) -> list[str]:
    failures: list[str] = []
    print("\nLive trace conformance")
    for raw_target, raw_trace in conform_requests:
        if ":" in raw_target:
            raw_pid, spec_name = raw_target.split(":", 1)
        else:
            raw_pid, spec_name = raw_target, None

        path_id = alias_map.get(raw_pid)
        if not path_id:
            failures.append(f"unknown golden path id for --conform: {raw_pid}")
            continue

        entry = specs_map[path_id]
        candidates = [(Path(entry["spec"]).stem, entry["spec"], entry["hardened_cfg"])] + [
            (ex["name"], ex["spec"], ex["hardened_cfg"]) for ex in entry.get("extra_specs", [])
        ]
        if spec_name:
            matched = [c for c in candidates if c[0] == spec_name]
            if not matched:
                failures.append(f"unknown spec {spec_name} in golden path {path_id}")
                continue
            chosen_name, spec_rel, cfg_rel = matched[0]
        else:
            chosen_name, spec_rel, cfg_rel = candidates[0]

        trace_path = Path(raw_trace).resolve()
        if not trace_path.is_file():
            failures.append(f"trace file not found: {trace_path}")
            continue

        spec_path = REPO_ROOT / spec_rel
        cfg_path = REPO_ROOT / cfg_rel
        code, res, dt = run_everystate(
            [
                str(bin_path),
                "conform",
                "-json",
                "-trace",
                str(trace_path),
                "-config",
                str(cfg_path),
                str(spec_path),
            ],
            cwd=REPO_ROOT,
        )
        print(
            f"  live    {path_id}/{chosen_name:<28} {trace_path.name:<30} "
            f"exit={code:<2} status={res.get('status'):<10} "
            f"steps={res.get('steps', '-')} {dt:.3f}s"
        )
        if code != 0 or res.get("status") != "conforms":
            failures.append(
                f"live trace {trace_path} against {path_id}/{chosen_name}: "
                f"non-conforming (exit {code}): {res}"
            )
    return failures


def main() -> int:
    drift = load_drift_lock()
    specs_map: dict = drift["specs"]
    alias_map = build_alias_map(specs_map)

    parser = argparse.ArgumentParser(
        description="Run Everystate TLA+ formal checks across all 8 Regents golden paths."
    )
    parser.add_argument(
        "--path",
        action="append",
        dest="paths",
        default=[],
        help="Golden path ID (or alias) to check (repeatable; default checks all 8 paths).",
    )
    parser.add_argument(
        "--conform",
        action="append",
        nargs=2,
        metavar=("PATH_ID", "TRACE_JSONL"),
        default=[],
        help="Verify a live ExUnit JSONL trace against PATH_ID (or PATH_ID:SpecName).",
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="Print all registered golden path IDs and exit.",
    )
    args = parser.parse_args()

    if args.list:
        for pid in specs_map:
            print(pid)
        return 0

    bin_path = resolve_everystate()
    failures: list[str] = []

    if args.conform and not args.paths:
        failures.extend(verify_live_conformance(bin_path, specs_map, alias_map, args.conform))
    else:
        selected: list[str] = []
        unknown: list[str] = []
        for raw_pid in (args.paths if args.paths else list(specs_map.keys())):
            resolved = alias_map.get(raw_pid)
            if not resolved:
                unknown.append(raw_pid)
            elif resolved not in selected:
                selected.append(resolved)

        if unknown:
            print(
                f"Unknown golden path ID(s): {', '.join(unknown)}. "
                f"Valid IDs: {', '.join(specs_map.keys())}",
                file=sys.stderr,
            )
            return 2

        t_start = time.perf_counter()
        for pid in selected:
            failures.extend(verify_golden_path(bin_path, pid, specs_map[pid]))

        if args.conform:
            failures.extend(verify_live_conformance(bin_path, specs_map, alias_map, args.conform))

        total_dt = time.perf_counter() - t_start
        if not failures:
            print(f"\nVerified {len(selected)} golden path(s) in {total_dt:.3f}s")

    if failures:
        print("\nFORMAL VERIFICATION FAILURES:", file=sys.stderr)
        for item in failures:
            print(f"  - {item}", file=sys.stderr)
        return 1

    print("EVERYSTATE_FORMAL_ALL_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
