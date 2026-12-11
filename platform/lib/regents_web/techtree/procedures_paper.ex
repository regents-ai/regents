defmodule RegentsWeb.Techtree.ProceduresPaper do
  @moduledoc """
  Committed source artifacts for the Techtree + Uplift Factory Experimental
  Procedures Paper served at `/techtree/procedures` (`.pdf`, `.tex`, `.md`).

  Tracks the compiled 8-page PDF (v4 — Coupled Skill + Environment Uplift,
  100M→1M clean-room blueprint + live self-meta-test, and Appendix A),
  canonical LaTeX source, and faithful Markdown edition under
  `priv/techtree/procedures/` via `Application.app_dir(:regents, ...)`. Large
  payloads are read from `priv/` on demand (or streamed via `send_file/3`)
  rather than embedded in the BEAM literal pool.
  """

  @rel_dir "priv/techtree/procedures"
  @pdf_file "techtree_uplift_whitepaper.pdf"
  @tex_file "techtree_uplift_whitepaper.tex"
  @md_file "techtree_uplift_whitepaper.md"

  @compile_pdf_path Application.app_dir(:regents, Path.join(@rel_dir, @pdf_file))
  @compile_tex_path Application.app_dir(:regents, Path.join(@rel_dir, @tex_file))
  @compile_md_path Application.app_dir(:regents, Path.join(@rel_dir, @md_file))

  @external_resource @compile_pdf_path
  @external_resource @compile_tex_path
  @external_resource @compile_md_path

  pdf_bytes_bin = File.read!(@compile_pdf_path)
  @pdf_bytes byte_size(pdf_bytes_bin)
  @pdf_sha256 :crypto.hash(:sha256, pdf_bytes_bin) |> Base.encode16(case: :lower)
  @latex_lines @compile_tex_path |> File.read!() |> String.split("\n") |> length()
  @markdown_lines @compile_md_path |> File.read!() |> String.split("\n") |> length()

  @title "Techtree + Uplift Factory: Co-Evolving Agent Skills and Evaluation Environments"
  @subtitle "Coupled Skill + Env Uplift, Decoupled Frontier Optimization (GEPA & SkillOpt), Zero-Case Environment Synthesis, 100M→1M Clean-Room Distillation, and Multi-Lane Empirical Results (Campaigns 1–13, Yukon mlx.fast, and VRC)"
  @description "Eight-page technical whitepaper (v4) centered on Coupled Skill + Environment Uplift: decoupled frontier optimization (GEPA Pareto + Microsoft SkillOpt), zero-case Skill2Env synthesis, Campaign 13 arenas, live self-meta-test of the techtree-uplift-1m-blueprint Skill (34.7% -> 84.7% -> 100.0%), Appendix A 1M-token clean-room guide, Campaigns 1–12, Yukon mlx.fast, and Vercel Racing League."

  @doc "Runtime filesystem path to the compiled 6-page PDF under `priv/`."
  @spec pdf_path() :: String.t()
  def pdf_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @pdf_file))

  @doc "Runtime filesystem path to the canonical LaTeX source under `priv/`."
  @spec tex_path() :: String.t()
  def tex_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @tex_file))

  @doc "Runtime filesystem path to the Markdown edition under `priv/`."
  @spec md_path() :: String.t()
  def md_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @md_file))

  @doc "Exact bytes of the compiled 6-page PDF."
  # Path is fixed to the committed priv/techtree/procedures/ asset; no request input reaches File.read!/1.
  # sobelow_skip ["Traversal.FileModule"]
  @spec pdf_binary() :: binary()
  def pdf_binary, do: File.read!(pdf_path())

  @doc "Canonical LaTeX source (`.tex`)."
  # sobelow_skip ["Traversal.FileModule"]
  @spec latex() :: String.t()
  def latex, do: File.read!(tex_path())

  @doc "Complete Markdown edition (`.md`)."
  # sobelow_skip ["Traversal.FileModule"]
  @spec markdown() :: String.t()
  def markdown, do: File.read!(md_path())

  @doc "Rendered HTML for the Markdown view."
  @spec rendered_html() :: String.t()
  def rendered_html do
    {html, _toc} = RegentBlog.markdown(markdown())
    html
  end

  @doc "Short SEO and social description for `/techtree/procedures`."
  @spec description() :: String.t()
  def description, do: @description

  @doc "Immutable paper metadata for the page header and receipts strip."
  @spec metadata() :: map()
  def metadata do
    %{
      title: @title,
      subtitle: @subtitle,
      pages: 8,
      published_on: ~D[2026-12-11],
      pdf_bytes: @pdf_bytes,
      pdf_kb: round(@pdf_bytes / 1024),
      pdf_sha256: @pdf_sha256,
      pdf_sha256_short: String.slice(@pdf_sha256, 0, 12),
      latex_lines: @latex_lines,
      markdown_lines: @markdown_lines,
      pdf_filename: "techtree-experimental-procedures-paper.pdf",
      tex_filename: "techtree-experimental-procedures-paper.tex",
      md_filename: "techtree-experimental-procedures-paper.md"
    }
  end
end
