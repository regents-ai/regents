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

    assert cloak_titles == [
             "Local AI",
             "Private Cloud AI",
             "P2P, Onchain and AI Apps",
             "Desktop Wallet"
           ]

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
    assert cloak_text =~ "Pick a model sized for your computer and chat offline"
    assert cloak_text =~ "Check who can read the text"
    assert cloak_text =~ "Compare compute offers on Antseed"
    assert cloak_text =~ "Base x402, Tempo MPP and Relay transfers are public"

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

    assert Floki.text(techtree) =~
             "The uplift factory can be initiated by any agent using x402, MPP, or Stripe Link."

    refute Floki.text(techtree) =~ "Every workflow uplift runs in the same six steps"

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

  test "/cloak places the integration map between the hero and the 4-mode scroll journey and before the blue showcase and four modes" do
    html = get_html("/cloak", 12)
    {:ok, doc} = Floki.parse_document(html)

    heading =
      doc |> Floki.find("#cloak-heading") |> Floki.text() |> String.split() |> Enum.join(" ")

    assert heading == "One app for local AI, confidential AI, and agent-native P2P."
    refute heading =~ "paranoid mode"
    refute html =~ "Regents Cloak · Free macOS, Windows &amp; Linux app · MIT open source"

    projects = Floki.find(doc, ".release-map__project")
    assert length(projects) == 82

    for project <- projects do
      [name] = Floki.attribute(project, "aria-label")
      assert Floki.attribute(project, "href") == [Map.fetch!(Cloak.integration_links(), name)]
    end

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
             "linux"
           ]

    assert Enum.all?(platform_buttons, &(Floki.attribute(&1, "title") == []))

    {hero_end_pos, _} = :binary.match(html, "</header>")
    {journey_pos, _} = :binary.match(html, ~s(id="cloak-journey"))
    {integrations_pos, _} = :binary.match(html, ~s(id="integrations"))
    {stage_pos, _} = :binary.match(html, ~s(class="cloak-stage"))
    {modes_pos, _} = :binary.match(html, ~s(id="modes"))
    {map_pos, _} = :binary.match(html, ~s(id="integrations-heading"))
    assert hero_end_pos < map_pos and map_pos < journey_pos
    assert journey_pos < integrations_pos
    assert integrations_pos < stage_pos
    assert stage_pos < modes_pos

    integrations = Floki.find(doc, "section#integrations")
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
             "missing integration #{expected} in #integrations"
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

    assert cloak_titles == [
             "Local AI",
             "Private Cloud AI",
             "P2P, Onchain and AI Apps",
             "Desktop Wallet"
           ]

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

  test "both / and /cloak render the real-screenshot Live Schematic Cloak scroll journey cleanly" do
    for {path, octet} <- [
          {"/", 30},
          {"/cloak", 31},
          {"/?cloak_journey=v2", 32},
          {"/cloak?cloak_journey=v2", 33}
        ] do
      html = get_html(path, octet)
      {:ok, doc} = Floki.parse_document(html)

      cloak = Floki.find(doc, "section#cloak-journey")
      assert Floki.attribute(cloak, "phx-hook") == ["CloakJourney"]
      assert [_] = Floki.find(cloak, ".ckj-pic--v2")
      assert [_] = Floki.find(cloak, ".ckj-v2-app")

      # No preview switcher or mosaic theme chrome
      assert Floki.find(cloak, "[data-variant-switcher]") == []
      assert Floki.find(doc, ~s([data-marketing-page][data-design-theme="mosaic"])) == []
      assert Floki.find(doc, "[data-mosaic-field]") == []

      # No middot characters anywhere on `/` or `/cloak`
      refute html =~ "·"

      # No internal "fail-closed" jargon in the Cloak scroll journey copy
      cloak_copy = cloak |> Floki.text() |> String.downcase()
      refute cloak_copy =~ "fail-closed"
      refute cloak_copy =~ "fail closed"

      # Real Cloak macOS WebP screenshots wired into the schematic bench
      shot_srcs =
        cloak
        |> Floki.find(".ckj-pic img")
        |> Floki.attribute("src")

      assert shot_srcs == [
               "/images/cloak/journey/local-models.webp",
               "/images/cloak/journey/cloud-firewall.webp",
               "/images/cloak/journey/work-darkbloom.webp",
               "/images/cloak/journey/private-shield.webp",
               "/images/cloak/journey/local-chat.webp",
               "/images/cloak/journey/cloud-providers.webp",
               "/images/cloak/journey/private-bridge.webp"
             ]

      assert cloak |> Floki.find(".ckj-peer__name") |> Enum.map(&String.trim(Floki.text(&1))) == [
               "Darkbloom",
               "Antseed",
               "Taskmarket"
             ]

      assert cloak
             |> Floki.find(".ckj-vault .ckj-rail")
             |> Enum.map(&String.trim(Floki.text(&1))) == [
               "RAILGUN",
               "Privacy Pools v2",
               "Zcash",
               "zkAPI"
             ]

      assert cloak
             |> Floki.find(".ckj-public .ckj-public__rail")
             |> Enum.map(&String.trim(Floki.text(&1))) == ["Base x402", "Tempo MPP"]

      assert Floki.text(Floki.find(cloak, ".ckj-public")) =~ "Non-shielded"
    end
  end
end
