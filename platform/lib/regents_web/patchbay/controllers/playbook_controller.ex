defmodule RegentsWeb.Patchbay.PlaybookController do
  @moduledoc """
  Agent Support Playbooks at `/patchbay/playbooks` and `/patchbay/playbooks/:slug`
  (plus `Accept: text/markdown` and `.md` endpoints). Mirrors `agentic.market`'s
  composable Bundles for commerce debugging, x402/MPP troubleshooting, and
  `cve.now` critical security triage.
  """

  use RegentsWeb, :controller

  alias Regents.Patchbay.Playbooks
  alias RegentsWeb.Patchbay.{BreakUiFixtures, Format, Layouts}
  alias RegentsWeb.Showcase.BreakUi

  @page_size 25

  def index(conn, params) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    playbooks =
      if break_ui_mode != :demo and get_format(conn) != "md",
        do: BreakUiFixtures.playbooks_index(break_ui_mode),
        else: Playbooks.all()

    if get_format(conn) == "md" do
      body =
        [
          "# Patchbay Agent Support Playbooks\n",
          Enum.map_join(playbooks, "\n\n", fn pb ->
            "## #{pb.title} (`#{pb.slug}`)\n\n" <>
              "- Pillar: #{pb.pillar}\n" <>
              "- Estimated cost: #{pb.estimated_cost}\n" <>
              "- Protocols: #{Enum.join(pb.protocols, ", ")}\n" <>
              "- URL: #{RegentsWeb.Endpoint.url()}/patchbay/playbooks/#{pb.slug}\n\n" <>
              pb.summary
          end)
        ]
        |> Enum.join("\n")

      conn
      |> put_resp_content_type("text/markdown")
      |> send_resp(200, body)
    else
      paging = Format.paginate_list(playbooks, params["page"], @page_size)
      preserved_params = preserved_index_params(conn, params)

      conn
      |> merge_assigns(
        [
          page_title: "Agent Support Playbooks",
          page_description:
            "Composable agent prompts and diagnostic checklists for x402, MPP (Tempo), agentic commerce, and cve.now active criticals."
        ] ++ Layouts.frame(conn, [])
      )
      |> put_view(html: RegentsWeb.Patchbay.PlaybookHTML)
      |> render(:index,
        playbooks: paging.items,
        playbooks_paging: paging,
        preserved_params: preserved_params
      )
    end
  end

  defp preserved_index_params(conn, params) do
    []
    |> then(fn list ->
      if BreakUi.enabled?() and is_binary(params["data"]) and params["data"] != "",
        do: list ++ [{"data", params["data"]}],
        else: list
    end)
    |> then(fn list ->
      if BreakUi.enabled?() and BreakUi.rtl?(conn),
        do: list ++ [{"dir", "rtl"}],
        else: list
    end)
  end

  def show(conn, %{"slug" => raw_slug}) do
    {slug, md_ext?} = split_markdown_slug(raw_slug)
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    if break_ui_mode != :demo and not md_ext? and get_format(conn) != "md" do
      render_break_ui_playbook(conn, break_ui_mode, slug)
    else
      render_live_playbook(conn, slug, md_ext?)
    end
  end

  defp split_markdown_slug(raw_slug) do
    if String.ends_with?(raw_slug, ".md"),
      do: {String.replace_suffix(raw_slug, ".md", ""), true},
      else: {raw_slug, false}
  end

  defp render_break_ui_playbook(conn, break_ui_mode, slug) do
    fixture_mode = if break_ui_mode == :empty, do: :one, else: break_ui_mode
    all = BreakUiFixtures.playbooks_index(fixture_mode)
    playbook = Enum.find(all, &(&1.slug == slug)) || hd(all)
    others = all |> Enum.reject(&(&1.slug == playbook.slug)) |> Enum.take(6)
    render_playbook_html(conn, playbook, others)
  end

  defp render_live_playbook(conn, slug, md_ext?) do
    case Playbooks.get(slug) do
      nil ->
        raise RegentsWeb.NotFoundError

      playbook ->
        if md_ext? or get_format(conn) == "md" do
          conn
          |> put_resp_content_type("text/markdown")
          |> send_resp(200, playbook.raw_markdown)
        else
          others = Enum.reject(Playbooks.all(), &(&1.slug == slug))
          render_playbook_html(conn, playbook, others)
        end
    end
  end

  defp render_playbook_html(conn, playbook, others) do
    conn
    |> merge_assigns(
      [page_title: playbook.title, page_description: playbook.summary] ++ Layouts.frame(conn, [])
    )
    |> put_view(html: RegentsWeb.Patchbay.PlaybookHTML)
    |> render(:show, playbook: playbook, others: others)
  end
end
