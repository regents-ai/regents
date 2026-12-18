defmodule RegentsWeb.Autolaunch.BreakUiFixesTest do
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Autolaunch.Auction
  alias RegentsWeb.Autolaunch.Components.{AuctionNext, AutolaunchHelpers, CreateForm, MarketCard, PriceChart}
  alias RegentsWeb.Autolaunch.{CoveredCallsLive, ExposureFormat, ExposureLive, PublicDocuments, RegentLive, StockLive}

  defp render_html(rendered) do
    rendered
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  describe "AutolaunchHelpers formatting & monogram helpers" do
    test "monogram trims, uppercases, handles non-ASCII and falls back safely" do
      assert AutolaunchHelpers.monogram("  đặng thị ngọc hân ") == "Đ"
      assert AutolaunchHelpers.monogram("alpha") == "A"
      assert AutolaunchHelpers.monogram("   ") == "?"
      assert AutolaunchHelpers.monogram(nil) == "?"
    end

    test "middle_truncate_name preserves .base.eth and .eth suffixes" do
      long = "bartholomew-fitzgerald-northwind-industries-holdings-treasury.department.region.base.eth"
      truncated = AutolaunchHelpers.middle_truncate_name(long, 36)
      assert String.ends_with?(truncated, ".base.eth")
      assert String.length(truncated) <= 36
      assert truncated =~ "…"

      assert AutolaunchHelpers.middle_truncate_name("jesse.base.eth", 36) == "jesse.base.eth"
    end

    test "compact_amount collapses tiny dust, groups large values, and preserves 6-decimal precision when requested" do
      assert AutolaunchHelpers.compact_amount("0.000000000000000001") == "< 0.0001"
      assert AutolaunchHelpers.compact_amount("123456789.123456") == "123,456,789.12"
      assert AutolaunchHelpers.compact_amount("12.345678", 6) == "12.345678"
      assert AutolaunchHelpers.compact_amount("0") == "0"
    end

    test "grouped_int and grouped_decimal_str format thousands cleanly" do
      assert AutolaunchHelpers.grouped_int(1_284) == "1,284"
      assert AutolaunchHelpers.grouped_int(-12_840) == "-12,840"
      assert AutolaunchHelpers.grouped_decimal_str("123456.78") == "123,456.78"
    end
  end

  describe "Live 500 crash regressions" do
    test "MarketCard renders an active %Auction{} struct without Access.get UndefinedFunctionError" do
      now = DateTime.utc_now()

      auction = %Auction{
        id: "auc-struct-1",
        title: "Struct Active Auction",
        token_symbol: "STRUCT",
        quote_token_symbol: "USDC",
        image: "/images/autolaunch/missing.png",
        chain_id: 8453,
        kind: :stocks,
        state: :active,
        path_tail: "abc123",
        opened_at: DateTime.add(now, -3600, :second),
        estimated_end_at: DateTime.add(now, 7200, :second),
        currency_raised: Decimal.new("12345.67"),
        required_currency_raised: "10000",
        minimum_reached: true
      }

      assigns = %{auction: auction, rate: nil}
      html = render_html(~H"<MarketCard.backed_card auction={@auction} rank={1} rate={@rate} />")

      assert html =~ "Struct Active Auction"
      assert html =~ "data-img-fallback="
      assert html =~ "data-img-fallback-target"
      refute html =~ "onerror="
    end

    test "AuctionNext.auction_activity handles closing-block bids (clock_block >= end_block) and duplicate tx hashes" do
      tx = "0x" <> String.duplicate("a", 64)
      bidder = "0x" <> String.duplicate("1", 40)

      now = DateTime.utc_now()

      bids = [
        %{
          id: "bid-1",
          bidder: bidder,
          clock_block: 1000,
          amount: Decimal.new("100"),
          display_amount: Decimal.new("100"),
          display_symbol: "USDC",
          max_price: Decimal.new("2"),
          transaction_hash: tx,
          occurred_at: now
        },
        %{
          id: "bid-2",
          bidder: bidder,
          clock_block: 1005,
          amount: Decimal.new("200"),
          display_amount: Decimal.new("200"),
          display_symbol: "USDC",
          max_price: Decimal.new("3"),
          transaction_hash: tx,
          occurred_at: now
        }
      ]

      assigns = %{
        id: "test-activity",
        bids: bids,
        start_block: 900,
        end_block: 1000,
        block: 1005,
        chain: :base,
        test_chain: false,
        symbol: "USDC",
        token_symbol: "TEST"
      }

      html =
        render_html(~H"""
        <AuctionNext.auction_activity
          id={@id}
          bids={@bids}
          start_block={@start_block}
          end_block={@end_block}
          block={@block}
          chain={@chain}
          test_chain={@test_chain}
          symbol={@symbol}
          token_symbol={@token_symbol}
        />
        """)

      assert html =~ "test-activity-bidder-bid-1-#{tx}"
      assert html =~ "test-activity-bidder-bid-2-#{tx}"
      assert html =~ "left: 100.0%"
    end

    test "PriceChart.move guards zero opening price and empty point lists" do
      assert PriceChart.move([[1, 0], [2, 10]]) == :unchanged
      assert PriceChart.move([[1, 0.0], [2, 10.0]]) == :unchanged
      assert PriceChart.move([]) == :unchanged
    end
  end

  describe "UTF-8 byte counter and formatted Markdown table labels" do
    test "CreateForm.draft_field renders live UTF-8 byte counter and highlights >64 byte names" do
      long_diacritic = "Đặng Thị Ngọc Hân & Aleksandra Wiśniewska-Kowalczyk — Vault"
      assert byte_size(long_diacritic) > 64

      assigns = %{
        f: %{
          form_id: "draft-form",
          prefix: "draft",
          blur: "save_field",
          values: %{"name" => long_diacritic},
          errors: %{}
        }
      }

      html =
        render_html(~H"""
        <CreateForm.draft_field
          f={@f}
          param="name"
          label="Name"
        />
        """)

      assert html =~ "#{byte_size(long_diacritic)} / 64 bytes"
      assert html =~ "create-field__counter--over"
    end

    test "PublicDocuments injects real mobile card labels for formatted header cells like <code>" do
      md = """
      | `Tool` | **Scope** |
      | --- | --- |
      | `autolaunch_trade_quote` | public |
      """

      {:safe, html} = PublicDocuments.html(md)
      assert html =~ ~s(<span aria-hidden="true">Tool</span>)
      assert html =~ ~s(<span aria-hidden="true">Scope</span>)
    end
  end

  describe "Phase 6 break-ui math, formatting, timestamp, and identifier regressions" do
    test "ExposureFormat formats negative cents/USD cleanly and guards epoch timestamps" do
      assert ExposureFormat.cents(-4_250) == "-$42.50"
      assert ExposureFormat.cents(-5) == "-$0.05"
      assert ExposureFormat.cents(0) == "$0.00"
      assert ExposureFormat.cents(4_250) == "$42.50"
      refute ExposureFormat.cents(-4_250) =~ "$-"

      assert ExposureFormat.usd(-1_500_000_000_000_000_000) == "-$1.50"
      assert ExposureFormat.moment(0) == "—"
      assert ExposureFormat.time(0) == "—"
    end

    test "AutolaunchHelpers guards sentinel timestamps and rounds IEEE-754 float noise" do
      refute AutolaunchHelpers.valid_timestamp?(0)
      refute AutolaunchHelpers.valid_timestamp?(~U[1970-01-01 00:00:00Z])
      refute AutolaunchHelpers.valid_timestamp?(~D[1970-01-01])
      assert AutolaunchHelpers.valid_timestamp?(~U[2026-06-15 12:00:00Z])
      assert AutolaunchHelpers.valid_datetime(0) == nil

      assert AutolaunchHelpers.round_decimal("1423.45000000000004", 2) == "1,423.45"
      assert AutolaunchHelpers.round_decimal("1.03000000000000004", 2) == "1.03"
      assert AutolaunchHelpers.round_decimal(0.30000000000000004, 2) == "0.3"
    end

    test "StockLive handles non-0x Uniswap v4 pool identifiers without FunctionClauseError" do
      non_0x_pool_id = String.duplicate("ab", 32)
      evm_addr = "0x1234567890abcdef1234567890abcdef12345678"

      assert StockLive.format_identifier(non_0x_pool_id) == "abababab…ababab"
      assert StockLive.format_identifier(evm_addr) == "0x1234..5678"

      assigns = %{
        directory_query: %{},
        chain: :base,
        spreads: %{},
        pools_limit: 25,
        stock: %{
          symbol: "NVDAc",
          name: "NVIDIA Tokenized",
          status: nil,
          blocker: nil,
          tradeable_now: true,
          trade_url: nil,
          launch_url: nil,
          covered_calls_available: false,
          sibling: nil,
          token_address: evm_addr,
          feed_address: evm_addr,
          company_url: nil,
          view_url: nil,
          availability: "available",
          pools: [
            %{
              "kind" => "v4",
              "venue" => "Uniswap v4",
              "identifier" => non_0x_pool_id,
              "manager" => evm_addr,
              "liquidity_usd" => "12345.67",
              "observed_at" => "1970-01-01T00:00:00Z",
              "buy_url" => nil,
              "historical" => false
            }
          ]
        }
      }

      html = render_component(&StockLive.render/1, assigns)
      assert html =~ "abababab…ababab"
      assert html =~ ~s(title="#{non_0x_pool_id}")
      assert html =~ "Date not available"
      refute html =~ "1970-01-01"
    end

    test "RegentLive clamps staked shares and split bars to 0..100%" do
      assert RegentLive.format_share_bps(14_200) == "100%"
      assert RegentLive.format_share_bps(-420) == "0%"
      assert RegentLive.format_share_bps(4_250) == "42.5%"

      {stakers, treasury} = RegentLive.split_shares(Decimal.new("1.42"))
      assert Decimal.equal?(stakers, Decimal.new(1))
      assert Decimal.equal?(treasury, Decimal.new(0))
      assert RegentLive.share_percent(stakers) == "100%"
      assert RegentLive.share_percent(treasury) == "0%"

      {stakers_neg, treasury_neg} = RegentLive.split_shares(Decimal.new("-0.42"))
      assert Decimal.equal?(stakers_neg, Decimal.new(0))
      assert Decimal.equal?(treasury_neg, Decimal.new(1))
    end

    test "ExposureLive guards nil and unknown end_reason values" do
      assert ExposureLive.format_status(%{status: :ended, end_reason: nil}) == "Ended"
      assert ExposureLive.format_status(%{status: :ended, end_reason: :unexpected}) == "Ended"
      assert ExposureLive.format_status(%{status: :ended, end_reason: :maturity}) == "Ended: term complete"
    end

    test "CoveredCallsLive labels future timestamps explicitly and guards epoch 0" do
      now = 1_760_000_000
      future = now + 86_400 * 30

      ref_future = CoveredCallsLive.reference_freshness(future, now)
      assert is_binary(ref_future)
      assert ref_future =~ "Scheduled"
      refute ref_future =~ "under 2 hours old"

      price_future = CoveredCallsLive.price_freshness(future, now)
      assert is_binary(price_future)
      assert price_future =~ "scheduled for"
      refute price_future =~ "in the last two hours"

      assert CoveredCallsLive.reference_freshness(0, now) == nil
      assert CoveredCallsLive.price_freshness(0, now) == nil
      assert CoveredCallsLive.reference_freshness(now - 3_600, now) == "under 2 hours old"
    end

    test "CreateForm aligns field_maxlength with backend limits and wires connection image fallbacks" do
      assert CreateForm.field_maxlength("treasury") == 42
      assert CreateForm.field_maxlength("name") == 64
      assert CreateForm.field_maxlength("symbol") == 10
      assert CreateForm.field_maxlength("description") == 512
      assert CreateForm.field_maxlength("website") == 256
      assert CreateForm.field_maxlength("eoa_acknowledgement") == 512

      assigns = %{avatar: "/images/missing-avatar.png"}

      html_with_avatar =
        render_html(~H"""
        <CreateForm.connection id="conn-x" label="X" icon={:x} avatar={@avatar} name="Alice" />
        """)

      assert html_with_avatar =~ ~s(data-img-fallback="monogram")
      assert html_with_avatar =~ "data-img-fallback-target"

      assigns = %{avatar: "   "}

      html_blank =
        render_html(~H"""
        <CreateForm.connection id="conn-x-blank" label="X" icon={:x} avatar={@avatar} name="Alice" />
        """)

      refute html_blank =~ "<img"
    end
  end
end
