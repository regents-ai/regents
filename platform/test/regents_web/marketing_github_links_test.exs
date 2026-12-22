defmodule RegentsWeb.MarketingGithubLinksTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Components.Marketing
  alias RegentsWeb.Endpoint

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  defp get_html(path, octet) do
    resp =
      %{conn(:get, path) | remote_ip: {10, 241, 21, octet}}
      |> put_req_header("accept", "text/html")
      |> Endpoint.call(Endpoint.init([]))

    assert resp.status == 200, "expected 200 for #{path}, got #{resp.status}"
    resp.resp_body
  end

  test "Marketing.github_url/1 resolves canonical repo URLs for all marketing pages" do
    assert Marketing.github_url("regents") == "https://github.com/regents-ai/regents"
    assert Marketing.github_url("keyfleet") == "https://github.com/regents-ai/regents"
    assert Marketing.github_url("patchbay") == "https://github.com/regents-ai/regents"
    assert Marketing.github_url("autolaunch") == "https://github.com/regents-ai/regents"
    assert Marketing.github_url("ios") == "https://github.com/regents-ai/regents"
    assert Marketing.github_url("cloak") == "https://github.com/regents-ai/cloak"
    assert Marketing.github_url("techtree") == "https://github.com/regents-ai/uplift-factory"
  end

  test "every regents.sh/* marketing page includes the proper top-bar and footer GitHub link" do
    cases = [
      {"/", "https://github.com/regents-ai", "https://github.com/regents-ai/regents", ".bar__gh",
       10},
      {"/keyfleet", "https://github.com/regents-ai", "https://github.com/regents-ai/regents",
       ".bar__gh", 11},
      {"/patchbay", "https://github.com/regents-ai", "https://github.com/regents-ai/regents",
       ".bar__gh", 12},
      {"/autolaunch", "https://github.com/regents-ai", "https://github.com/regents-ai/regents",
       ".bar__gh", 13},
      {"/mobile", "https://github.com/regents-ai", "https://github.com/regents-ai/regents",
       ".bar__gh", 14},
      {"/techtree", "https://github.com/regents-ai",
       "https://github.com/regents-ai/uplift-factory", ".bar__gh", 15},
      {"/cloak", "https://github.com/regents-ai/cloak", "https://github.com/regents-ai/cloak",
       ".cloak-bar-gh", 16},
      {"/cloak/download", "https://github.com/regents-ai/cloak",
       "https://github.com/regents-ai/cloak", ".cloak-bar-gh", 17},
      {"/cloak/download/mac", "https://github.com/regents-ai/cloak",
       "https://github.com/regents-ai/cloak", ".cloak-bar-gh", 18},
      {"/cloak/install", "https://github.com/regents-ai/cloak",
       "https://github.com/regents-ai/cloak", ".cloak-bar-gh", 19}
    ]

    for {path, expected_bar_url, expected_footer_url, bar_selector, octet} <- cases do
      html = get_html(path, octet)
      {:ok, doc} = Floki.parse_document(html)

      bar_links = Floki.find(doc, "header.bar #{bar_selector}")

      assert Floki.attribute(bar_links, "href") == [expected_bar_url],
             "expected #{bar_selector} on #{path} to link to #{expected_bar_url}"

      footer_links = Floki.find(doc, "footer.footer .footer__icons a")

      assert expected_footer_url in Floki.attribute(footer_links, "href"),
             "expected footer on #{path} to link to #{expected_footer_url}"
    end

    home_html = get_html("/", 23)
    {:ok, home_doc} = Floki.parse_document(home_html)
    github_symbol = Floki.find(home_doc, "symbol#icon-github")
    assert Floki.attribute(github_symbol, "fill") == ["currentColor"]
    assert Floki.attribute(github_symbol, "stroke") == []
  end

  test "/autolaunch and /patchbay marketing pages link Source on GitHub to /regents" do
    autolaunch_html = get_html("/autolaunch", 20)
    assert autolaunch_html =~ ~s(href="https://github.com/regents-ai/regents")
    refute autolaunch_html =~ ~s(href="https://github.com/regents-ai/autolaunch")

    patchbay_html = get_html("/patchbay", 21)
    assert patchbay_html =~ ~s(href="https://github.com/regents-ai/regents")
    refute patchbay_html =~ ~s(href="https://github.com/regents-ai/patchbay")
  end

  test "homepage hero renders the New Cloak announcement banner above the centered hero copy" do
    html = get_html("/", 22)
    {:ok, doc} = Floki.parse_document(html)

    notice = Floki.find(doc, "#home-cloak-announcement")
    assert length(notice) == 1

    notice_text =
      notice |> Floki.text(sep: " ") |> String.replace(~r/\s+/, " ") |> String.trim()

    assert notice_text ==
             "New The Cloak app is updated for local AI and private payments. macOS, Windows, and Linux now available. Explore Cloak →"

    refute notice_text =~ "Dec 7th"
    assert Floki.attribute(Floki.find(notice, "a"), "href") == ["/cloak"]
    assert length(Floki.find(notice, "[data-hero-announcement-dismiss]")) == 1

    {notice_pos, _} = :binary.match(html, ~s(id="home-cloak-announcement"))
    {words_pos, _} = :binary.match(html, ~s(class="hero__words"))
    assert notice_pos < words_pos
  end
end
