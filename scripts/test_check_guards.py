#!/usr/bin/env python3
"""Unit tests for public-copy jargon detection in scripts/check-guards.py."""

from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def load_check_guards():
    spec = importlib.util.spec_from_file_location("check_guards", ROOT / "scripts/check-guards.py")
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class PublicCopyJargonGuardTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.mod = load_check_guards()

    def test_elixir_filter_ignores_comments_and_docstrings_but_catches_user_strings(self) -> None:
        sample = '''
defmodule Demo do
  @moduledoc """
  Internal fail-closed engineering docstring.
  """
  @doc "Internal fail closed doc."
  # Inline fail-closed comment
  def safe, do: :ok # trailing fails closed comment
  def bad_ui, do: "Opt-in fail-closed Neural PII"
  def bad_phrase, do: "Failing closed on error"
  def bad_hash_in_str, do: "Prefix # fail-closed inside string"
  def render(assigns) do
    ~H"""
    <%!-- Internal fail-closed HEEx comment --%>
    <p>Rule #1: opt-in fail-closed check</p>
    """
  end
  def md_heredoc do
    """
    # Heading with fail-closed leak
    """
  end
  def single_heredoc, do: ~S"""inline fail-closed"""
end
'''
        hits = [
            (ln, code)
            for ln, code in self.mod._iter_elixir_non_doc_lines(sample)
            if self.mod.PUBLIC_COPY_JARGON_RE.search(code)
        ]
        self.assertEqual(len(hits), 6, f"expected 6 Elixir catches, got {hits}")

    def test_js_filter_ignores_comments_but_catches_string_literals(self) -> None:
        sample = """
// fail-closed comment
/* multi-line
   fails closed
*/
const ok = "strict verification"; // fail-closed trailing
const glob = "docs/*"; const badAfterGlob = "fail-closed after glob";
const bad1 = "Optional fail-closed SHA-256";
const bad2 = `https://example.com /* not a comment */ fail closed`;
"""
        hits = [
            (ln, code)
            for ln, code in self.mod._iter_js_non_comment_lines(sample)
            if self.mod.PUBLIC_COPY_JARGON_RE.search(code)
        ]
        self.assertEqual(len(hits), 3, f"expected 3 JS catches, got {hits}")

    def test_heex_filter_ignores_heex_comments_but_catches_hash_text(self) -> None:
        sample = """
<%!-- single-line fail-closed comment --%>
<%!--
  multi-line fails closed comment
--%>
<p>Step #1: opt-in fail-closed check</p>
<span><!-- visible --> Failing closed here</span>
"""
        hits = [
            (ln, code)
            for ln, code in self.mod._iter_heex_non_comment_lines(sample)
            if self.mod.PUBLIC_COPY_JARGON_RE.search(code)
        ]
        self.assertEqual(len(hits), 2, f"expected 2 HEEx catches, got {hits}")

    def test_repo_public_surfaces_have_zero_jargon_violations(self) -> None:
        errors = self.mod.check_public_copy_jargon()
        self.assertEqual(errors, [], "\n".join(errors))


if __name__ == "__main__":
    unittest.main()
