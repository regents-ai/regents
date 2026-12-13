defmodule RegentsWeb.Techtree.ProceduresPaper do
  @moduledoc """
  Committed source artifacts for the Techtree + Uplift Factory Experimental
  Procedures Paper served at `/techtree/procedures` (`.pdf`, `.tex`, `.md`).

  Tracks the compiled 9-page PDF (v5.0 — Campaign 14 multi-tier Skill benchmark
  plus Coupled Skill + Environment Uplift), canonical LaTeX source, and faithful
  Markdown edition under `priv/techtree/procedures/` via
  `Application.app_dir(:regents, ...)`. Payloads are read from `priv/` on demand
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
  md_source = File.read!(@compile_md_path)
  {md_html, _toc} = RegentBlog.markdown(md_source)

  @rendered_html md_html
                 |> Floki.parse_fragment!()
                 |> Floki.attr("table", "class", fn _ -> "results-ledger" end)
                 |> Floki.raw_html()
  @rendered_html_safe Phoenix.HTML.raw(@rendered_html)

  @pdf_bytes byte_size(pdf_bytes_bin)
  @pdf_sha256 :crypto.hash(:sha256, pdf_bytes_bin) |> Base.encode16(case: :lower)
  @latex_lines @compile_tex_path |> File.read!() |> String.split("\n") |> length()
  @markdown_lines md_source |> String.split("\n") |> length()

  @title "Techtree + Uplift Factory: Co-Evolving Agent Skills and Evaluation Environments"
  @subtitle "Campaign 14 compares 16 Skills from skills.sh on the same 76 held-out tasks across Frontier, Cloak and Mobile."
  @description "Techtree whitepaper v5.0 compares 16 Skills on the same 76 tasks across three tiers. Campaign 14 produced 48 exported files with 33 byte-distinct texts. Read the PDF, Markdown or LaTeX."

  @doc "Runtime filesystem path to the compiled PDF under `priv/`."
  @spec pdf_path() :: String.t()
  def pdf_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @pdf_file))

  @doc "Runtime filesystem path to the canonical LaTeX source under `priv/`."
  @spec tex_path() :: String.t()
  def tex_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @tex_file))

  @doc "Runtime filesystem path to the Markdown edition under `priv/`."
  @spec md_path() :: String.t()
  def md_path, do: Application.app_dir(:regents, Path.join(@rel_dir, @md_file))

  @doc "Exact bytes of the compiled PDF."
  @spec pdf_binary() :: binary()
  def pdf_binary, do: read_committed!(pdf_path())

  @doc "Canonical LaTeX source (`.tex`)."
  @spec latex() :: String.t()
  def latex, do: read_committed!(tex_path())

  @doc "Complete Markdown edition (`.md`)."
  @spec markdown() :: String.t()
  def markdown, do: read_committed!(md_path())

  @doc "Rendered HTML string for the Markdown view."
  @spec rendered_html() :: String.t()
  def rendered_html, do: @rendered_html

  @doc "Rendered HTML wrapped as Phoenix.HTML.safe from the committed Markdown asset."
  @spec rendered_html_safe() :: Phoenix.HTML.safe()
  def rendered_html_safe, do: @rendered_html_safe

  @doc "Short SEO and social description for `/techtree/procedures`."
  @spec description() :: String.t()
  def description, do: @description

  @doc "Immutable paper metadata for the page header and receipts strip."
  @spec metadata() :: map()
  def metadata do
    %{
      title: @title,
      subtitle: @subtitle,
      pages: 9,
      published_on: ~D[2026-12-12],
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

  defp read_committed!(path) do
    case :file.read_file(path) do
      {:ok, binary} -> binary
      {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: path
    end
  end
end
