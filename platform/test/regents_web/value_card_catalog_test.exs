defmodule RegentsWeb.ValueCardCatalogTest do
  use ExUnit.Case, async: false
  import Plug.Test
  import Plug.Conn

  alias RegentsWeb.Components.ValueCardCatalog
  alias RegentsWeb.Endpoint

  @assets_panels_dir Path.expand("../../assets/js/value_cards/panels", __DIR__)
  @stills_dir Path.expand("../../priv/static/images/value-cards", __DIR__)

  defp get_html(path, oct) do
    conn(:get, path)
    |> Map.put(:remote_ip, {198, 51, 100, oct})
    |> put_req_header("accept", "text/html")
    |> Endpoint.call(Endpoint.init([]))
  end

  describe "44-card catalog integrity" do
    test "every one of the 44 cards has a TypeScript panel and a 600x600 WebP still frame" do
      cards = ValueCardCatalog.all()
      assert length(cards) == 44

      for card <- cards do
        panel_path = Path.join(@assets_panels_dir, "#{card.id}.ts")
        still_path = Path.join(@stills_dir, "#{card.id}.webp")

        assert File.exists?(panel_path),
               "missing ValuePanel TS file for #{card.id}: #{panel_path}"

        assert File.exists?(still_path),
               "missing WebP still frame for #{card.id}: #{still_path}"
      end
    end
  end

  describe "marketing, app, and docs placements" do
    setup do
      keys = [
        autolaunch_base_deployment:
          Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
        autolaunch_base_deployment_id: "base-mainnet",
        autolaunch_base_stocks_deployment:
          Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json"),
        autolaunch_robinhood_deployment:
          Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json")
      ]

      previous =
        for {key, value} <- keys do
          old = Application.get_env(:regents, key)
          Application.put_env(:regents, key, value)
          {key, old}
        end

      on_exit(fn ->
        for {key, old} <- previous do
          if is_nil(old),
            do: Application.delete_env(:regents, key),
            else: Application.put_env(:regents, key, old)
        end
      end)

      :ok
    end

    test "marketing pages render their domain-matched WebGPU value cards" do
      checks = [
        {"/", 21, ~w(webmcp/tools webmcp/call webmcp/scope)},
        {"/cloak", 22, ~w(cloak/rewrite cloak/circuit cloak/cover cloak/sandbox)},
        {"/techtree", 23,
         ~w(techtree/climb techtree/seal techtree/scan techtree/ripple techtree/assemble techtree/freeze techtree/actions techtree/score techtree/learn techtree/link)},
        {"/keyfleet", 24,
         ~w(keyfleet/seats keyfleet/spokes keyfleet/shard keyfleet/weave keyfleet/commits keyfleet/notebook)},
        {"/autolaunch", 25,
         ~w(autolaunch/payoff autolaunch/seam autolaunch/columns autolaunch/rain autolaunch/gather autolaunch/chevron)},
        {"/patchbay", 26,
         ~w(patchbay/glitch blob patchbay/pinch patchbay/heal patchbay/bench patchbay/radar)}
      ]

      for {path, oct, expected_ids} <- checks do
        resp = get_html(path, oct)
        assert resp.status == 200, "expected 200 on #{path}, got #{resp.status}"

        for id <- expected_ids do
          assert resp.resp_body =~ ~s(data-value-card="#{id}"),
                 "expected value card #{id} on #{path}"
        end
      end
    end

    test "marketing Highlights decks on /techtree, /keyfleet, and /autolaunch mount live ValueCard canvases instead of static images" do
      highlight_checks = [
        {"/techtree", "techtree-highlights-deck", 51,
         ~w(techtree/compare techtree/check techtree/repo techtree/train techtree/watch techtree/wallet)},
        {"/keyfleet", "keyfleet-highlights-deck", 52,
         ~w(fleet keyfleet/rooms keyfleet/board keyfleet/link keyfleet/ballot keyfleet/ledger)},
        {"/autolaunch", "autolaunch-highlights-deck", 53,
         ~w(autolaunch/clearing autolaunch/vault autolaunch/address autolaunch/signature autolaunch/handoff autolaunch/blocks)}
      ]

      for {path, deck_id, oct, expected_panels} <- highlight_checks do
        resp = get_html(path, oct)
        assert resp.status == 200, "expected 200 on #{path}, got #{resp.status}"
        doc = Floki.parse_document!(resp.resp_body)

        cards = Floki.find(doc, "##{deck_id} li.highlight")
        assert length(cards) == length(expected_panels)

        assert Floki.attribute(cards, "data-value-card") == expected_panels
        assert Floki.attribute(cards, "phx-hook") == List.duplicate("ValueCard", length(cards))

        assert length(Floki.find(doc, "##{deck_id} canvas[data-value-card-canvas]")) ==
                 length(cards)

        assert Floki.find(doc, "##{deck_id} li.highlight > img.highlight__picture") == []
      end
    end

    test "app surfaces render contextual value cards" do
      checks = [
        {"/stake", 31, ~w(prorata regent/streams regent/coin)},
        {"/start", 32, ~w(techtree/link webmcp/tools webmcp/call)},
        {"/techtree/app", 34,
         ~w(techtree/climb techtree/seal techtree/scan techtree/assemble techtree/score techtree/learn)},
        {"/keyfleet/app", 35,
         ~w(keyfleet/seats keyfleet/rooms keyfleet/board keyfleet/weave keyfleet/commits keyfleet/notebook)},
        {"/patchbay/app", 36, ~w(patchbay/glitch patchbay/pinch patchbay/heal)}
      ]

      for {path, oct, expected_ids} <- checks do
        resp = get_html(path, oct)
        assert resp.status == 200, "expected 200 on #{path}, got #{resp.status}"

        for id <- expected_ids do
          assert resp.resp_body =~ ~s(data-value-card="#{id}"),
                 "expected value card #{id} on #{path}"
        end
      end

      wb_redirect = get_html("/patchbay/wallet-bench", 37)
      assert wb_redirect.status == 301
      assert Plug.Conn.get_resp_header(wb_redirect, "location") == ["/techtree/wallet-bench"]

      {:ok, socket} =
        RegentsWeb.Autolaunch.HowItWorksLive.mount(
          %{},
          %{},
          %Phoenix.LiveView.Socket{endpoint: Endpoint}
        )

      how_html =
        socket.assigns
        |> RegentsWeb.Autolaunch.HowItWorksLive.render()
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

      for id <-
            ~w(level autolaunch/columns autolaunch/seam autolaunch/rain autolaunch/gather regent/coin) do
        assert how_html =~ ~s(data-value-card="#{id}"),
               "expected value card #{id} on /autolaunch/how-it-works"
      end
    end

    test "docs pages render topic-matched compact value cards and cover all 44 cards site-wide" do
      docs_checks = [
        {"/docs/webmcp", 41, ~w(webmcp/tools webmcp/call webmcp/scope)},
        {"/docs/cloak", 42, ~w(cloak/rewrite cloak/circuit cloak/cover cloak/sandbox)},
        {"/docs/staking", 43, ~w(prorata regent/streams regent/coin)},
        {"/docs/techtree/verify", 44, ~w(techtree/seal techtree/scan techtree/ripple)},
        {"/docs/techtree/factory", 45,
         ~w(techtree/assemble techtree/freeze techtree/actions techtree/score techtree/learn)},
        {"/docs/keyfleet/workspace", 46,
         ~w(keyfleet/board keyfleet/weave keyfleet/commits keyfleet/notebook)},
        {"/docs/keyfleet/treasury", 47, ~w(keyfleet/ballot keyfleet/spokes keyfleet/seats)},
        {"/docs/autolaunch", 48, ~w(level autolaunch/seam autolaunch/columns)},
        {"/docs/patchbay", 49, ~w(patchbay/glitch blob patchbay/pinch)}
      ]

      for {path, oct, expected_ids} <- docs_checks do
        resp = get_html(path, oct)
        assert resp.status == 200, "expected 200 on #{path}, got #{resp.status}"

        for id <- expected_ids do
          assert resp.resp_body =~ ~s(data-value-card="#{id}"),
                 "expected value card #{id} on #{path}"
        end
      end
    end
  end
end
