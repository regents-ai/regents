defmodule RegentsWeb.HomeScrollJourneysTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Cloak, Docs, Endpoint}
  alias RegentsWeb.Docs.Pages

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
      %{conn(:get, path) | remote_ip: {10, 241, 22, octet}}
      |> put_req_header("accept", "text/html")
      |> Endpoint.call(Endpoint.init([]))

    assert resp.status == 200, "expected 200 for #{path}, got #{resp.status}"
    resp.resp_body
  end

  test "homepage replaces Get started with Cloak 4-mode scroll journey followed by Techtree scroll journey" do
    html = get_html("/", 10)
    {:ok, doc} = Floki.parse_document(html)

    refute html =~ ~s(id="get-started")
    assert Floki.attribute(Floki.find(doc, "#hero-scroll-cue"), "href") == ["#cloak-journey"]

    # Cloak comes strictly before Techtree on `/`
    {cloak_pos, _} = :binary.match(html, ~s(id="cloak-journey"))
    {techtree_pos, _} = :binary.match(html, ~s(id="home-techtree"))
    assert cloak_pos < techtree_pos

    # Cloak section: 4 modes + vgpu canvas island + CloakJourney hook
    cloak = Floki.find(doc, "section#cloak-journey")
    assert Floki.attribute(cloak, "phx-hook") == ["CloakJourney"]

    assert Floki.attribute(Floki.find(cloak, "[data-journey-gpu]"), "data-journey-gpu") == [
             "cloak"
           ]

    cloak_titles =
      cloak
      |> Floki.find(".journey__title")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert cloak_titles == ["Local AI", "Private Cloud", "P2P Work to Earn", "Private Payments"]

    peer_names =
      cloak
      |> Floki.find(".ckj-peer__name")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert peer_names == ["Darkbloom", "Antseed", "Taskmarket"]
    refute Floki.text(cloak) =~ "SGL"

    overview_docs_md = Docs.markdown(Pages.page("/docs/cloak"))

    assert overview_docs_md =~
             "inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)"

    assert Cloak.markdown() =~
             "Inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)"

    cloak_text = Floki.text(cloak)
    assert cloak_text =~ "Run the best, recent models offline on your own hardware."
    assert cloak_text =~ "Inkling-2-mini and Qwen 4."

    assert cloak_text =~
             "Your chats or personal agents can now act more safely and more privately."

    assert cloak_text =~ "Darkbloom, Antseed (soon*), and"
    assert cloak_text =~ "Taskmarket. The first app to combine all services into one simple UI."

    assert cloak_text =~
             "Public Base x402 and Tempo MPP rails stay separate, with Touch ID"

    private_rails =
      cloak
      |> Floki.find(".ckj-vault .ckj-rail")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert private_rails == ["RAILGUN", "Privacy Pools v2", "Zcash", "zkAPI"]
    refute "Base x402" in private_rails
    refute "Tempo MPP" in private_rails

    public_rails =
      cloak
      |> Floki.find(".ckj-public .ckj-public__rail")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert public_rails == ["Base x402", "Tempo MPP"]
    assert Floki.text(Floki.find(cloak, ".ckj-public")) =~ "Non-shielded"

    # Techtree section: exact 6-step scroll journey copied from /techtree
    techtree = Floki.find(doc, "section#home-techtree")
    assert Floki.attribute(techtree, "phx-hook") == ["TechtreeJourney"]
    assert [_] = Floki.find(techtree, ".ttj")

    techtree_titles =
      techtree
      |> Floki.find(".journey__title")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert techtree_titles == [
             "Intake",
             "Success",
             "Baseline",
             "Improve",
             "Final test",
             "Handover"
           ]
  end

  test "/techtree keeps its #process scroll journey intact" do
    html = get_html("/techtree", 11)
    {:ok, doc} = Floki.parse_document(html)

    process = Floki.find(doc, "section#process")
    assert Floki.attribute(process, "phx-hook") == ["TechtreeJourney"]
    assert Floki.text(Floki.find(process, "#process-title")) |> String.trim() == "Process"
  end

  test "/cloak renders the Cloak 4-mode scroll journey immediately after the hero and before the blue showcase and Four pillars" do
    html = get_html("/cloak", 12)
    {:ok, doc} = Floki.parse_document(html)

    assert html =~ "Local AI."
    assert html =~ "Cloud power."
    assert html =~ "Private money."
    refute html =~ "Regents Cloak · Free macOS, Windows &amp; Linux app · MIT open source"

    assert html =~
             "Privacy-focused app with different modes: use it for offline local AI, private cloud AI, private agent money, or put your CPU to work."

    hero_subtitle_text = doc |> Floki.find(".cloak-hero__subtitle") |> Floki.text()
    refute hero_subtitle_text =~ "paranoid mode"

    modes_section = Floki.find(doc, "section#modes")
    assert Floki.text(modes_section) =~ "Inspired by Vitalik's"
    assert Floki.text(modes_section) =~ "'paranoid mode'"

    assert Floki.attribute(
             Floki.find(modes_section, ".cloak-section__head a[href*='VitalikButerin']"),
             "href"
           ) == ["https://x.com/VitalikButerin/status/2111046730959433793"]

    assert Floki.find(doc, "header.bar .btn--primary") == []

    platform_buttons = Floki.find(doc, "#cloak-hero-platforms button[data-os-badge]")
    assert Floki.find(doc, "#cloak-hero-platforms a") == []

    assert Floki.attribute(platform_buttons, "data-os-badge") == [
             "mac",
             "windows",
             "linux",
             "ios",
             "android"
           ]

    assert Enum.all?(platform_buttons, &(Floki.attribute(&1, "title") == []))

    {hero_end_pos, _} = :binary.match(html, "</header>")
    {journey_pos, _} = :binary.match(html, ~s(id="cloak-journey"))
    {integrations_pos, _} = :binary.match(html, ~s(id="cloak-integrations"))
    {stage_pos, _} = :binary.match(html, ~s(class="cloak-stage"))
    {modes_pos, _} = :binary.match(html, ~s(id="modes"))
    assert hero_end_pos < journey_pos
    assert journey_pos < integrations_pos
    assert integrations_pos < stage_pos
    assert stage_pos < modes_pos

    integrations = Floki.find(doc, "section#cloak-integrations")
    assert Floki.attribute(integrations, "phx-hook") == ["CloakIntegrations"]

    integration_cards = Floki.find(integrations, "a[data-ig-card]")
    assert length(integration_cards) == length(Cloak.integrations_gallery())

    integration_names =
      integration_cards
      |> Floki.find(".cloak-gallery__card-name")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    for expected <- [
          "Thinking Machines",
          "Qwen",
          "Apple MLX",
          "llama.cpp",
          "Ollama",
          "LM Studio",
          "Anon Inference",
          "NEAR AI",
          "Venice",
          "Chutes",
          "Orbio",
          "OpenGradient",
          "Boundless",
          "Surplus",
          "Engy",
          "OpenRouter",
          "Prime",
          "DeepInfra",
          "AkashML",
          "Darkbloom",
          "Taskmarket",
          "Antseed",
          "RAILGUN",
          "Privacy Pools v2",
          "Zcash",
          "The Tor Project"
        ] do
      assert expected in integration_names,
             "missing integration #{expected} in #cloak-integrations"
    end

    # Stage video must not autoplay off-screen; CloakStage starts it when scrolled into view.
    assert Floki.attribute(Floki.find(doc, "#cloak-stage-video"), "autoplay") == []

    cloak = Floki.find(doc, "section#cloak-journey")
    assert Floki.attribute(cloak, "phx-hook") == ["CloakJourney"]

    assert Floki.attribute(Floki.find(cloak, "[data-journey-gpu]"), "data-journey-gpu") == [
             "cloak"
           ]

    cloak_titles =
      cloak
      |> Floki.find(".journey__title")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert cloak_titles == ["Local AI", "Private Cloud", "P2P Work to Earn", "Private Payments"]

    peer_names =
      cloak
      |> Floki.find(".ckj-peer__name")
      |> Enum.map(&(&1 |> Floki.text() |> String.trim()))

    assert peer_names == ["Darkbloom", "Antseed", "Taskmarket"]
    refute Floki.text(cloak) =~ "SGL"

    overview_docs_md = Docs.markdown(Pages.page("/docs/cloak"))

    assert overview_docs_md =~
             "inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)"

    assert Cloak.markdown() =~
             "Inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)"

    chapter_one_hrefs =
      cloak
      |> Floki.find("#cloak-journey-1 a.go")
      |> Floki.attribute("href")

    assert chapter_one_hrefs == ["/cloak/download"]
  end
end
