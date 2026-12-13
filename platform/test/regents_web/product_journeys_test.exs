defmodule RegentsWeb.ProductJourneysTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Autolaunch.Journey, as: AutolaunchJourney
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Keyfleet.Journey, as: KeyfleetJourney
  alias RegentsWeb.Patchbay.Journey, as: PatchbayJourney
  alias RegentsWeb.Techtree.Journey, as: TechtreeJourney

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

  describe "Autolaunch scroll journey and interactive market desk" do
    test "reading/0 loads real in-memory Base, Robinhood, and cross-chain pair catalogs" do
      reading = AutolaunchJourney.reading()

      assert Enum.map(reading.rails, & &1.id) == ["base", "robinhood", "auction"]
      assert Enum.all?(reading.rails, &(&1.rows != []))
      assert is_binary(reading.stocks_total) and reading.stocks_total != "0"
    end

    test "story/1 renders all six chapters, vgpu stage, and AutolaunchJourney hook" do
      html = render_component(&AutolaunchJourney.story/1, reading: AutolaunchJourney.reading())

      assert html =~ ~s(id="clearing")
      assert html =~ ~s(phx-hook="AutolaunchJourney")
      assert html =~ ~s(data-journey-gpu="autolaunch")
      assert html =~ ~s(data-journey-gpu-canvas)
      for n <- 1..6, do: assert(html =~ ~s(id="clearing-#{n}"))
      for n <- 1..6, do: assert(html =~ ~s(data-screen="#{n}"))
    end

    test "Demo renders tabs and handles mode switches safely" do
      reading = AutolaunchJourney.reading()

      html =
        render_component(AutolaunchJourney.Demo,
          id: "markets-demo",
          reading: reading
        )

      assert html =~ ~s(phx-hook="AutolaunchDemo")
      assert html =~ ~s(data-mode="base")
      assert html =~ ~s(id="markets-demo-tab-robinhood")

      socket = %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, mode: "base", reading: reading}
      }

      assert {:noreply, switched} =
               AutolaunchJourney.Demo.handle_event("choose", %{"mode" => "robinhood"}, socket)

      assert switched.assigns.mode == "robinhood"

      assert {:noreply, unchanged} =
               AutolaunchJourney.Demo.handle_event("choose", %{"mode" => "bogus"}, socket)

      assert unchanged.assigns.mode == "base"
    end

    test "GET /autolaunch serves both the scroll journey and closing catalog demo" do
      conn =
        %{conn(:get, "/autolaunch") | remote_ip: {10, 241, 7, 11}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ ~s(href="#clearing")
      assert conn.resp_body =~ ~s(id="clearing")
      assert conn.resp_body =~ ~s(phx-hook="AutolaunchJourney")
      assert conn.resp_body =~ ~s(id="markets-demo")
      assert conn.resp_body =~ ~s(phx-hook="AutolaunchDemo")
    end
  end

  describe "Keyfleet scroll journey and interactive fleet board" do
    test "reading/0 loads real in-memory fleets, return loops, and starting goals" do
      reading = KeyfleetJourney.reading()

      assert Enum.map(reading.channels, & &1.id) == ["rooms", "work", "treasury"]
      assert Enum.all?(reading.channels, &(&1.rows != []))
      assert is_binary(reading.fleets_count) and reading.fleets_count != "0"
      assert is_binary(reading.packs_count) and reading.packs_count != "0"
    end

    test "story/1 renders all six chapters, vgpu stage, and KeyfleetJourney hook" do
      html = render_component(&KeyfleetJourney.story/1, reading: KeyfleetJourney.reading())

      assert html =~ ~s(id="fleet-loop")
      assert html =~ ~s(phx-hook="KeyfleetJourney")
      assert html =~ ~s(data-journey-gpu="keyfleet")
      assert html =~ ~s(data-journey-gpu-canvas)
      for n <- 1..6, do: assert(html =~ ~s(id="fleet-loop-#{n}"))
      for n <- 1..6, do: assert(html =~ ~s(data-screen="#{n}"))
    end

    test "Demo renders tabs and handles mode switches safely" do
      reading = KeyfleetJourney.reading()

      html =
        render_component(KeyfleetJourney.Demo,
          id: "fleet-demo",
          reading: reading
        )

      assert html =~ ~s(phx-hook="KeyfleetDemo")
      assert html =~ ~s(data-mode="rooms")
      assert html =~ ~s(id="fleet-demo-tab-work")

      socket = %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, mode: "rooms", reading: reading}
      }

      assert {:noreply, switched} =
               KeyfleetJourney.Demo.handle_event("choose", %{"mode" => "treasury"}, socket)

      assert switched.assigns.mode == "treasury"

      assert {:noreply, unchanged} =
               KeyfleetJourney.Demo.handle_event("choose", %{"mode" => "bogus"}, socket)

      assert unchanged.assigns.mode == "rooms"
    end

    test "GET /keyfleet serves both the scroll journey and closing fleet board demo" do
      conn =
        %{conn(:get, "/keyfleet") | remote_ip: {10, 241, 7, 12}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ ~s(href="#fleet-loop")
      assert conn.resp_body =~ ~s(id="fleet-loop")
      assert conn.resp_body =~ ~s(phx-hook="KeyfleetJourney")
      assert conn.resp_body =~ ~s(id="fleet-demo")
      assert conn.resp_body =~ ~s(phx-hook="KeyfleetDemo")
    end
  end

  describe "Patchbay scroll journey and closing terminal demo" do
    test "reading/0 loads real in-memory x402, CVE, and WebMCP feeds" do
      reading = PatchbayJourney.reading()

      assert Enum.map(reading.feeds, & &1.id) == ["x402", "cves", "webmcp"]
      assert is_binary(reading.fixes) and reading.fixes != ""
    end

    test "story/1 renders all six chapters, vgpu stage, and PatchbayJourney hook" do
      html = render_component(&PatchbayJourney.story/1, reading: PatchbayJourney.reading())

      assert html =~ ~s(id="signals")
      assert html =~ ~s(phx-hook="PatchbayJourney")
      assert html =~ ~s(data-journey-gpu="patchbay")
      assert html =~ ~s(data-journey-gpu-canvas)
      for n <- 1..6, do: assert(html =~ ~s(id="signals-#{n}"))
      for n <- 1..6, do: assert(html =~ ~s(data-screen="#{n}"))
    end

    test "GET /patchbay serves both the scroll journey and closing terminal demo" do
      conn =
        %{conn(:get, "/patchbay") | remote_ip: {10, 241, 7, 13}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ ~s(id="signals")
      assert conn.resp_body =~ ~s(phx-hook="PatchbayJourney")
      assert conn.resp_body =~ ~s(data-journey-gpu="patchbay")
      assert conn.resp_body =~ ~s(id="terminal")
      assert conn.resp_body =~ ~s(phx-hook="PatchbayDemo")
    end
  end

  describe "Techtree demonstrations hover actions and model/eval context" do
    test "Demo cards expose Results, hosted Improved Skill GitHub link, Base Skill, model, and eval task" do
      reading = TechtreeJourney.reading()

      html =
        render_component(TechtreeJourney.Demo,
          id: "demonstrations",
          reading: reading
        )

      assert html =~ "Model taking the eval"
      assert html =~ "NVIDIA Nemotron 3 Nano 4B"
      assert html =~ "nemotron-3-nano:4b"
      assert html =~ "Prime Intellect Verifiers 0.4.1"

      uplifts = "https://github.com/regents-ai/regents/tree/main/techtree/skill-uplifts"

      known_links = %{
        "cloudflare-agents-sdk-qwen3-14b" => nil,
        "cloudflare-agents-sdk-qwen4-35b-a3b" => nil,
        "dependabot-nemotron-3-nano-4b" => "#{uplifts}/dependabot",
        "gitmoji-nemotron-3-nano-4b" => "#{uplifts}/gitmoji",
        "react-best-practices-v2-nemotron-3-nano-4b" => "#{uplifts}/react-best-practices",
        "supabase-postgres-best-practices-nemotron-3-nano-4b" =>
          "#{uplifts}/supabase-postgres-best-practices",
        "vercel-composition-patterns-nemotron-3-nano-4b" =>
          "#{uplifts}/vercel-composition-patterns"
      }

      links = Map.new(reading.comparisons, &{&1.slug, &1.skill.improved_github_url})
      assert Map.take(links, Map.keys(known_links)) == known_links
      doc = Floki.parse_fragment!(html)

      for comparison <- reading.comparisons do
        assert [card] = Floki.find(doc, ~s|.ttj-pick:has([phx-value-slug="#{comparison.slug}"])|)
        results = Floki.find(card, "a.ttj-pick__results")
        base = Floki.find(card, "a.ttj-pick__base")
        improved = Floki.find(card, "a.ttj-pick__github")

        assert Floki.attribute(results, "href") == ["/techtree/train/#{comparison.slug}"]
        assert Floki.attribute(base, "href") == [comparison.skill.github_url]
        assert Floki.text(base) =~ "Base Skill"
        assert html =~ comparison.task

        if url = comparison.skill.improved_github_url do
          assert Floki.attribute(improved, "href") == [url]
        else
          assert improved == []
        end
      end
    end
  end
end
