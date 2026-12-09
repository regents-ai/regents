defmodule RegentsWeb.Autolaunch.BreakUiFixesTest do
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]

  alias Regents.Autolaunch.Auction
  alias RegentsWeb.Autolaunch.Components.{AuctionNext, AutolaunchHelpers, CreateForm, MarketCard, PriceChart}
  alias RegentsWeb.Autolaunch.PublicDocuments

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
end
