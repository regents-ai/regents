#!/usr/bin/env python3
"""Unit tests for scripts/run-affected-tests.py and golden-paths.json (R28)."""

from __future__ import annotations

import json
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNNER = ROOT / "scripts" / "run-affected-tests.py"


def _dry_run(*files: str) -> dict:
    proc = subprocess.run(
        [sys.executable, str(RUNNER), "--files", *files, "--dry-run"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(proc.stdout)


class TestRunAffectedTestsR28(unittest.TestCase):
    def test_assets_and_siwa_control_are_mapped_and_not_fast_noop(self) -> None:
        plan = _dry_run(
            "platform/assets/js/hooks/cloak_stage.ts",
            "platform/lib/regents/siwa_control/tokens.ex",
        )
        self.assertFalse(plan["fast_noop"])
        self.assertTrue(plan["full_run"])
        self.assertEqual(plan["unmapped_runtime_files"], [])
        self.assertGreater(len(plan["affected_paths"]), 0)
        self.assertGreater(len(plan["test_files"]), 0)

    def test_siwa_control_maps_to_auth_session_path(self) -> None:
        plan = _dry_run("platform/lib/regents/siwa_control/tokens.ex")
        self.assertFalse(plan["fast_noop"])
        self.assertFalse(plan["full_run"])
        self.assertEqual(plan["affected_paths"], ["auth-session"])
        self.assertEqual(plan["unmapped_runtime_files"], [])
        self.assertIn(
            "test/regents/siwa/siwa_control_retry_after_test.exs",
            plan["test_files"],
        )

    def test_unmapped_runtime_module_triggers_conservative_fallback(self) -> None:
        target = "platform/lib/some_unmapped_runtime_module.ex"
        plan = _dry_run(target)
        self.assertFalse(plan["fast_noop"])
        self.assertTrue(plan["full_run"])
        self.assertEqual(plan["unmapped_runtime_files"], [target])
        self.assertEqual(len(plan["affected_paths"]), 8)
        self.assertGreater(len(plan["test_files"]), 0)

    def test_mixed_mapped_and_unmapped_runtime_triggers_conservative_fallback(
        self,
    ) -> None:
        unmapped = "platform/lib/some_unmapped_runtime_module.ex"
        plan = _dry_run("platform/lib/regents/siwa_control/tokens.ex", unmapped)
        self.assertFalse(plan["fast_noop"])
        self.assertTrue(plan["full_run"])
        self.assertEqual(plan["unmapped_runtime_files"], [unmapped])
        self.assertEqual(len(plan["affected_paths"]), 8)

    def test_docs_only_change_remains_fast_noop(self) -> None:
        plan = _dry_run("docs/some-note.md")
        self.assertTrue(plan["fast_noop"])
        self.assertFalse(plan["full_run"])
        self.assertEqual(plan["affected_paths"], [])
        self.assertEqual(plan["test_files"], [])
        self.assertEqual(plan["unmapped_runtime_files"], [])

    def test_editorial_and_non_executable_files_remain_fast_noop(self) -> None:
        plan = _dry_run(
            "README.md",
            "CHANGELOG.md",
            "LICENSE",
            "blog/regents-labs-today/post.md",
            "blog/regents-labs-today/cover.png",
        )
        self.assertTrue(plan["fast_noop"])
        self.assertFalse(plan["full_run"])
        self.assertEqual(plan["unmapped_runtime_files"], [])

    def test_executable_script_under_docs_and_platform_priv_not_fast_noop(
        self,
    ) -> None:
        for path in (
            "docs/helper.sh",
            "platform/priv/repo/migrations/20261213_add_col.exs",
            "plugins/hermes-techtree/host/commands.py",
        ):
            with self.subTest(path=path):
                plan = _dry_run(path)
                self.assertFalse(plan["fast_noop"])
                self.assertTrue(plan["full_run"])
                self.assertEqual(plan["unmapped_runtime_files"], [path])

    def test_protected_adr_still_forces_full_run(self) -> None:
        plan = _dry_run("docs/adr/0001-one-canonical-golden-path.md")
        self.assertFalse(plan["fast_noop"])
        self.assertTrue(plan["full_run"])
        self.assertEqual(plan["unmapped_runtime_files"], [])


if __name__ == "__main__":
    unittest.main()
