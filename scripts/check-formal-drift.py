#!/usr/bin/env python3
"""Formal spec drift lock checker (ADR-0003).

1. Verifies formal/drift-lock.json maps every golden path in golden-paths.json
   to an existing TLA+ spec, >= 1 broken mutant .cfg, and existing modeled code files.
2. When given --base REF (or --files ...), blocks any change to a modeled code
   file unless its paired TLA+ spec, .cfg, or conformance trace was also updated
   in the same change.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def changed_files_from_git(base_ref: str) -> list[str]:
    proc = subprocess.run(
        ["git", "diff", "--name-only", f"{base_ref}...HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        # Fall back to two-dot diff (e.g. uncommitted working tree vs HEAD)
        proc = subprocess.run(
            ["git", "diff", "--name-only", base_ref],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
    files = {ln.strip() for ln in proc.stdout.splitlines() if ln.strip()}
    # Also include unstaged / staged local edits when running against HEAD
    if base_ref == "HEAD":
        st = subprocess.run(
            ["git", "status", "--porcelain"],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        for ln in st.stdout.splitlines():
            if len(ln) > 3:
                path = ln[3:].strip().split(" -> ")[-1]
                files.add(path)
    return sorted(files)


def matches_any(rel_path: str, patterns: list[str]) -> bool:
    for pat in patterns:
        if pat.endswith("/"):
            if rel_path.startswith(pat):
                return True
        elif rel_path == pat:
            return True
    return False


def main() -> int:
    parser = argparse.ArgumentParser(description="Check formal TLA+ drift lock (ADR-0003).")
    parser.add_argument("--base", default=None, help="Git base ref to inspect changed files against")
    parser.add_argument("--files", nargs="*", default=None, help="Explicit list of changed files (for testing)")
    args = parser.parse_args()

    reg_path = ROOT / "golden-paths.json"
    lock_path = ROOT / "formal/drift-lock.json"
    errors: list[str] = []

    if not reg_path.is_file():
        print("[ADR-0001] Missing golden-paths.json\n  Fix: restore golden-paths.json.", file=sys.stderr)
        return 1
    if not lock_path.is_file():
        print(
            "[ADR-0003] Missing formal/drift-lock.json\n"
            "  Fix: create formal/drift-lock.json mapping every golden path spec to its modeled code.",
            file=sys.stderr,
        )
        return 1

    registry = json.loads(reg_path.read_text(encoding="utf-8"))
    drift_lock = json.loads(lock_path.read_text(encoding="utf-8"))
    specs = drift_lock.get("specs", {})

    # 1. Structural completeness: every golden path has a spec + mutant + existing modeled files
    for path_item in registry.get("paths", []):
        pid = path_item["id"]
        if pid not in specs:
            errors.append(
                f"[ADR-0003] Golden path `{pid}` is missing from formal/drift-lock.json\n"
                f"  Fix: add `{pid}` to formal/drift-lock.json with its spec, mutants, and modeled_files."
            )
            continue

        entry = specs[pid]
        spec_file = entry.get("spec")
        if not spec_file or not (ROOT / spec_file).is_file():
            errors.append(
                f"[ADR-0003] Drift lock spec missing for `{pid}`: {spec_file}\n"
                f"  Fix: create {spec_file} and verify it with ./formal/check.sh --path {pid}."
            )
        hardened_cfg = entry.get("hardened_cfg")
        if not hardened_cfg or not (ROOT / hardened_cfg).is_file():
            errors.append(
                f"[ADR-0003] Hardened .cfg missing for `{pid}`: {hardened_cfg}\n"
                f"  Fix: create {hardened_cfg}."
            )
        mutants = entry.get("mutant_cfgs", [])
        if not mutants:
            errors.append(
                f"[ADR-0003] Golden path `{pid}` has 0 broken mutant .cfg files in formal/drift-lock.json\n"
                f"  Fix: add at least one mutant .cfg that violates a safety invariant to prove non-vacuity."
            )
        for m in mutants:
            m_cfg = m["cfg"] if isinstance(m, dict) else m
            if not (ROOT / m_cfg).is_file():
                errors.append(
                    f"[ADR-0003] Missing mutant config for `{pid}`: {m_cfg}\n"
                    f"  Fix: create {m_cfg} and verify it fails on its expected invariant."
                )
        modeled = entry.get("modeled_files", [])
        if not modeled:
            errors.append(
                f"[ADR-0003] Golden path `{pid}` has empty modeled_files in formal/drift-lock.json\n"
                f"  Fix: list the exact code files modeled by {spec_file}."
            )
        for mf in modeled:
            if not (ROOT / mf).exists():
                errors.append(
                    f"[ADR-0003] Modeled file for `{pid}` does not exist: {mf}\n"
                    f"  Fix: update formal/drift-lock.json after moving or deleting {mf}."
                )

    # 2. Diff drift check: modeled code changed without updating paired spec/cfg/conformance
    changed: list[str] = []
    if args.files is not None:
        changed = args.files
    elif args.base:
        changed = changed_files_from_git(args.base)

    if changed:
        for pid, entry in specs.items():
            modeled = entry.get("modeled_files", [])
            touched_code = [f for f in changed if matches_any(f, modeled)]
            if not touched_code:
                continue

            spec_file = entry["spec"]
            spec_dir = Path(spec_file).parent.parent.as_posix() + "/"
            spec_touched = any(
                f == spec_file
                or f.startswith(spec_dir)
                or f == "formal/drift-lock.json"
                for f in changed
            )
            if not spec_touched:
                errors.append(
                    f"[ADR-0003] Formal drift lock violation on `{pid}`:\n"
                    f"  Changed modeled code: {', '.join(touched_code)}\n"
                    f"  No matching update found in `{spec_file}` or `{spec_dir}`.\n"
                    f"  Fix: update `{spec_file}` (or its conformance trace under `{spec_dir}conformance/`) to reflect the state-machine change, then run `./formal/check.sh --path {pid}`."
                )

    if errors:
        print(f"FORMAL DRIFT LOCK FAILED ({len(errors)} violation(s)):\n", file=sys.stderr)
        for err in errors:
            print(err + "\n", file=sys.stderr)
        return 1

    print(f"DRIFT_LOCK_OK: {len(specs)} golden-path formal specs locked and aligned.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
