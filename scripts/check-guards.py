#!/usr/bin/env python3
"""Unbypassable lint, test-skip, bypass-flag, and protected-guard enforcer (ADR-0004).

Every failure names the ADR, exact file and line, and the concrete fix required.

Usage:
  scripts/check-guards.py                 # full tree check (local & CI)
  scripts/check-guards.py --base REF      # also verify git diff against REF for guard weakening
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

CREDO_DISABLE_RE = re.compile(r"#\s*credo:disable\b")
SOBELOW_SKIP_RE = re.compile(r"#\s*sobelow_skip\b")
SKIP_ELIXIR_TEST_RE = re.compile(r"^\s*@(?:module)?tag\s+(?::skip\b|skip:)")
TS_JS_BYPASS_RE = re.compile(
    r"(?:@ts-ignore|@ts-nocheck|@ts-expect-error|eslint-disable|oxlint-disable)\b"
)
JS_SKIP_TEST_RE = re.compile(r"\b(?:test|describe|it)\.skip\s*\(|\b(?:xit|xtest|xdescribe)\s*\(")
BYPASS_FLAG_RE = re.compile(
    r"(?:--no-verify\b|\bSKIP_CI\b|\bSKIP_CHECKS\b|\bBYPASS_GUARDS\b|\bHUSKY=0\b|--exclude\s+golden_path\b)"
)
DIALYZER_NOWARN_RE = re.compile(r"@dialyzer\s*\{?:nowarn_function")
PUBLIC_COPY_JARGON_RE = re.compile(
    r"\bfail[- ]?closed\b|\bfails\s+closed\b|\bfailing\s+closed\b",
    re.IGNORECASE,
)

SELF_EXCLUDED = {
    "scripts/check-guards.py",
    "guards/sobelow-allowlist.json",
    "docs/adr/0004-unbypassable-guards-and-lint.md",
}


SITE_ROOTS = ("platform", "platform/autolaunch", "platform/keyfleet")


def site_dirs(path: str) -> list[str]:
    return [f"{root}/{path}" for root in SITE_ROOTS if (ROOT / root / path).is_dir()]


def iter_tracked_or_existing(subdirs: list[str], suffixes: tuple[str, ...]) -> list[Path]:
    files: list[Path] = []
    for sub in subdirs:
        base = ROOT / sub
        if base.is_file():
            files.append(base)
            continue
        if not base.is_dir():
            continue
        for p in sorted(base.rglob("*")):
            if not p.is_file():
                continue
            parts = p.relative_to(ROOT).parts
            if any(part in {"_build", "deps", "node_modules", ".git", "worktrees"} for part in parts):
                continue
            if p.suffix in suffixes or p.name in {"Makefile"}:
                files.append(p)
    return files


def check_disable_and_skip_comments() -> list[str]:
    errors: list[str] = []

    # 1. Elixir source & tests: zero credo:disable, zero @dialyzer nowarn, zero skipped tests
    for p in iter_tracked_or_existing(site_dirs("lib") + site_dirs("test") + ["platform/credo_checks"], (".ex", ".exs")):
        rel = p.relative_to(ROOT).as_posix()
        text = p.read_text(encoding="utf-8", errors="replace")
        is_test = rel.startswith(tuple(f"{root}/test/" for root in SITE_ROOTS))
        for lineno, line in enumerate(text.splitlines(), 1):
            if CREDO_DISABLE_RE.search(line):
                errors.append(
                    f"[ADR-0004] Credo disable comment forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `# credo:disable` and fix the underlying Credo finding."
                )
            if DIALYZER_NOWARN_RE.search(line):
                errors.append(
                    f"[ADR-0004] Dialyzer nowarn suppression forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `@dialyzer :nowarn_function` and fix the type spec or call site."
                )
            if is_test and SKIP_ELIXIR_TEST_RE.search(line):
                errors.append(
                    f"[ADR-0004] Skipped ExUnit test forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `@tag :skip` / `@moduletag :skip` and make the test run cleanly."
                )

    # 2. TypeScript / JavaScript: zero lint/type bypass comments, zero skipped tests
    for p in iter_tracked_or_existing(site_dirs("assets/js") + ["scripts"], (".ts", ".tsx", ".js", ".mjs", ".cjs")):
        rel = p.relative_to(ROOT).as_posix()
        if rel in SELF_EXCLUDED:
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            if TS_JS_BYPASS_RE.search(line):
                errors.append(
                    f"[ADR-0004] TS/JS lint or type bypass comment forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `@ts-ignore`/`@ts-expect-error`/`eslint-disable`/`oxlint-disable` and fix the code."
                )
            if JS_SKIP_TEST_RE.search(line):
                errors.append(
                    f"[ADR-0004] Skipped JS/TS test forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `.skip` / `xit` / `xdescribe` and make the test run cleanly."
                )

    # 3. Bypass flags in scripts, Makefile, workflows, mix tasks
    for p in iter_tracked_or_existing(
        ["scripts", "Makefile", ".github/workflows", *site_dirs("lib/mix")],
        (".sh", ".py", ".exs", ".ex", ".yml", ".yaml", ".mjs", ""),
    ):
        rel = p.relative_to(ROOT).as_posix()
        if rel in SELF_EXCLUDED or rel.startswith("guards/"):
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            if BYPASS_FLAG_RE.search(line):
                errors.append(
                    f"[ADR-0004] Guard bypass flag forbidden at {rel}:{lineno}\n"
                    f"  Fix: remove `--no-verify` / `SKIP_*` / `BYPASS_GUARDS` / `--exclude golden_path`."
                )

    return errors


def check_sobelow_ratchet() -> list[str]:
    errors: list[str] = []
    allowlist_path = ROOT / "guards/sobelow-allowlist.json"
    if not allowlist_path.is_file():
        return [
            "[ADR-0004] Missing guards/sobelow-allowlist.json\n"
            "  Fix: restore guards/sobelow-allowlist.json to lock the sobelow_skip baseline."
        ]

    allow = json.loads(allowlist_path.read_text(encoding="utf-8"))
    allowed_files: dict[str, int] = allow.get("files", {})
    max_total: int = allow.get("max_total", 0)

    total = 0
    for p in iter_tracked_or_existing(site_dirs("lib"), (".ex",)):
        rel = p.relative_to(ROOT).as_posix()
        text = p.read_text(encoding="utf-8", errors="replace")
        count = len(SOBELOW_SKIP_RE.findall(text))
        total += count
        allowed = allowed_files.get(rel, 0)
        if count > allowed:
            errors.append(
                f"[ADR-0004] New `# sobelow_skip` added in {rel} (found {count}, allowed {allowed})\n"
                f"  Fix: fix the underlying Sobelow finding instead of adding `# sobelow_skip`."
            )

    if total > max_total:
        errors.append(
            f"[ADR-0004] Total `# sobelow_skip` count regressed ({total} > max {max_total})\n"
            f"  Fix: remove newly introduced `# sobelow_skip` comments."
        )

    return errors


def check_ast_grep() -> list[str]:
    sg = shutil.which("sg") or shutil.which("ast-grep")
    if not sg:
        return [
            "[ADR-0004] `sg` (ast-grep) binary not found in PATH\n"
            "  Fix: install ast-grep (`brew install ast-grep` or `npm i -g @ast-grep/cli`)."
        ]
    cfg = ROOT / "guards/ast-grep/sgconfig.yml"
    if not cfg.is_file():
        return [
            "[ADR-0004] Missing guards/ast-grep/sgconfig.yml\n"
            "  Fix: restore guards/ast-grep/sgconfig.yml and guards/ast-grep/rules/*.yml."
        ]
    proc = subprocess.run(
        [sg, "scan", "-c", str(cfg), *site_dirs("assets/js"), "scripts"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        detail = (proc.stdout + "\n" + proc.stderr).strip()
        return [
            f"[ADR-0004] ast-grep structural guard scan failed:\n{detail}\n"
            f"  Fix: resolve every ast-grep error above (never add disable comments)."
        ]
    return []


def check_registry_and_adrs() -> list[str]:
    errors: list[str] = []
    reg_path = ROOT / "golden-paths.json"
    if not reg_path.is_file():
        return [
            "[ADR-0001] Missing golden-paths.json registry at repo root\n"
            "  Fix: restore golden-paths.json with all golden user paths."
        ]

    reg = json.loads(reg_path.read_text(encoding="utf-8"))
    for adr in reg.get("adrs", []):
        if not (ROOT / adr).is_file():
            errors.append(
                f"[ADR-0004] Missing registered ADR {adr}\n"
                f"  Fix: restore {adr} or update golden-paths.json."
            )

    paths = reg.get("paths", [])
    if not paths:
        errors.append("[ADR-0001] golden-paths.json defines 0 paths\n  Fix: register all golden user paths.")

    for item in paths:
        pid = item.get("id", "<unknown>")
        for field in ("formal_spec", "e2e_test", "fuzz_test"):
            target = item.get(field)
            if not target or not (ROOT / target).exists():
                errors.append(
                    f"[ADR-0003] Golden path `{pid}` missing required `{field}` ({target})\n"
                    f"  Fix: create {target} and register it in golden-paths.json."
                )
        for owner in item.get("owners", []):
            if not (ROOT / owner).exists():
                errors.append(
                    f"[ADR-0001] Golden path `{pid}` lists missing owner `{owner}`\n"
                    f"  Fix: update golden-paths.json owners for `{pid}` to match actual files."
                )

    return errors


def git_show(ref: str, rel: str) -> str | None:
    proc = subprocess.run(
        ["git", "show", f"{ref}:{rel}"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    return proc.stdout if proc.returncode == 0 else None


def prior_allowance(fname: str, old: dict[str, int], new: dict[str, int]) -> int:
    # An exact product move (or its reversal) carries its existing allowance once.
    if fname in old:
        return old[fname]
    for product in ("autolaunch", "keyfleet"):
        for namespace in ("regents", "regents_web"):
            suffix = f"lib/{namespace}/{product}/"
            before, after = f"platform/{suffix}", f"platform/{product}/{suffix}"
            for src, dst in ((before, after), (after, before)):
                if fname.startswith(dst):
                    prior = src + fname[len(dst):]
                    if prior not in new and not (ROOT / prior).exists():
                        return old.get(prior, 0)
    return 0


def check_guard_weakening_against_base(base_ref: str) -> list[str]:
    """Fail if protected guard configs were weakened relative to base_ref."""
    errors: list[str] = []

    proc = subprocess.run(
        ["git", "diff", "--name-only", f"{base_ref}...HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        return []
    changed = {ln.strip() for ln in proc.stdout.splitlines() if ln.strip()}

    # Prevent raising sobelow-allowlist.json ceilings
    if "guards/sobelow-allowlist.json" in changed:
        old_raw = git_show(base_ref, "guards/sobelow-allowlist.json")
        if old_raw:
            old_allow = json.loads(old_raw)
            new_allow = json.loads((ROOT / "guards/sobelow-allowlist.json").read_text(encoding="utf-8"))
            if new_allow.get("max_total", 0) > old_allow.get("max_total", 0):
                errors.append(
                    "[ADR-0004] guards/sobelow-allowlist.json raised max_total\n"
                    "  Fix: never increase sobelow_skip baseline; fix the underlying Sobelow warning."
                )
            for fname, new_cnt in new_allow.get("files", {}).items():
                old_cnt = prior_allowance(fname, old_allow.get("files", {}), new_allow["files"])
                if new_cnt > old_cnt:
                    errors.append(
                        f"[ADR-0004] guards/sobelow-allowlist.json increased allowlist for {fname} ({old_cnt} -> {new_cnt})\n"
                        f"  Fix: fix the Sobelow issue in {fname} instead of editing the allowlist."
                    )

    # Prevent dropping paths from golden-paths.json
    if "golden-paths.json" in changed:
        old_raw = git_show(base_ref, "golden-paths.json")
        if old_raw:
            old_ids = {p["id"] for p in json.loads(old_raw).get("paths", [])}
            new_ids = {p["id"] for p in json.loads((ROOT / "golden-paths.json").read_text(encoding="utf-8")).get("paths", [])}
            removed = sorted(old_ids - new_ids)
            if removed:
                errors.append(
                    f"[ADR-0004] golden-paths.json removed golden path(s): {', '.join(removed)}\n"
                    f"  Fix: never drop golden paths without a superseding ADR."
                )

    # Prevent raising @xref_ceiling in regents.precommit.ex
    precommit_rel = "platform/lib/mix/tasks/regents.precommit.ex"
    if precommit_rel in changed:
        old_raw = git_show(base_ref, precommit_rel)
        if old_raw:
            new_raw = (ROOT / precommit_rel).read_text(encoding="utf-8")
            m_old = re.search(r"@xref_ceiling\s+(\d+)", old_raw)
            m_new = re.search(r"@xref_ceiling\s+(\d+)", new_raw)
            if m_old and m_new and int(m_new.group(1)) > int(m_old.group(1)):
                errors.append(
                    f"[ADR-0004] {precommit_rel} raised @xref_ceiling ({m_old.group(1)} -> {m_new.group(1)})\n"
                    f"  Fix: remove the compile-connected edge instead of raising @xref_ceiling."
                )

    # Prevent deleting enabled checks from platform/.credo.exs
    credo_rel = "platform/.credo.exs"
    if credo_rel in changed:
        old_raw = git_show(base_ref, credo_rel)
        if old_raw:
            new_raw = (ROOT / credo_rel).read_text(encoding="utf-8")
            check_re = re.compile(r"\{((?:Credo|ExSlop|CredoAsh|Regents\.Credo)\.[A-Za-z0-9_.]+),")
            old_enabled = set(check_re.findall(old_raw.split("disabled:")[0]))
            new_enabled = set(check_re.findall(new_raw.split("disabled:")[0]))
            removed_checks = sorted(old_enabled - new_enabled)
            if removed_checks:
                errors.append(
                    f"[ADR-0004] {credo_rel} removed enabled Credo check(s): {', '.join(removed_checks)}\n"
                    f"  Fix: keep all enabled Credo checks intact and fix the flagged code."
                )

    # Prevent deleting required steps from .github/workflows/ci.yml
    ci_rel = ".github/workflows/ci.yml"
    if ci_rel in changed:
        old_raw = git_show(base_ref, ci_rel)
        if old_raw:
            new_raw = (ROOT / ci_rel).read_text(encoding="utf-8")
            for required in ("check-guards.py", "check-formal-drift.py", "run-affected-tests.py"):
                if required in old_raw and required not in new_raw:
                    errors.append(
                        f"[ADR-0004] {ci_rel} removed required CI guard `{required}`\n"
                        f"  Fix: restore `{required}` in {ci_rel}."
                    )

    return errors


def _strip_line_comment(line: str, prefix: str) -> str:
    """Strip a trailing comment marker when outside single/double quotes."""
    in_single = False
    in_double = False
    escaped = False
    plen = len(prefix)
    i = 0
    while i < len(line):
        ch = line[i]
        if escaped:
            escaped = False
            i += 1
            continue
        if ch == "\\" and (in_single or in_double):
            escaped = True
            i += 1
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif not in_single and not in_double and line[i : i + plen] == prefix:
            return line[:i]
        i += 1
    return line


def _strip_heex_comments(line: str, in_heex_comment: bool) -> tuple[str, bool]:
    """Strip <%!-- ... --%> HEEx comments on a single line while preserving # text."""
    out: list[str] = []
    i = 0
    n = len(line)
    while i < n:
        if in_heex_comment:
            end = line.find("--%>", i)
            if end == -1:
                return "".join(out), True
            i = end + 4
            in_heex_comment = False
            continue
        start = line.find("<%!--", i)
        if start == -1:
            out.append(line[i:])
            break
        out.append(line[i:start])
        i = start + 5
        in_heex_comment = True
    return "".join(out), in_heex_comment


def _iter_heex_non_comment_lines(text: str):
    """Yield (lineno, line) from a .heex template excluding <%!-- ... --%> comments."""
    in_heex_comment = False
    for lineno, raw in enumerate(text.splitlines(), 1):
        cleaned, in_heex_comment = _strip_heex_comments(raw, in_heex_comment)
        if cleaned.strip():
            yield lineno, cleaned


def _iter_elixir_non_doc_lines(text: str):
    """Yield (lineno, code_line) excluding # comments, HEEx comments, and @moduledoc/@doc strings."""
    in_doc_heredoc = False
    in_text_heredoc = False
    in_heex_heredoc = False
    in_heex_comment = False
    for lineno, raw in enumerate(text.splitlines(), 1):
        stripped = raw.strip()
        if in_doc_heredoc:
            if stripped.startswith('"""') or stripped.endswith('"""'):
                in_doc_heredoc = False
            continue
        if in_text_heredoc:
            if stripped.startswith('"""'):
                in_text_heredoc = False
                in_heex_heredoc = False
                in_heex_comment = False
                continue
            if in_heex_heredoc:
                cleaned, in_heex_comment = _strip_heex_comments(raw, in_heex_comment)
                if cleaned.strip():
                    yield lineno, cleaned
            else:
                yield lineno, raw
            continue
        if stripped.startswith("#"):
            continue
        if re.match(r'^@(?:module)?doc\s+(?:~[sS])?"""', stripped):
            rest = stripped.split('"""', 1)[1]
            if '"""' not in rest:
                in_doc_heredoc = True
            continue
        if re.match(r'^@(?:module)?doc\s+(?:~[sS])?"', stripped):
            continue
        code = _strip_line_comment(raw, "#")
        if code.count('"""') % 2 == 1 and re.search(r'(?:~[A-Za-z])?"""\s*$', code):
            in_text_heredoc = True
            in_heex_heredoc = bool(re.search(r'~H"""\s*$', code))
            in_heex_comment = False
            continue
        yield lineno, code


def _iter_js_non_comment_lines(text: str):
    """Yield (lineno, code_line) excluding // and /* ... */ comments (quote- and template-aware)."""
    in_block = False
    in_template = False
    for lineno, raw in enumerate(text.splitlines(), 1):
        out: list[str] = []
        in_single = False
        in_double = False
        escaped = False
        i = 0
        n = len(raw)
        while i < n:
            ch = raw[i]
            nxt = raw[i + 1] if i + 1 < n else ""
            if in_block:
                if ch == "*" and nxt == "/":
                    in_block = False
                    i += 2
                else:
                    i += 1
                continue
            if escaped:
                out.append(ch)
                escaped = False
                i += 1
                continue
            if in_single or in_double or in_template:
                out.append(ch)
                if ch == "\\":
                    escaped = True
                elif in_single and ch == "'":
                    in_single = False
                elif in_double and ch == '"':
                    in_double = False
                elif in_template and ch == "`":
                    in_template = False
                i += 1
                continue
            if ch == "/" and nxt == "/":
                break
            if ch == "/" and nxt == "*":
                in_block = True
                i += 2
                continue
            if ch == "'":
                in_single = True
            elif ch == '"':
                in_double = True
            elif ch == "`":
                in_template = True
            out.append(ch)
            i += 1
        code = "".join(out)
        if code.strip():
            yield lineno, code


def check_public_copy_jargon() -> list[str]:
    """Reject internal fail-closed systems jargon in public-facing web copy and docs."""
    errors: list[str] = []
    fix_hint = (
        "  Fix: replace internal jargon with plain-English concrete behavior "
        "(e.g. 'blocks requests before sending', 'stops instead of downgrading', "
        "'blocks on error', 'automatic secret blocking')."
    )

    # 1. Public markdown, JSON, text, HTML, XML, and YAML docs/changelogs/blogs
    public_files = iter_tracked_or_existing(
        ["README.md", "CHANGELOG.md", "platform/priv/public", "blog", "platform/autolaunch/priv/public", "platform/keyfleet/priv/public"],
        (".md", ".json", ".txt", ".html", ".xml", ".yaml", ".yml"),
    )
    for p in public_files:
        rel = p.relative_to(ROOT).as_posix()
        text = p.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            if PUBLIC_COPY_JARGON_RE.search(line):
                errors.append(
                    f"[PUBLIC-COPY] Internal jargon forbidden in public document at {rel}:{lineno}\n"
                    f"  Line: {line.strip()[:140]}\n"
                    f"{fix_hint}"
                )

    # 2. User-facing Elixir web modules and HEEx templates (excluding #/HEEx comments & @moduledoc/@doc)
    for p in iter_tracked_or_existing(site_dirs("lib/regents_web"), (".ex", ".heex")):
        rel = p.relative_to(ROOT).as_posix()
        text = p.read_text(encoding="utf-8", errors="replace")
        lines = (
            _iter_heex_non_comment_lines(text)
            if p.suffix == ".heex"
            else _iter_elixir_non_doc_lines(text)
        )
        for lineno, line in lines:
            if PUBLIC_COPY_JARGON_RE.search(line):
                errors.append(
                    f"[PUBLIC-COPY] Internal jargon forbidden in web UI/copy at {rel}:{lineno}\n"
                    f"  Line: {line.strip()[:140]}\n"
                    f"{fix_hint}"
                )

    # 3. Frontend WebMCP/UI strings (excluding JS/TS comments)
    for p in iter_tracked_or_existing(site_dirs("assets/js"), (".ts", ".tsx", ".js", ".mjs", ".cjs")):
        rel = p.relative_to(ROOT).as_posix()
        text = p.read_text(encoding="utf-8", errors="replace")
        for lineno, line in _iter_js_non_comment_lines(text):
            if PUBLIC_COPY_JARGON_RE.search(line):
                errors.append(
                    f"[PUBLIC-COPY] Internal jargon forbidden in frontend UI/WebMCP copy at {rel}:{lineno}\n"
                    f"  Line: {line.strip()[:140]}\n"
                    f"{fix_hint}"
                )

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify unbypassable ADR-0004 guards.")
    parser.add_argument("--base", default=None, help="Optional git base ref for guard-weakening diff checks")
    parser.add_argument("--skip-registry-files", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()

    errors: list[str] = []
    errors.extend(check_disable_and_skip_comments())
    errors.extend(check_sobelow_ratchet())
    errors.extend(check_ast_grep())
    errors.extend(check_public_copy_jargon())
    if not args.skip_registry_files:
        errors.extend(check_registry_and_adrs())
    if args.base:
        errors.extend(check_guard_weakening_against_base(args.base))

    if errors:
        print(f"GUARD CHECK FAILED ({len(errors)} violation(s)):\n", file=sys.stderr)
        for err in errors:
            print(err + "\n", file=sys.stderr)
        return 1

    print(
        "GUARDS_OK: 0 disable comments, 0 skipped tests, 0 bypass flags, "
        "0 public-copy jargon leaks, ast-grep & sobelow ratchet clean."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
