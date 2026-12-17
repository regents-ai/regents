defmodule Mix.Tasks.Regents.CheckLinks do
  @shortdoc "Walk internal links across templates, Docs.Pages, and priv markdown"
  @moduledoc """
  Verifies that internal links across `lib/regents_web`, `RegentsWeb.Docs.Pages`,
  and published `priv/**/*.md` documents resolve to a registered `RegentsWeb.Router`
  route, a valid `/docs/...` page, or a served static asset.

  ## Usage

      mix regents.check_links
  """

  use Boundary, classify_to: RegentsWeb
  use Mix.Task

  @origin "https://regents.sh"
  @static_mounts [
    {"/math/assets/", "priv/math/assets"},
    {"/patchbay/videos/", "priv/patchbay/videos"},
    {"/patchbay/data/", "priv/patchbay/data"}
  ]
  @autolaunch_rewrites [
    {"{{origin}}/how-it-works", "#{@origin}/autolaunch/how-it-works"},
    {"{{origin}}/about", "#{@origin}/autolaunch/about"},
    {"{{origin}}/privacy", "#{@origin}/autolaunch/privacy"},
    {"{{origin}}/terms", "#{@origin}/autolaunch/terms"},
    {"{{origin}}/changelog", "#{@origin}/autolaunch/changelog"},
    {"{{origin}}/stocks", "#{@origin}/autolaunch/stocks"}
  ]

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("compile")

    failures =
      check_templates() ++
        check_docs_pages() ++
        check_priv_markdown()

    failures = Enum.uniq(failures)

    if failures == [] do
      Mix.shell().info("check_links: all internal template, docs, and markdown links resolved.")
    else
      Mix.shell().error("check_links: found #{length(failures)} broken internal link(s):")

      for {kind, source, dest} <- Enum.sort(failures) do
        Mix.shell().error("  [#{kind}] #{source} -> #{dest}")
      end

      Mix.raise("Broken internal links detected")
    end
  end

  defp check_templates do
    pat =
      ~r/(?:href|navigate|patch)\s*=\s*"(\/[^"{}#]*)"|(?:href|url):\s*"((?:https:\/\/regents\.sh)?\/[^"{}#\s]*)"/

    ~w(lib autolaunch/lib keyfleet/lib)
    |> Enum.flat_map(&Path.wildcard("#{&1}/regents_web/**/*.{ex,heex}"))
    |> Enum.flat_map(&check_template_file(&1, pat))
  end

  defp check_template_file(file, pat) do
    file
    |> File.read!()
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.flat_map(&check_template_line(file, &1, pat))
  end

  defp check_template_line(file, {line, idx}, pat) do
    if String.starts_with?(String.trim_leading(line), "#") do
      []
    else
      pat
      |> Regex.scan(line)
      |> Enum.flat_map(fn matches ->
        raw = Enum.find(Enum.drop(matches, 1), &(&1 != ""))
        check_target("#{file}:#{idx}", raw)
      end)
    end
  end

  defp check_docs_pages do
    RegentsWeb.Docs.Pages.all()
    |> Enum.flat_map(fn page ->
      body = extract_doc_text(page) |> String.replace("{{origin}}", @origin)

      ~r/(?:\]\(|href=")([^")\s]+)/
      |> Regex.scan(body)
      |> Enum.flat_map(fn [_, raw] -> check_target(page.path, raw) end)
    end)
  end

  defp check_priv_markdown do
    "priv/**/*.md"
    |> Path.wildcard()
    |> Enum.flat_map(&check_markdown_file/1)
  end

  defp check_markdown_file(file) do
    raw_text = File.read!(file)

    if draft_markdown?(raw_text) do
      []
    else
      body = expand_markdown_origin(file, raw_text)

      ~r/(?:\]\(|href=")([^")\s]+)/
      |> Regex.scan(body)
      |> Enum.flat_map(fn [_, raw] -> check_target(file, raw) end)
    end
  end

  defp draft_markdown?(text), do: Regex.match?(~r/\A---\s*\n[\s\S]*?^draft:\s*true\b/m, text)

  defp expand_markdown_origin("priv/autolaunch/public/" <> _rest, text) do
    Enum.reduce(@autolaunch_rewrites, text, fn {from, to}, acc ->
      String.replace(acc, from, to)
    end)
    |> String.replace("{{origin}}", @origin)
  end

  defp expand_markdown_origin(_file, text), do: String.replace(text, "{{origin}}", @origin)

  defp extract_doc_text(%{source: {:file, md}}), do: md
  defp extract_doc_text(%{source: {:fun, fun}}) when is_function(fun, 0), do: to_string(fun.())
  defp extract_doc_text(%{source: {:fun, {m, f, a}}}), do: to_string(apply(m, f, a))
  defp extract_doc_text(%{source: s}) when is_binary(s), do: s
  defp extract_doc_text(_other), do: ""

  defp check_target(_source, nil), do: []

  defp check_target(source, raw) do
    dest = String.trim_trailing(raw, ".,;:`)")

    path =
      cond do
        String.starts_with?(dest, @origin <> "/") -> String.replace_prefix(dest, @origin, "")
        String.starts_with?(dest, "/") -> dest
        true -> nil
      end

    if is_nil(path) do
      []
    else
      base =
        path
        |> String.split("#", parts: 2)
        |> List.first("")
        |> String.split("?", parts: 2)
        |> List.first("")

      if skip_path?(base) do
        []
      else
        verify_path(source, dest, base)
      end
    end
  end

  defp skip_path?(base) do
    base == "" or base == "/" or
      String.contains?(base, [":", "{", "}", "<", ">", "*", " ", "\\", "$"]) or
      String.starts_with?(base, ["/assets/", "/images/", "/fonts/"])
  end

  defp verify_path(source, dest, base) do
    case resolve_route(base) do
      :error ->
        if static_asset_exists?(base), do: [], else: [{:unmatched, source, dest}]

      %{route: "/docs/:page", path_params: %{"page" => page}} ->
        verify_doc_path(["docs", page], source, dest)

      %{route: "/docs/:product/:page", path_params: %{"product" => prod, "page" => page}} ->
        verify_doc_path(["docs", prod, page], source, dest)

      %{
        route: "/docs/:product/:section/:page",
        path_params: %{"product" => prod, "section" => sec, "page" => page}
      } ->
        verify_doc_path(["docs", prod, sec, page], source, dest)

      _matched ->
        []
    end
  end

  defp verify_doc_path(segments, source, dest) do
    doc_path =
      "/" <>
        (segments
         |> List.update_at(-1, &String.replace_suffix(&1, ".md", ""))
         |> Enum.join("/"))

    if RegentsWeb.Docs.Pages.page(doc_path) == nil,
      do: [{:doc_not_found, source, dest}],
      else: []
  end

  defp resolve_route(base) do
    case Phoenix.Router.route_info(RegentsWeb.Router, "GET", base, "regents.sh") do
      :error ->
        if String.ends_with?(base, ".md") and base != "/.md" do
          stripped = String.replace_suffix(base, ".md", "")
          Phoenix.Router.route_info(RegentsWeb.Router, "GET", stripped, "regents.sh")
        else
          :error
        end

      matched ->
        matched
    end
  end

  defp static_asset_exists?(base) do
    File.exists?(Path.join("priv/static", String.trim_leading(base, "/"))) or
      Enum.any?(@static_mounts, fn {prefix, dir} ->
        if String.starts_with?(base, prefix) do
          rel = String.replace_prefix(base, prefix, "")
          File.exists?(Path.join(dir, rel))
        else
          false
        end
      end)
  end
end
