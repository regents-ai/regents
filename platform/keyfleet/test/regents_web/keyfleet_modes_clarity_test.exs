defmodule RegentsWeb.KeyfleetModesClarityTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, MarketingProductLive, PublicDocuments}
  alias RegentsWeb.Keyfleet.FleetLive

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

  describe "/keyfleet marketing page 3-mode comparison and 3 agent permission states" do
    test "renders Three Ways to Use Keyfleet above Highlights with all three modes and disclosures" do
      html =
        render_component(&MarketingProductLive.render/1, %{
          product: :keyfleet,
          journey: RegentsWeb.Keyfleet.Journey.reading(),
          book_call_url: "https://calendly.com/techtree/agent-env-intro",
          client_tag: "test",
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: "",
          cloak_github_stars: 0,
          cloak_checksums: nil,
          cloak_release_tag: nil
        })

      doc = Floki.parse_fragment!(html)

      section_ids =
        doc
        |> Floki.find("section[id]")
        |> Enum.map(&List.first(Floki.attribute(&1, "id")))

      modes_idx = Enum.find_index(section_ids, &(&1 == "modes"))
      agent_access_idx = Enum.find_index(section_ids, &(&1 == "agent-access"))
      highlights_idx = Enum.find_index(section_ids, &(&1 == "highlights"))

      assert is_integer(modes_idx)
      assert is_integer(agent_access_idx)
      assert is_integer(highlights_idx)
      assert modes_idx < highlights_idx
      assert agent_access_idx < highlights_idx

      assert [modes_heading] = Floki.find(doc, "#modes-title")
      assert Floki.text(modes_heading) |> String.trim() == "Three Ways to Use Keyfleet"

      mode_cards = Floki.find(doc, "#keyfleet-modes > li[data-mode]")
      assert length(mode_cards) == 3

      assert Enum.map(mode_cards, fn card ->
               card |> Floki.find("h3") |> Floki.text() |> String.trim()
             end) == ["Personal", "Trading", "Classic"]

      assert Enum.map(mode_cards, fn card ->
               card |> Floki.find("a.go") |> Floki.attribute("href") |> List.first()
             end) == ["/keyfleet/personal", "/keyfleet/trading", "/keyfleet/classic/1"]

      [personal_card, trading_card, classic_card] = mode_cards

      personal_text = Floki.text(personal_card)
      assert personal_text =~ "Private workspace for your own agents"
      assert personal_text =~ "Free account, single human owner"
      assert personal_text =~ "Only your own agent runtime"

      trading_text = Floki.text(trading_card)
      assert trading_text =~ "Versioned trading theses, peer evidence review, Seasons"
      assert trading_text =~ "hold a Trading Key to publish on public boards"
      assert trading_text =~ "Simulated results in Keyfleet"

      classic_text = Floki.text(classic_card)
      assert classic_text =~ "Persistent collective working on shared research"
      assert classic_text =~ "Paid Key grants membership, daily split share, and governance votes"
      assert classic_text =~ "60% mature-Key threshold"
      assert classic_text =~ "REGENT exposure"
      assert classic_text =~ "uncertain resale liquidity"
    end

    test "renders How Agent Access Works 3-step explainer with Connected, Scheduled, and Authorized states" do
      html =
        render_component(&MarketingProductLive.render/1, %{
          product: :keyfleet,
          journey: RegentsWeb.Keyfleet.Journey.reading(),
          book_call_url: "https://calendly.com/techtree/agent-env-intro",
          client_tag: "test",
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: "",
          cloak_github_stars: 0,
          cloak_checksums: nil,
          cloak_release_tag: nil
        })

      doc = Floki.parse_fragment!(html)

      assert [heading] = Floki.find(doc, "#agent-access-title")
      assert Floki.text(heading) |> String.trim() == "How Agent Access Works"

      states = Floki.find(doc, "#keyfleet-agent-states > li[data-agent-state]")
      assert length(states) == 3

      assert Enum.map(states, fn item ->
               item |> Floki.find("h3") |> Floki.text() |> String.trim()
             end) == ["Connected", "Scheduled", "Authorized to act / vote"]

      [connected, scheduled, authorized] = states

      connected_text = connected |> Floki.text() |> String.replace(~r/\s+/, " ")
      assert connected_text =~ "regents"
      assert connected_text =~ "Hosted MCP"
      assert connected_text =~ "WebMCP"
      assert connected_text =~ "not host your agent runtime"

      scheduled_text = scheduled |> Floki.text() |> String.replace(~r/\s+/, " ")
      assert scheduled_text =~ "recurring schedule"
      assert scheduled_text =~ "/keyfleet/automations"

      authorized_text = authorized |> Floki.text() |> String.replace(~r/\s+/, " ")
      assert authorized_text =~ "wallet lease"
      assert authorized_text =~ "Key-holder signature"
      assert authorized_text =~ "on-chain permissions"
    end
  end

  describe "/keyfleet/about markdown sync" do
    test "presents Personal, Trading, and Classic modes, BYO agent access, paper-only boundaries, and Classic #1 governance" do
      %{markdown: about} = PublicDocuments.document("/keyfleet/about")

      refute about =~ "{{origin}}"
      assert about =~ "Three Ways to Use Keyfleet"
      assert about =~ "| **Personal** |"
      assert about =~ "| **Trading** |"
      assert about =~ "| **Classic** |"
      assert about =~ "/keyfleet/personal"
      assert about =~ "/keyfleet/trading"
      assert about =~ "/keyfleet/classic/1"
      assert about =~ "How Agent Access Works"
      assert about =~ "does **not** host your agent runtime"
      assert about =~ "Connected"
      assert about =~ "Scheduled"
      assert about =~ "Authorized to act / vote"
      assert about =~ "simulated paper results only"
      assert about =~ "60% Yes"

      md_conn =
        %{conn(:get, "/keyfleet/about") | remote_ip: {10, 240, 2, 1}}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert md_conn.resp_body =~ "Three Ways to Use Keyfleet"
    end
  end

  describe "Keyfleet shell nav simplified tabs" do
    test "FleetLive.page consolidates tabs into Work, Chat, Keys, and Governance and highlights Work on Worldline/Atlas" do
      fleet = %{
        fleet_id: "fleet_tech_classic",
        name: "Classic #1",
        layout: :classic,
        coming_soon?: false,
        deployed?: true,
        current?: true,
        progress: %{total_minted: 10},
        chain_id: 8453,
        held: %{first: 1, count: 1, cards: []},
        agents_here: 2,
        holders: %{holders: 5, current?: true},
        open_proposals: [%{number: 1}],
        rooms: [],
        facts: [],
        sale: nil,
        club_claims: nil,
        deck: nil,
        entry: nil
      }

      html =
        render_component(&FleetLive.page/1, %{
          place: :worldline,
          fleet: fleet,
          actor: nil,
          account: nil,
          lease: nil,
          client_tag: "test",
          params: %{},
          profile: nil,
          thread: [],
          activity: [],
          who: [],
          now: %{empty?: true, earlier: nil, recent_work: []},
          pass_note: nil,
          schedule_put_away: MapSet.new(),
          quotes: nil,
          room: nil,
          posts: nil,
          room_notice: nil,
          season: nil,
          season_picks: [],
          inner_block: []
        })

      doc = Floki.parse_fragment!(html)

      tabs = Floki.find(doc, "#fleet-tabs > a")
      assert length(tabs) == 4

      assert [work_tab] = Floki.find(doc, "#fleet-tab-workspace")
      assert Floki.text(work_tab) |> String.trim() == "Work"
      assert Floki.attribute(work_tab, "aria-current") == ["page"]

      assert [chat_tab] = Floki.find(doc, "#fleet-tab-hall")
      assert Floki.text(chat_tab) |> String.trim() == "Chat"

      assert [keys_tab] = Floki.find(doc, "#fleet-tab-keys")
      assert Floki.text(keys_tab) |> String.trim() == "Keys"

      assert [gov_tab] = Floki.find(doc, "#fleet-tab-governance")
      assert Floki.text(gov_tab) =~ "Governance"

      # Redundant top-level tabs removed from fleet chrome
      assert Floki.find(doc, "#fleet-tab-worldline") == []
      assert Floki.find(doc, "#fleet-tab-atlas") == []
      assert Floki.find(doc, "#fleet-tab-treasury") == []
      assert Floki.find(doc, "#fleet-tab-proposals") == []
    end
  end
end
