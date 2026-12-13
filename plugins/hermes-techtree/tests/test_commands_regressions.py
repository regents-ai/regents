"""Regression tests for slash parsing, terminal demo exit codes, and run defaults.

Covers:
- R17: quote-aware slash argument tokenization (e.g., quoted proof paths with spaces).
- R18: terminal `hermes techtree demo` nonzero exit status when preparation fails.
- R19: newer unstarted draft demo must not shadow an older active run.
"""

from __future__ import annotations

import argparse
import contextlib
import importlib
import importlib.util
import io
import sys
import unittest
from collections.abc import Callable, Mapping, Sequence
from datetime import UTC, datetime
from pathlib import Path
from typing import TYPE_CHECKING, Any

PACKAGE_NAME = "techtree_hermes"
PLUGIN_ROOT = Path(__file__).resolve().parents[1]

if TYPE_CHECKING:
    from ..cli.release import load_embedded_release_core, release_core_digest
    from ..host.commands import (
        _run_argument,
        build_cli_verbs,
        handle_slash_command,
        parse_slash_args,
    )
    from ..host.state import SessionStore
    from ..services.approvals import InstallPlanStore
    from ..services.assets import ReleaseSkillProvider
    from ..services.container import PluginServices
    from ..services.models import DemoSessionState, DemoStage
else:

    def _ensure_plugin_package() -> None:
        if PACKAGE_NAME not in sys.modules:
            spec = importlib.util.spec_from_file_location(
                PACKAGE_NAME,
                PLUGIN_ROOT / "__init__.py",
                submodule_search_locations=[str(PLUGIN_ROOT)],
            )
            if spec is None or spec.loader is None:
                raise ImportError(f"no plugin package at {PLUGIN_ROOT}")
            module = importlib.util.module_from_spec(spec)
            sys.modules[PACKAGE_NAME] = module
            try:
                spec.loader.exec_module(module)
            except BaseException:
                del sys.modules[PACKAGE_NAME]
                raise

    _ensure_plugin_package()
    _commands = importlib.import_module(f"{PACKAGE_NAME}.host.commands")
    _state = importlib.import_module(f"{PACKAGE_NAME}.host.state")
    _release = importlib.import_module(f"{PACKAGE_NAME}.cli.release")
    _approvals = importlib.import_module(f"{PACKAGE_NAME}.services.approvals")
    _assets = importlib.import_module(f"{PACKAGE_NAME}.services.assets")
    _container = importlib.import_module(f"{PACKAGE_NAME}.services.container")
    _models = importlib.import_module(f"{PACKAGE_NAME}.services.models")

    _run_argument = _commands._run_argument
    build_cli_verbs = _commands.build_cli_verbs
    handle_slash_command = _commands.handle_slash_command
    parse_slash_args = _commands.parse_slash_args
    SessionStore = _state.SessionStore
    load_embedded_release_core = _release.load_embedded_release_core
    release_core_digest = _release.release_core_digest
    InstallPlanStore = _approvals.InstallPlanStore
    ReleaseSkillProvider = _assets.ReleaseSkillProvider
    PluginServices = _container.PluginServices
    DemoSessionState = _models.DemoSessionState
    DemoStage = _models.DemoStage


RUN_ID_ACTIVE = "run_0123456789abcdef0123456789abcdef"
RUN_ID_NEWER_ACTIVE = "run_fedcba9876543210fedcba9876543210"
RUN_ID_EXPLICIT = "run_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
DRAFT_ID = "draft_0123456789abcdef0123456789abcdef"
POLICY_DIGEST = "sha256:" + "1" * 64


class _StubBridge:
    def __init__(
        self,
        *,
        release_result: Mapping[str, Any] | None = None,
        handler: Callable[[Sequence[str]], dict[str, Any]] | None = None,
    ) -> None:
        self._release_result = dict(
            release_result
            or {
                "compatible": True,
                "mismatches": [],
                "installed": {},
            }
        )
        self._handler = handler
        self.calls: list[list[str]] = []

    def invoke(self, arguments: Sequence[str]) -> dict[str, Any]:
        argv = list(arguments)
        self.calls.append(argv)
        if self._handler is not None:
            return self._handler(argv)
        return {"ok": True}

    def invoke_human(self, arguments: Sequence[str]) -> int:
        self.calls.append(list(arguments))
        return 0

    def verify_release(self, release_core: Any) -> dict[str, Any]:
        return dict(self._release_result)


def _make_services(
    bridge: _StubBridge, sessions: SessionStore | None = None
) -> PluginServices:
    release_core = load_embedded_release_core(PLUGIN_ROOT)
    return PluginServices(
        ctx=None,
        root=PLUGIN_ROOT,
        release_core=release_core,
        release_core_digest=release_core_digest(release_core),
        bridge=bridge,  # type: ignore[arg-type]
        plans=InstallPlanStore(),
        sessions=sessions if sessions is not None else SessionStore(),
        assets=ReleaseSkillProvider(),
    )


def _session(
    demo_id: str,
    *,
    stage: DemoStage,
    first_run_id: str | None,
    first_draft_id: str | None = DRAFT_ID,
) -> DemoSessionState:
    return DemoSessionState(
        demo_id=demo_id,
        release_core_digest="sha256:" + "0" * 64,
        climb_reference="hello-world@1",
        stage=stage,
        first_draft_id=first_draft_id,
        first_run_id=first_run_id,
        first_proof_path=None,
        source_skill_v1_digest=None,
        updated_at=datetime.now(UTC).isoformat(),
    )


class TestSlashParsingR17(unittest.TestCase):
    def test_parse_slash_args_preserves_quoted_paths_with_spaces(self) -> None:
        self.assertEqual(
            parse_slash_args('verify "/tmp/my proof.zip"'),
            ("verify", ["/tmp/my proof.zip"]),
        )
        self.assertEqual(
            parse_slash_args("verify '/tmp/my proof.zip'"),
            ("verify", ["/tmp/my proof.zip"]),
        )
        self.assertEqual(
            parse_slash_args("verify /tmp/proof.zip"),
            ("verify", ["/tmp/proof.zip"]),
        )
        self.assertEqual(
            parse_slash_args(r"verify /tmp/my\ proof.zip"),
            ("verify", ["/tmp/my proof.zip"]),
        )

    def test_parse_slash_args_handles_unmatched_quotes_and_blank_tokens(self) -> None:
        self.assertEqual(
            parse_slash_args('verify "/tmp/unclosed'),
            ("verify", ['"/tmp/unclosed']),
        )
        self.assertEqual(parse_slash_args('verify "   "'), ("verify", []))
        self.assertEqual(parse_slash_args("verify '  '"), ("verify", []))

    def test_slash_verify_passes_unquoted_paths_with_spaces_to_bridge(self) -> None:
        cases = [
            ('verify "/tmp/my proof.zip"', "/tmp/my proof.zip"),
            ("verify '/tmp/my proof.zip'", "/tmp/my proof.zip"),
            ("verify /tmp/proof.zip", "/tmp/proof.zip"),
        ]
        for raw, expected_path in cases:
            with self.subTest(raw=raw):
                bridge = _StubBridge(
                    handler=lambda _argv: {
                        "ok": True,
                        "checks": ["sig", "digest"],
                        "next_steps": [],
                    }
                )
                services = _make_services(bridge)
                out = handle_slash_command(raw, services)
                self.assertEqual(bridge.calls, [["proof", "verify", expected_path]])
                self.assertIn(f"Proof for {expected_path}: verified", out)

    def test_slash_verify_invalid_bundle_quotes_path_in_terminal_hint(self) -> None:
        bridge = _StubBridge(
            handler=lambda _argv: {
                "error": {
                    "code": "proof_bundle_invalid",
                    "message": "signature mismatch",
                },
                "next_steps": [],
            }
        )
        services = _make_services(bridge)
        out = handle_slash_command('verify "/tmp/my proof.zip"', services)
        self.assertEqual(bridge.calls, [["proof", "verify", "/tmp/my proof.zip"]])
        self.assertIn("Proof for /tmp/my proof.zip: did not verify.", out)
        self.assertIn("regents techtree proof verify '/tmp/my proof.zip'", out)


class TestTerminalDemoExitStatusR18(unittest.TestCase):
    def test_cli_demo_returns_nonzero_when_blocked_by_release_mismatch(self) -> None:
        bridge = _StubBridge(
            release_result={
                "compatible": False,
                "mismatches": ["release_id differs"],
                "installed": {},
            }
        )
        services = _make_services(bridge)
        demo_verb = build_cli_verbs(services)["demo"]

        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            exit_code = demo_verb.handler(argparse.Namespace())

        rendered = stdout.getvalue()
        self.assertEqual(exit_code, 1)
        self.assertIn("Techtree Hello World cannot start yet:", rendered)
        self.assertIn("different release", rendered)
        self.assertIn("release_id differs", rendered)

    def test_cli_demo_returns_nonzero_when_doctor_blocks_preparation(self) -> None:
        bridge = _StubBridge(
            handler=lambda argv: (
                {
                    "error": {
                        "code": "environment_not_ready",
                        "message": "Docker daemon is not running.",
                        "details": {
                            "blocking_failures": [
                                {
                                    "id": "docker",
                                    "label": "Docker",
                                    "detail": "Docker daemon is not running.",
                                }
                            ]
                        },
                    }
                }
                if argv == ["doctor"]
                else {"ok": True}
            )
        )
        services = _make_services(bridge)
        demo_verb = build_cli_verbs(services)["demo"]

        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            exit_code = demo_verb.handler(argparse.Namespace())

        rendered = stdout.getvalue()
        self.assertEqual(exit_code, 1)
        self.assertIn("Techtree Hello World cannot start yet:", rendered)
        self.assertIn("not ready to run a Climb", rendered)

    def test_cli_demo_returns_zero_when_preparation_succeeds(self) -> None:
        release_core = load_embedded_release_core(PLUGIN_ROOT)
        intro_ref = release_core.intro_climb_reference
        starter_digest = release_core.climbs[intro_ref].starter_skill_digest

        def handle_bridge(argv: Sequence[str]) -> dict[str, Any]:
            if argv == ["doctor"]:
                return {"ok": True, "checks": [], "blocking_failures": []}
            if list(argv) == ["skill", "starter", "--climb", intro_ref]:
                return {
                    "ok": True,
                    "climb_reference": intro_ref,
                    "skill_root_digest": starter_digest,
                    "skill_path": "/tmp/starter-skill",
                    "candidate_label": "starter-v1",
                }
            if list(argv) == ["climb", "show", intro_ref]:
                return {"ok": True, "reference": intro_ref}
            if list(argv[:3]) == ["climb", "prepare", intro_ref]:
                return {
                    "ok": True,
                    "draft_id": DRAFT_ID,
                    "draft_digest": "sha256:" + "2" * 64,
                    "data_policy_digest": POLICY_DIGEST,
                    "campaign_spec_digest": "sha256:" + "3" * 64,
                    "skill_root_digest": starter_digest,
                    "estimated_episodes": 8,
                    "campaign_maximum_usd": 1.25,
                }
            raise AssertionError(f"unexpected bridge invocation: {argv}")

        bridge = _StubBridge(handler=handle_bridge)
        services = _make_services(bridge)
        demo_verb = build_cli_verbs(services)["demo"]

        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            exit_code = demo_verb.handler(argparse.Namespace())

        rendered = stdout.getvalue()
        self.assertEqual(exit_code, 0)
        self.assertIn("Prepared Techtree Hello World", rendered)
        self.assertIn(f"Draft: {DRAFT_ID}", rendered)
        self.assertIn("Episodes to run: 8", rendered)


class TestDefaultRunResolutionR19(unittest.TestCase):
    def test_newer_unstarted_draft_does_not_hide_older_active_run(self) -> None:
        sessions = SessionStore()
        sessions.save(
            _session(
                "demo_older_active",
                stage=DemoStage.FIRST_RUN_ACTIVE,
                first_run_id=RUN_ID_ACTIVE,
            )
        )
        sessions.save(
            _session(
                "demo_newer_draft",
                stage=DemoStage.FIRST_DRAFT_PREPARED,
                first_run_id=None,
            )
        )

        bridge = _StubBridge(
            handler=lambda argv: (
                {
                    "ok": True,
                    "phase": "running",
                    "terminal": False,
                    "result_available": False,
                }
                if argv[:2] == ["run", "status"]
                else {"ok": True, "checks": ["sig"], "next_steps": []}
            )
        )
        services = _make_services(bridge, sessions=sessions)

        self.assertEqual(_run_argument(services, []), RUN_ID_ACTIVE)

        status_out = handle_slash_command("status", services)
        self.assertIn(f"Run {RUN_ID_ACTIVE}: running", status_out)
        self.assertEqual(bridge.calls[0], ["run", "status", RUN_ID_ACTIVE])

        bridge.calls.clear()
        verify_out = handle_slash_command("verify", services)
        self.assertEqual(bridge.calls, [["proof", "verify", RUN_ID_ACTIVE]])
        self.assertIn(f"Proof for {RUN_ID_ACTIVE}: verified", verify_out)

    def test_blank_latest_first_run_id_falls_back_to_most_recent_active_run(
        self,
    ) -> None:
        sessions = SessionStore()
        sessions.save(
            _session(
                "demo_first_active",
                stage=DemoStage.FIRST_RUN_ACTIVE,
                first_run_id=RUN_ID_ACTIVE,
            )
        )
        sessions.save(
            _session(
                "demo_second_active",
                stage=DemoStage.FIRST_RUN_ACTIVE,
                first_run_id=RUN_ID_NEWER_ACTIVE,
            )
        )
        sessions.save(
            _session(
                "demo_blank_draft",
                stage=DemoStage.FIRST_DRAFT_PREPARED,
                first_run_id="   ",
            )
        )
        services = _make_services(_StubBridge(), sessions=sessions)
        self.assertEqual(_run_argument(services, []), RUN_ID_NEWER_ACTIVE)

    def test_explicit_argument_and_draft_only_session_behavior(self) -> None:
        sessions = SessionStore()
        sessions.save(
            _session(
                "demo_only_draft",
                stage=DemoStage.FIRST_DRAFT_PREPARED,
                first_run_id=None,
            )
        )
        services = _make_services(_StubBridge(), sessions=sessions)

        self.assertIsNone(_run_argument(services, []))
        self.assertEqual(_run_argument(services, [RUN_ID_EXPLICIT]), RUN_ID_EXPLICIT)
        self.assertIn("No run to report on.", handle_slash_command("status", services))


if __name__ == "__main__":
    unittest.main()
