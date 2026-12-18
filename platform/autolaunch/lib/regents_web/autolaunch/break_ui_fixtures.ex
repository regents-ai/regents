defmodule RegentsWeb.Autolaunch.BreakUiFixtures do
  @moduledoc false

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.CoveredCalls.Terms
  alias RegentsWeb.Read
  alias RegentsWeb.Showcase.BreakUi

  @ray 1_000_000_000_000_000_000_000_000_000
  @wad 1_000_000_000_000_000_000
  @zero_addr "0x000000000000000000000000000000000000dead"
  @sample_wallet "0x71c7656ec7ab88b098defb751b7401b5f6d8976f"
  @weth_base "0x4200000000000000000000000000000000000006"
  @regent_base "0x6f89bcA4eA5931EdFCB09786267b251DeE752b07"
  @nvda_base "0x1234567890abcdef1234567890abcdef12345678"

  @doc """
  Resolves the active BreakUi mode when `BreakUi.enabled?()` is true.
  Preserves an already-active `break_ui_mode` across internal `push_patch`
  tab/filter transitions that omit `?data=`, while always returning `:demo`
  in production or on fresh loads without `?data=`.
  """
  def resolve_mode(params, assigns \\ %{}) do
    if BreakUi.enabled?() do
      if is_map(params) and Map.has_key?(params, "data") do
        BreakUi.mode(params)
      else
        Map.get(assigns, :break_ui_mode, :demo)
      end
    else
      :demo
    end
  end

  def active?(mode), do: BreakUi.enabled?() and mode in [:worst, :empty, :one, :huge]

  def signed_in_control(mode) do
    c = BreakUi.catalog()

    label =
      case mode do
        :worst -> "bartholomew-montgomery-fitzwilliam-iii.base.eth"
        :one -> c.short_name
        _ -> "0x71c7…976f"
      end

    %Regents.Account.AccessContext.AccountControl{
      kind: :signed_in,
      label: label,
      profile_path: "/account"
    }
  end

  # ---------------------------------------------------------------------------
  # 1. HomeLive (/autolaunch/app)
  # ---------------------------------------------------------------------------

  def home(:empty) do
    %{
      earn_leader: nil,
      spread_leader: nil,
      backed: [],
      coming: []
    }
  end

  def home(:one) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()

    %{
      earn_leader: %{protocol: "Aave", rate: div(@ray, 100), block: 1, expires_at: nil},
      spread_leader: %{ticker: "X", spread_bps: 1},
      backed: [
        sample_auction(1,
          title: c.short_name,
          token_symbol: "X",
          state: :active,
          bid_volume: Decimal.new("1"),
          bid_volume_usd: Decimal.new("1"),
          fdv: Decimal.new("100"),
          opened_at: DateTime.add(now, -3600, :second),
          estimated_end_at: DateTime.add(now, 3600, :second)
        )
      ],
      coming: [
        sample_auction(2,
          title: c.two_letter_name,
          token_symbol: "A",
          state: :created,
          opened_at: DateTime.add(now, 3600, :second),
          estimated_end_at: DateTime.add(now, 86_400, :second)
        )
      ]
    }
  end

  def home(:worst) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()

    %{
      earn_leader: %{
        protocol: c.long_role,
        rate: div(@ray * 142, 100),
        block: 99_999_999,
        expires_at: nil
      },
      spread_leader: %{
        ticker: "NVDAX-ULTRA-LONG-TICKER",
        spread_bps: c.huge_int
      },
      backed: Enum.take(worst_auctions(now), 8),
      coming: [
        sample_auction(101,
          title: c.long_name <> " Autonomous Treasury & Yield Agent",
          token_symbol: "BARTHOLOMEW",
          state: :created,
          image: c.broken_img,
          opened_at: c.future_dt,
          estimated_end_at: DateTime.add(c.future_dt, 86_400 * 7, :second)
        ),
        sample_auction(102,
          title: c.german_compound,
          token_symbol: "DONAU",
          chain_id: 4663,
          kind: :stocks,
          quote_token_symbol: "NVDA",
          state: :created,
          image: nil,
          opened_at: c.epoch_dt,
          estimated_end_at: DateTime.add(now, 86_400 * 1_284, :second)
        ),
        sample_auction(103,
          title: c.vietnamese_name,
          token_symbol: "NGUYEN",
          state: :created,
          image: c.broken_img
        ),
        sample_auction(104,
          title: c.cjk_name <> " · 自動起動エージェント",
          token_symbol: "CJK",
          state: :created,
          image: nil
        ),
        sample_auction(105,
          title: c.rtl_name,
          token_symbol: "RTL",
          state: :created,
          image: nil
        ),
        sample_auction(106,
          title: c.zwj_name <> " " <> c.emoji_name,
          token_symbol: "ZWJ",
          state: :created,
          image: c.broken_img
        ),
        sample_auction(107,
          title: c.xss_literal,
          token_symbol: "XSS",
          state: :created,
          image: nil
        ),
        sample_auction(108,
          title: c.short_name,
          token_symbol: "X",
          state: :created,
          image: nil
        )
      ]
    }
  end

  def home(:huge) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()

    backed =
      for i <- 1..120 do
        sample_auction(i,
          title: "Autolaunch Agent ##{i} · #{c.compound_name}",
          token_symbol: "AG#{i}",
          chain_id: if(rem(i, 3) == 0, do: 4663, else: 8453),
          kind: if(rem(i, 2) == 0, do: :stocks, else: :agent),
          quote_token_symbol: if(rem(i, 2) == 0, do: "NVDAc", else: "REGENT"),
          state: Enum.at([:active, :graduated, :ended, :failed], rem(i, 4)),
          bid_volume_usd: Decimal.new("#{100_000 + i * 1_284}.90"),
          bid_volume: Decimal.new("#{10_000 + i * 42}.5"),
          image: if(rem(i, 5) == 0, do: c.broken_img, else: nil),
          opened_at: DateTime.add(now, -3600 * i, :second),
          estimated_end_at: DateTime.add(now, 3600 * (24 + i), :second)
        )
      end

    coming =
      for i <- 1..120 do
        sample_auction(1000 + i,
          title: "Upcoming Launch ##{i} · #{c.french_label}",
          token_symbol: "UP#{i}",
          state: :created,
          image: if(rem(i, 4) == 0, do: c.broken_img, else: nil),
          opened_at: DateTime.add(now, 3600 * i, :second),
          estimated_end_at: DateTime.add(now, 86_400 * (i + 1), :second)
        )
      end

    %{
      earn_leader: %{
        protocol: "Morpho Gauntlet Prime",
        rate: div(@ray * 142, 100),
        block: 1_000_000,
        expires_at: nil
      },
      spread_leader: %{ticker: "NVDA", spread_bps: c.huge_int},
      backed: backed,
      coming: coming
    }
  end

  # ---------------------------------------------------------------------------
  # 2. LaunchesLive (/autolaunch/auctions & /autolaunch/tokens)
  # ---------------------------------------------------------------------------

  def launches(kind, :empty) when kind in [:auctions, :tokens] do
    %{
      records: [],
      creators: %{},
      revstake_stats: AsyncResult.ok(%{live: 0, graduated: 0}),
      memestock_stats: AsyncResult.ok(%{live: 0, graduated: 0}),
      rates: AsyncResult.ok(sample_rates()),
      loading: false,
      failed: false,
      append: false,
      has_more: false,
      next_cursor: nil
    }
  end

  def launches(kind, :one) when kind in [:auctions, :tokens] do
    c = BreakUi.catalog()
    now = DateTime.utc_now()

    auction =
      sample_auction(1,
        title: c.short_name,
        token_symbol: "X",
        state: if(kind == :tokens, do: :graduated, else: :active),
        creator_human_account_id: 1,
        bid_volume: Decimal.new("1"),
        bid_volume_usd: Decimal.new("1"),
        fdv: Decimal.new("1000"),
        opened_at: DateTime.add(now, -3600, :second),
        estimated_end_at: DateTime.add(now, 3600, :second)
      )

    records =
      if kind == :tokens,
        do: [sample_token(1, auction, price_quote: "1.0", market_cap: Decimal.new("1000"))],
        else: [auction]

    %{
      records: records,
      creators: %{1 => %{x: %{username: c.short_handle, verified_at: now}}},
      revstake_stats: AsyncResult.ok(%{live: 1, graduated: 1}),
      memestock_stats: AsyncResult.ok(%{live: 1, graduated: 1}),
      rates: AsyncResult.ok(sample_rates()),
      loading: false,
      failed: false,
      append: false,
      has_more: false,
      next_cursor: nil
    }
  end

  def launches(kind, :worst) when kind in [:auctions, :tokens] do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    auctions = worst_auctions(now)

    records =
      if kind == :tokens,
        do: worst_launch_tokens(auctions, c),
        else: auctions

    creators = %{
      1 => %{
        x: %{username: c.long_handle, verified_at: now},
        ens: %{username: "bartholomew-montgomery-fitzwilliam-iii.base.eth", verified_at: now},
        github: %{username: c.long_handle, verified_at: now}
      },
      2 => %{x: %{username: c.short_handle, verified_at: c.epoch_dt}},
      3 => %{ens: %{username: "very-long-ens-subdomain.autolaunch.base.eth", verified_at: now}},
      4 => %{github: %{username: "nguyen-thi-minh-khai-agent", verified_at: now}}
    }

    %{
      records: records,
      creators: creators,
      revstake_stats: AsyncResult.ok(%{live: c.huge_int, graduated: c.million}),
      memestock_stats: AsyncResult.ok(%{live: 142, graduated: 987_654}),
      rates: AsyncResult.ok(sample_rates()),
      loading: false,
      failed: false,
      append: false,
      has_more: false,
      next_cursor: nil
    }
  end

  def launches(kind, :huge) when kind in [:auctions, :tokens] do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    auctions = for i <- 1..1_000, do: huge_launch_auction(kind, i, c, now)
    records = if kind == :tokens, do: huge_launch_tokens(auctions, now), else: auctions

    creators = %{
      1 => %{x: %{username: c.long_handle, verified_at: now}},
      2 => %{ens: %{username: "treasury.base.eth", verified_at: now}},
      3 => %{github: %{username: "regent-agent", verified_at: now}}
    }

    %{
      records: records,
      creators: creators,
      revstake_stats: AsyncResult.ok(%{live: c.huge_int, graduated: c.million}),
      memestock_stats: AsyncResult.ok(%{live: 1_000, graduated: 12_345}),
      rates: AsyncResult.ok(sample_rates()),
      loading: false,
      failed: false,
      append: false,
      has_more: false,
      next_cursor: nil
    }
  end

  # ---------------------------------------------------------------------------
  # 3. TradeLive (/autolaunch/trade?tab=swap|spreads|automations)
  # ---------------------------------------------------------------------------

  def trade(:empty) do
    sell_asset = sample_trade_asset("USDC", "USD Coin", 6, "crypto", base_usdc_address(), 8453)
    buy_asset = sample_trade_asset("ETH", "Ether", 18, "crypto", @weth_base, 8453)

    %{
      chain: :base,
      chains: [:base, :robinhood],
      assets: [sell_asset, buy_asset],
      sell: "USDC",
      buy: "ETH",
      sell_asset: sell_asset,
      buy_asset: buy_asset,
      asset_pair: {:base, "USDC", "ETH"},
      amount: "0",
      slippage_bps: 50,
      balances: %{sell: 0, buy: 0},
      rate: AsyncResult.ok(Decimal.new("1")),
      quote: %AsyncResult{},
      quote_error: "No liquidity routes found for this pair right now.",
      counterpart: nil,
      scan: nil,
      last_scan: %{amount: "0", spreads: [], errors: []},
      plan: nil,
      automations: [],
      refresh_timer: nil,
      refresh_at: nil
    }
  end

  def trade(:one) do
    now = System.system_time(:second)
    sell_asset = sample_trade_asset("USDC", "USD Coin", 6, "crypto", base_usdc_address(), 8453)
    buy_asset = sample_trade_asset("X", "X", 18, "stock", @nvda_base, 8453)

    best = %{
      venue_id: "uniswap_v3_500",
      protocol: "Uniswap V3",
      label: "Uniswap V3 (0.05%)",
      kind: :uniswap_v3,
      router: "0x2626664c2603336e57b271c5c0b26f421741e481",
      amount_out: 1_000_000_000_000_000_000,
      formatted_out: "1.0",
      bps_vs_best: 0,
      gas_estimate: 145_000,
      params: %{}
    }

    illiquid = %{
      venue_id: "aerodrome_v2_illiquid",
      protocol: "Aerodrome",
      label: "Aerodrome V2",
      kind: :aerodrome_v2,
      router: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
      amount_out: 100_000_000_000_000_000,
      formatted_out: "0.1",
      bps_vs_best: -9000,
      gas_estimate: 180_000,
      params: %{}
    }

    %{
      chain: :base,
      chains: [:base, :robinhood],
      assets: [sell_asset, buy_asset],
      sell: "USDC",
      buy: "X",
      sell_asset: sell_asset,
      buy_asset: buy_asset,
      asset_pair: {:base, "USDC", "X"},
      amount: "1",
      slippage_bps: 50,
      balances: %{sell: 1_000_000, buy: 1_000_000_000_000_000_000},
      rate: AsyncResult.ok(Decimal.new("1")),
      quote:
        AsyncResult.ok(%{
          chain: :base,
          block: %{number: 1, timestamp: now},
          sell: sell_asset,
          buy: buy_asset,
          amount_in: 1_000_000,
          formatted_in: "1",
          slippage_bps: 50,
          best: best,
          min_amount_out: 995_000_000_000_000_000,
          formatted_min_out: "0.995",
          quotes: [best, illiquid],
          warnings: [],
          execution_price: "1.0",
          inverse_price: "1.0"
        }),
      quote_error: nil,
      counterpart: nil,
      scan: nil,
      last_scan: %{
        amount: "1",
        spreads: [
          %{
            ticker: "X",
            base_price_usd: "1.01",
            robinhood_price_usd: "1.00",
            spread_bps: 1,
            cheaper_chain: "robinhood",
            base_block: %{timestamp: now},
            robinhood_block: %{timestamp: now}
          }
        ],
        errors: []
      },
      plan:
        {:ok,
         %{
           goal: "optimize_yield",
           amount: "1",
           comparison: %{
             selected: "Aave V3 USDC",
             rule: "Single vault candidate.",
             candidates: [%{product: "aave-usdc", uplift_bps: 1, gas_breakeven_days: 1}]
           },
           steps: [
             %{
               tool: "autolaunch_earn_prepare",
               condition: "When wallet holds at least 1 USDC",
               arguments: %{"product" => "aave-usdc", "amount" => "1"},
               bindings: %{"signer" => "wallet.address"}
             }
           ]
         }},
      automations: [
        %{
          title: "Daily yield check",
          cron: "0 13 * * *",
          bundle_url: "/api/v1/autolaunch/feed.json"
        }
      ],
      refresh_timer: nil,
      refresh_at: nil
    }
  end

  def trade(:worst) do
    c = BreakUi.catalog()

    sell_asset =
      sample_trade_asset(
        "USDC",
        c.long_name <> " Institutional Stablecoin Reserve",
        6,
        "crypto",
        base_usdc_address(),
        8453
      )

    buy_asset =
      sample_trade_asset(
        "NVDAX-ULTRA-LONG",
        c.vietnamese_name <> " · " <> c.cjk_name <> " · " <> c.rtl_name,
        18,
        "stock",
        @nvda_base,
        8453
      )

    extra_assets = [
      sell_asset,
      buy_asset,
      sample_trade_asset(
        "X",
        c.short_name,
        18,
        "stock",
        "0x1111111111111111111111111111111111111111",
        8453
      ),
      sample_trade_asset(
        "ZWJ",
        c.zwj_name,
        18,
        "crypto",
        "0x2222222222222222222222222222222222222222",
        8453
      ),
      sample_trade_asset(
        "XSS",
        c.xss_literal,
        18,
        "crypto",
        "0x3333333333333333333333333333333333333333",
        8453
      )
    ]

    best = %{
      venue_id: "base_cross_two_hop_worst",
      protocol: c.long_role,
      label: "#{c.long_role} · #{c.german_compound}",
      kind: :base_cross_two_hop,
      router: "0x2626664c2603336e57b271c5c0b26f421741e481",
      amount_out: 12_345_678_900_000_000_000_000_000,
      formatted_out: "12345678.901234567890",
      bps_vs_best: 0,
      gas_estimate: 420_000,
      params: %{
        path_symbols: ["USDC", "WETH-WRAPPED-BASE-MAINNET", "cbBTC", "NVDAX-ULTRA-LONG"],
        mid_symbol: "WETH-WRAPPED-BASE-MAINNET",
        formatted_mid_out: "0.30000000000000004"
      }
    }

    viable = [
      best,
      %{
        venue_id: "uni_v3_two_hop",
        protocol: "Uniswap V3",
        label: "Uniswap V3 · #{c.vietnamese_name} / #{c.cjk_name}",
        kind: :uniswap_v3_two_hop,
        router: "0x2626664c2603336e57b271c5c0b26f421741e481",
        amount_out: 12_100_000_000_000_000_000_000_000,
        formatted_out: "12100000.30000000000000004",
        bps_vs_best: -199,
        gas_estimate: 290_000,
        params: %{path_symbols: ["USDC", "AERO", "NVDAX-ULTRA-LONG"]}
      },
      %{
        venue_id: "aero_rtl",
        protocol: "Aerodrome",
        label: "#{c.rtl_name} · #{c.zwj_name}",
        kind: :uniswap_v3,
        router: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
        amount_out: 11_500_000_000_000_000_000_000_000,
        formatted_out: "0.30000000000000004",
        bps_vs_best: -685,
        gas_estimate: 210_000,
        params: %{}
      },
      %{
        venue_id: "xss_venue",
        protocol: "Slipstream",
        label: c.xss_literal,
        kind: :uniswap_v3,
        router: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
        amount_out: 9_800_000_000_000_000_000_000_000,
        formatted_out: "9800000.00",
        bps_vs_best: -2062,
        gas_estimate: 310_000,
        params: %{}
      }
    ]

    illiquid =
      for i <- 1..12 do
        %{
          venue_id: "illiquid_#{i}",
          protocol: "Illiquid",
          label: if(i == 1, do: c.long_url, else: "Thin Pool ##{i} · #{c.long_tag}"),
          kind: :uniswap_v3,
          router: @zero_addr,
          amount_out: 1_000_000_000_000_000 * i,
          formatted_out: "0.00000000#{i}",
          bps_vs_best: -9000 - i * 10,
          gas_estimate: 250_000,
          params: %{}
        }
      end

    spreads = [
      %{
        ticker: "NVDA",
        base_price_usd: "12345678.90",
        robinhood_price_usd: "10000000.00",
        spread_bps: c.huge_int,
        cheaper_chain: "robinhood",
        base_block: %{timestamp: 0},
        robinhood_block: %{timestamp: 0}
      },
      %{
        ticker: "NVDAX-ULTRA-LONG",
        base_price_usd: "12345678.90",
        robinhood_price_usd: "10000000.00",
        spread_bps: 14_200,
        cheaper_chain: "robinhood",
        base_block: %{timestamp: 0},
        robinhood_block: %{timestamp: 0}
      },
      %{
        ticker: "X",
        base_price_usd: "0.30000000000000004",
        robinhood_price_usd: "0.42",
        spread_bps: -425,
        cheaper_chain: "base",
        base_block: %{timestamp: DateTime.to_unix(c.future_dt)},
        robinhood_block: %{timestamp: DateTime.to_unix(c.future_dt)}
      },
      %{
        ticker: c.xss_literal,
        base_price_usd: "199.99",
        robinhood_price_usd: "199.99",
        spread_bps: 0,
        cheaper_chain: "parity",
        base_block: %{timestamp: 0},
        robinhood_block: %{timestamp: 0}
      },
      %{
        ticker: c.cjk_name,
        base_price_usd: "987654.321",
        robinhood_price_usd: "876543.210",
        spread_bps: 1267,
        cheaper_chain: "robinhood",
        base_block: %{timestamp: 0},
        robinhood_block: %{timestamp: 0}
      },
      %{
        ticker: c.rtl_name,
        base_price_usd: "42.50",
        robinhood_price_usd: "55.00",
        spread_bps: -2273,
        cheaper_chain: "base",
        base_block: %{timestamp: 0},
        robinhood_block: %{timestamp: 0}
      }
    ]

    %{
      chain: :base,
      chains: [:base, :robinhood],
      assets: extra_assets,
      sell: "USDC",
      buy: "NVDAX-ULTRA-LONG",
      sell_asset: sell_asset,
      buy_asset: buy_asset,
      asset_pair: {:base, "USDC", "NVDAX-ULTRA-LONG"},
      amount: "12345678.90",
      slippage_bps: 300,
      balances: %{sell: 12_345_678_900_000, buy: 987_654_321_000_000_000_000},
      rate: AsyncResult.ok(Decimal.new("1")),
      quote:
        AsyncResult.ok(%{
          chain: :base,
          block: %{number: c.million * 1_000, timestamp: 0},
          sell: sell_asset,
          buy: buy_asset,
          amount_in: 12_345_678_900_000,
          formatted_in: "12345678.90",
          slippage_bps: 300,
          best: best,
          min_amount_out: 11_975_308_533_000_000_000_000_000,
          formatted_min_out: "11975308.53300000000000004",
          quotes: viable ++ illiquid,
          warnings: [c.long_paragraph, c.xss_literal],
          execution_price: "1.0",
          inverse_price: "1.0"
        }),
      quote_error: nil,
      counterpart: nil,
      scan: nil,
      last_scan: %{
        amount: "12345678.90",
        spreads: spreads,
        errors: [
          %{
            ticker: c.long_tag,
            chain: "robinhood",
            reason: "rpc_timeout_exceeded_after_maximum_retry_window"
          },
          %{
            ticker: c.xss_literal,
            chain: "base",
            reason: "pool_liquidity_below_minimum_threshold"
          }
        ]
      },
      plan:
        {:ok,
         %{
           goal: "optimize_yield",
           amount: "12345678.90",
           comparison: %{
             selected: c.long_role,
             rule: c.long_paragraph,
             candidates: [
               %{product: c.long_name, uplift_bps: c.huge_int, gas_breakeven_days: c.float_noise},
               %{product: c.vietnamese_name, uplift_bps: -42, gas_breakeven_days: c.huge_int},
               %{product: c.rtl_name, uplift_bps: nil, gas_breakeven_days: 1},
               %{product: c.xss_literal, uplift_bps: 14_200, gas_breakeven_days: -3}
             ]
           },
           steps: [
             %{
               tool: "autolaunch_trade_prepare_with_extremely_long_mcp_tool_name",
               condition: c.long_paragraph,
               arguments: %{"chain" => "base", "url" => c.long_url, "note" => c.xss_literal},
               bindings: %{
                 "output_amount" => "step_1.formatted_min_out_with_unbreakable_binding_path"
               }
             }
           ]
         }},
      automations: [
        %{title: c.long_role, cron: "*/5 * * * *", bundle_url: c.long_url},
        %{
          title: c.vietnamese_name <> " · " <> c.cjk_name,
          cron: "0 0 1 1 *",
          bundle_url: "/api/v1/autolaunch/feed.json"
        },
        %{
          title: c.rtl_name <> " · " <> c.zwj_name,
          cron: "30 14 * * 1-5",
          bundle_url: "/autolaunch/feed.xml"
        },
        %{title: c.xss_literal, cron: "0 0 * * *", bundle_url: "/autolaunch/feed.xml"}
      ],
      refresh_timer: nil,
      refresh_at: nil
    }
  end

  def trade(:huge) do
    c = BreakUi.catalog()
    now = System.system_time(:second)
    sell_asset = sample_trade_asset("USDC", "USD Coin", 6, "crypto", base_usdc_address(), 8453)
    buy_asset = sample_trade_asset("NVDAc", "NVIDIA (Base)", 18, "stock", @nvda_base, 8453)

    best = %{
      venue_id: "venue_1",
      protocol: "Uniswap V3",
      label: "Uniswap V3 (0.05%)",
      kind: :uniswap_v3,
      router: "0x2626664c2603336e57b271c5c0b26f421741e481",
      amount_out: 1_000_000_000_000_000_000_000,
      formatted_out: "1000.00",
      bps_vs_best: 0,
      gas_estimate: 150_000,
      params: %{}
    }

    viable =
      [best] ++
        for i <- 2..25 do
          %{
            venue_id: "venue_#{i}",
            protocol: "Aerodrome",
            label: "Base Liquidity Route ##{i}",
            kind: :uniswap_v3,
            router: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
            amount_out: (1_000 - i) * @wad,
            formatted_out: "#{1_000 - i}.00",
            bps_vs_best: -i * 10,
            gas_estimate: 160_000 + i * 1_000,
            params: %{}
          }
        end

    illiquid =
      for i <- 1..1_000 do
        %{
          venue_id: "illiquid_#{i}",
          protocol: "ThinPool",
          label: "Illiquid Pool ##{i}",
          kind: :uniswap_v3,
          router: @zero_addr,
          amount_out: 1_000_000_000_000_000,
          formatted_out: "0.001",
          bps_vs_best: -9990,
          gas_estimate: 200_000,
          params: %{}
        }
      end

    spreads = huge_trade_spreads(now)
    errors = huge_trade_errors()
    candidates = huge_trade_candidates()
    steps = huge_trade_steps()
    automations = huge_trade_automations(c)

    %{
      chain: :base,
      chains: [:base, :robinhood],
      assets: [sell_asset, buy_asset],
      sell: "USDC",
      buy: "NVDAc",
      sell_asset: sell_asset,
      buy_asset: buy_asset,
      asset_pair: {:base, "USDC", "NVDAc"},
      amount: "1000000",
      slippage_bps: 50,
      balances: %{sell: 1_000_000_000_000, buy: 500 * @wad},
      rate: AsyncResult.ok(Decimal.new("1")),
      quote:
        AsyncResult.ok(%{
          chain: :base,
          block: %{number: 25_000_000, timestamp: now},
          sell: sell_asset,
          buy: buy_asset,
          amount_in: 1_000_000_000_000,
          formatted_in: "1000000",
          slippage_bps: 50,
          best: best,
          min_amount_out: 995 * @wad,
          formatted_min_out: "995.00",
          quotes: viable ++ illiquid,
          warnings: [],
          execution_price: "1000.00",
          inverse_price: "0.001"
        }),
      quote_error: nil,
      counterpart: nil,
      scan: nil,
      last_scan: %{amount: "1000000", spreads: spreads, errors: errors},
      plan:
        {:ok,
         %{
           goal: "optimize_yield",
           amount: "1000000",
           comparison: %{
             selected: "base-vault-1",
             rule: "Highest net APY after gas breakeven across 80 candidates.",
             candidates: candidates
           },
           steps: steps
         }},
      automations: automations,
      refresh_timer: nil,
      refresh_at: nil
    }
  end

  # ---------------------------------------------------------------------------
  # 4. EarnLive (/autolaunch/earn)
  # ---------------------------------------------------------------------------

  def earn(:empty) do
    %{
      products: [],
      assets: [],
      terms: %{},
      reads: %{},
      done: nil,
      visible_limit: 25
    }
  end

  def earn(:one) do
    now = System.system_time(:second)

    p = %{
      id: "aave-usdc",
      kind: :aave_v3,
      chain_id: 8453,
      protocol: "Aave",
      market: "Aave V3 on Base",
      asset: "USDC",
      decimals: 6,
      pool: "0xa238dd80c259a72e81d7e4664a9801593f98d1c5",
      asset_address: base_usdc_address()
    }

    t = %{
      status: :open,
      rate: div(@ray, 100),
      base_rate: div(@ray, 100),
      reward_rate: 0,
      supplied: 1_000_000,
      available: 1_000_000,
      cap: 100_000_000,
      capacity: {:left, 99_000_000},
      a_token: @zero_addr,
      block: %{number: 1, timestamp: now}
    }

    %{
      products: [p],
      assets: ["USDC"],
      terms: %{p.id => AsyncResult.ok(t)},
      reads: %{p.id => 1},
      done: nil,
      visible_limit: 25
    }
  end

  def earn(:worst) do
    c = BreakUi.catalog()
    future_ts = DateTime.to_unix(c.future_dt)

    specs = [
      {"worst-1", :erc4626, 8453, "Morpho", c.long_role <> " — " <> c.german_compound,
       "SUPERLONGASSETNAME", 6,
       AsyncResult.ok(%{
         status: :open,
         rate: div(@ray * 142, 100),
         base_rate: div(@ray * 100, 100),
         reward_rate: div(@ray * 42, 100),
         supplied: 12_345_678_900_000,
         available: 9_876_543_210_000,
         cap: 20_000_000_000_000,
         capacity: {:left, 7_654_321_100_000},
         a_token: @zero_addr,
         block: %{number: 1_000_000_000, timestamp: 0}
       })},
      {"worst-2", :aave_v3, 8453, "Aave", c.vietnamese_name <> " · " <> c.cjk_name, "X", 18,
       AsyncResult.ok(%{
         status: :frozen,
         rate: 0,
         base_rate: 0,
         reward_rate: 0,
         supplied: 12_345_678 * @wad,
         available: 0,
         cap: 0,
         capacity: :full,
         a_token: @zero_addr,
         block: %{number: 25_000_000, timestamp: future_ts}
       })},
      {"worst-3", :compound_v3, 8453, "Compound", c.rtl_name, "USDC", 6,
       AsyncResult.ok(%{
         status: :paused,
         rate: div(@ray * 3_000_000_004, 1_000_000_000),
         base_rate: div(@ray * 3_000_000_004, 1_000_000_000),
         reward_rate: 0,
         supplied: 1_000_000_000_000_000,
         available: 500_000_000_000_000,
         cap: 0,
         capacity: :uncapped,
         a_token: @zero_addr,
         block: %{number: 1_284, timestamp: 0}
       })},
      {"worst-4", :erc4626, 4663, "Spark", c.zwj_name <> " " <> c.emoji_name, "USDG", 6,
       AsyncResult.ok(%{
         status: :inactive,
         rate: div(@ray * 9999, 100),
         base_rate: div(@ray * 5000, 100),
         reward_rate: div(@ray * 4999, 100),
         supplied: 1,
         available: 1,
         cap: 1,
         capacity: :full,
         a_token: @zero_addr,
         block: %{number: 42, timestamp: future_ts}
       })},
      {"worst-5", :aave_v3, 8453, "Aave", c.xss_literal, "WETH", 18,
       AsyncResult.failed(AsyncResult.loading(), :chain_unavailable)},
      {"worst-6", :erc4626, 8453, "Morpho", c.french_label <> " · " <> c.long_tag, "cbBTC", 8,
       AsyncResult.loading()}
    ]

    products =
      Enum.map(specs, fn {id, kind, cid, proto, market, asset, dec, _term} ->
        %{
          id: id,
          kind: kind,
          chain_id: cid,
          protocol: proto,
          market: market,
          asset: asset,
          decimals: dec,
          pool: "0xa238dd80c259a72e81d7e4664a9801593f98d1c5",
          asset_address: base_usdc_address()
        }
      end)

    %{
      products: products,
      assets: products |> Enum.map(& &1.asset) |> Enum.uniq(),
      terms: Map.new(specs, fn {id, _, _, _, _, _, _, term} -> {id, term} end),
      reads: Map.new(specs, fn {id, _, _, _, _, _, _, _} -> {id, 1} end),
      done: nil,
      visible_limit: 25
    }
  end

  def earn(:huge) do
    now = System.system_time(:second)

    products =
      for i <- 1..1_000 do
        asset = "AST#{rem(i, 80) + 1}"
        rh? = rem(i, 5) == 0

        %{
          id: "huge-vault-#{i}",
          kind: Enum.at([:aave_v3, :erc4626, :compound_v3], rem(i, 3)),
          chain_id: if(rh?, do: 4663, else: 8453),
          protocol: Enum.at(["Aave", "Morpho", "Compound", "Spark"], rem(i, 4)),
          market: "Vault ##{i} on #{if rh?, do: "Robinhood", else: "Base"}",
          asset: asset,
          decimals: 6,
          pool: "0xa238dd80c259a72e81d7e4664a9801593f98d1c5",
          asset_address: base_usdc_address()
        }
      end

    terms =
      Map.new(products, fn p ->
        idx = p.id |> String.trim_leading("huge-vault-") |> String.to_integer()

        {p.id,
         AsyncResult.ok(%{
           status: Enum.at([:open, :open, :open, :frozen, :paused], rem(idx, 5)),
           rate: div(@ray * (rem(idx, 20) + 1), 100),
           base_rate: div(@ray * (rem(idx, 15) + 1), 100),
           reward_rate: div(@ray * rem(idx, 5), 100),
           supplied: (100_000 + idx * 1_000) * 1_000_000,
           available: (50_000 + idx * 500) * 1_000_000,
           cap: 0,
           capacity: :uncapped,
           a_token: @zero_addr,
           block: %{number: 25_000_000 + idx, timestamp: now}
         })}
      end)

    %{
      products: products,
      assets: products |> Enum.map(& &1.asset) |> Enum.uniq(),
      terms: terms,
      reads: Map.new(products, &{&1.id, 1}),
      done: nil,
      visible_limit: 25
    }
  end

  # ---------------------------------------------------------------------------
  # 5. PortfolioLive (/autolaunch/portfolio?tab=xray|positions)
  # ---------------------------------------------------------------------------

  def portfolio(:empty) do
    now = DateTime.utc_now()

    %{
      account_control: signed_in_control(:empty),
      xray_query: @zero_addr,
      xray:
        AsyncResult.ok(%{
          network: "base",
          address: @zero_addr,
          input_name: nil,
          block: %{number: 1, timestamp: 0},
          summary: %{
            net_worth_usd: "0.00",
            spot_usd: "0.00",
            earn_usd: "0.00",
            debt_usd: "0.00",
            idle_cash_usd: "0.00",
            active_approvals: 0,
            unlimited_approvals: 0,
            approvals_status: "ok",
            health_factor: nil,
            health_status: "no_debt",
            totals_complete?: true,
            incomplete_reads: [],
            warning: nil
          },
          spot_balances: [],
          earn_positions: [],
          borrow_positions: %{
            aave_v3: %{
              status: "no_debt",
              collateral_usd: "0.00",
              debt_usd: "0.00",
              health_factor: nil
            },
            compound_v3: []
          },
          approvals: [],
          recommendations: []
        }),
      xray_error: nil,
      created_auctions: %Read{state: :empty, value: [], read_at: now},
      agent_drafts: %Read{state: :empty, value: [], read_at: now},
      stocks_draft: %Read{state: :empty, value: [], read_at: now},
      bids: AsyncResult.ok([]),
      robinhood_positions: AsyncResult.ok([]),
      books: AsyncResult.ok(%{}),
      token_holdings: AsyncResult.ok([]),
      earn_positions: AsyncResult.ok([]),
      rates: AsyncResult.ok(sample_rates()),
      read_at: %{bids: now, token_holdings: now, robinhood_positions: now, books: now},
      revoke_done: nil
    }
  end

  def portfolio(:one) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    a1 = sample_auction(1, title: c.short_name, token_symbol: "X", state: :active)
    a2 = sample_auction(2, title: c.two_letter_name, token_symbol: "A", state: :graduated)
    t2 = sample_token(2, a2, price_quote: "1.0", market_cap: Decimal.new("1000"))

    %{
      account_control: signed_in_control(:one),
      xray_query: "x.base.eth",
      xray:
        AsyncResult.ok(%{
          network: "base",
          address: @sample_wallet,
          input_name: "x.base.eth",
          block: %{number: 1, timestamp: DateTime.to_unix(now)},
          summary: %{
            net_worth_usd: "1.00",
            spot_usd: "1.00",
            earn_usd: "1.00",
            debt_usd: "0.00",
            idle_cash_usd: "1.00",
            active_approvals: 1,
            unlimited_approvals: 1,
            approvals_status: "ok",
            health_factor: nil,
            health_status: "no_debt",
            totals_complete?: true,
            incomplete_reads: [],
            warning: nil
          },
          spot_balances: [
            %{
              symbol: "USDC",
              name: "USD Coin",
              balance: "1.00",
              usd_value: "1.00",
              trade_url: "/autolaunch/trade?sell=USDC&buy=ETH",
              earn_url: "/autolaunch/earn?asset=USDC"
            },
            %{
              symbol: "X",
              name: "X",
              balance: "0.0001",
              usd_value: "0.00",
              trade_url: "/autolaunch/trade",
              earn_url: nil
            }
          ],
          earn_positions: [
            %{
              product_id: "aave-usdc",
              market: "Aave V3 on Base",
              asset: "USDC",
              balance: "1.00",
              apy_percent: 4.25,
              usd_value: "1.00",
              manage_url: "/autolaunch/earn?product=aave-usdc"
            }
          ],
          borrow_positions: %{
            aave_v3: %{
              status: "no_debt",
              collateral_usd: "0.00",
              debt_usd: "0.00",
              health_factor: nil
            },
            compound_v3: []
          },
          approvals: [
            %{
              token_symbol: "USDC",
              token_address: base_usdc_address(),
              spender_label: "Uniswap Permit2",
              spender_address: "0x000000000022d473030f116ddee9f6b43ac78ba3",
              allowance: "Unlimited",
              unlimited?: true
            }
          ],
          recommendations: [
            %{
              severity: "info",
              title: "1 idle dollar detected",
              detail: "Deposit into Aave V3 USDC.",
              action_url: "/autolaunch/earn",
              action_label: "Earn"
            }
          ]
        }),
      xray_error: nil,
      created_auctions: %Read{state: :ready, value: [a1], read_at: now},
      agent_drafts: %Read{
        state: :ready,
        value: [%{name: c.short_name, symbol: "X", image: nil}],
        read_at: now
      },
      stocks_draft: %Read{state: :empty, value: [], read_at: now},
      bids:
        AsyncResult.ok([
          sample_bid(1, a1, status: :active, amount: "1.0", max_price: "0.5"),
          sample_bid(2, a2, status: :claimed, amount: "1.0", max_price: "0.5", token: t2)
        ]),
      robinhood_positions: AsyncResult.ok([]),
      books: AsyncResult.ok(%{}),
      token_holdings:
        AsyncResult.ok([
          %{
            chain: :base,
            address: a2.token_address,
            name: a2.title,
            symbol: a2.token_symbol,
            unit: a2.quote_token_symbol,
            held: Decimal.new("1"),
            staked: Decimal.new("1"),
            claimable: [],
            token: t2
          }
        ]),
      earn_positions: AsyncResult.ok([]),
      rates: AsyncResult.ok(sample_rates()),
      read_at: %{bids: now, token_holdings: now, robinhood_positions: now, books: now},
      revoke_done: nil
    }
  end

  def portfolio(:worst) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    auctions = worst_auctions(now)
    [a1, a2, a3, a4, a5, a6 | _] = auctions

    t2 =
      sample_token(2, %{a2 | state: :graduated},
        price_quote: "12345.67",
        market_cap: Decimal.new("12345678.90")
      )

    t4 =
      sample_token(4, %{a4 | state: :graduated},
        price_quote: "0.30000000000000004",
        market_cap: Decimal.new("42")
      )

    t6 = sample_token(6, %{a6 | state: :graduated}, price_quote: nil, market_cap: nil)

    %{
      account_control: signed_in_control(:worst),
      xray_query: "bartholomew-montgomery-fitzwilliam-iii.base.eth",
      xray:
        AsyncResult.ok(%{
          network: "base",
          address: @sample_wallet,
          input_name: "bartholomew-montgomery-fitzwilliam-iii.base.eth",
          block: %{number: 99_999_999, timestamp: 0},
          summary: %{
            net_worth_usd: "12345678.90",
            spot_usd: "2469135.69",
            earn_usd: "9876543.21",
            debt_usd: "4567890.12",
            idle_cash_usd: "1000000.00",
            active_approvals: c.huge_int,
            unlimited_approvals: 142,
            approvals_status: "incomplete",
            health_factor: "1.03000000000000004",
            health_status: "at_risk",
            totals_complete?: false,
            incomplete_reads: ["compound_v3"],
            warning: c.long_paragraph
          },
          spot_balances: [
            %{
              symbol: "SUPERLONGTOKEN",
              name: c.long_name <> " · " <> c.german_compound,
              balance: "12345678.90123456789",
              usd_value: "12345678.90",
              trade_url: "/autolaunch/trade",
              earn_url: "/autolaunch/earn"
            },
            %{
              symbol: "X",
              name: c.vietnamese_name <> " / " <> c.cjk_name,
              balance: "0.30000000000000004",
              usd_value: nil,
              trade_url: "/autolaunch/trade",
              earn_url: nil
            },
            %{
              symbol: "RTL",
              name: c.rtl_name <> " " <> c.zwj_name,
              balance: "1000000.0",
              usd_value: "999999.99",
              trade_url: "/autolaunch/trade",
              earn_url: "/autolaunch/earn"
            },
            %{
              symbol: "XSS",
              name: c.xss_literal,
              balance: "42.5",
              usd_value: "42.50",
              trade_url: "/autolaunch/trade",
              earn_url: nil
            },
            %{
              symbol: "DUST1",
              name: c.long_role,
              balance: "0.00000001",
              usd_value: "0.00",
              trade_url: "/autolaunch/trade",
              earn_url: nil
            },
            %{
              symbol: "DUST2",
              name: c.xss_literal,
              balance: "0.00000002",
              usd_value: "0.00",
              trade_url: "/autolaunch/trade",
              earn_url: nil
            }
          ],
          earn_positions: [
            %{
              product_id: "morpho-worst",
              market: c.long_role <> " — " <> c.german_compound,
              asset: "SUPERLONGASSET",
              balance: "9876543.210000001",
              apy_percent: 142.3456,
              usd_value: "9876543.21",
              manage_url: "/autolaunch/earn"
            },
            %{
              product_id: "aave-worst",
              market: c.vietnamese_name <> " · " <> c.rtl_name,
              asset: "USDC",
              balance: "0.30000000000000004",
              apy_percent: c.float_noise,
              usd_value: nil,
              manage_url: "/autolaunch/earn"
            },
            %{
              product_id: "xss-worst",
              market: c.xss_literal,
              asset: "X",
              balance: "1284",
              apy_percent: 0.0,
              usd_value: "1284.00",
              manage_url: "/autolaunch/earn"
            }
          ],
          borrow_positions: %{
            aave_v3: %{
              status: "at_risk",
              collateral_usd: "5123456.78",
              debt_usd: "4567890.12",
              health_factor: "1.03000000000000004"
            },
            compound_v3: [
              %{
                market: c.long_role,
                debt: "123456.789",
                asset: "USDC",
                usd_value: "123456.79"
              },
              %{
                market: c.xss_literal,
                debt: "0.30000000000000004",
                asset: "WETH",
                usd_value: nil
              }
            ]
          },
          approvals: [
            %{
              token_symbol: "SUPERLONGTOKEN",
              token_address: base_usdc_address(),
              spender_label: c.long_url,
              spender_address: "0x000000000022d473030f116ddee9f6b43ac78ba3",
              allowance: "Unlimited",
              unlimited?: true
            },
            %{
              token_symbol: "USDC",
              token_address: base_usdc_address(),
              spender_label: c.long_role <> " (" <> c.rtl_name <> ")",
              spender_address: "0x2626664c2603336e57b271c5c0b26f421741e481",
              allowance: "12345678901234.567890",
              unlimited?: false
            },
            %{
              token_symbol: "X",
              token_address: @weth_base,
              spender_label: c.xss_literal,
              spender_address: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
              allowance: "0.30000000000000004",
              unlimited?: false
            }
          ],
          recommendations: [
            %{
              severity: "critical",
              title: "Aave Health Factor critically low · " <> c.long_status,
              detail: c.long_paragraph,
              action_url: "#wallet-xray-approvals",
              action_label: "Inspect approvals now"
            },
            %{
              severity: "warning",
              title: c.vietnamese_name <> " · " <> c.xss_literal,
              detail: c.multiline,
              action_url: "/autolaunch/earn",
              action_label: "Compare live Earn vaults"
            },
            %{
              severity: "info",
              title: c.rtl_name <> " " <> c.zwj_name,
              detail: c.long_url,
              action_url: "/autolaunch/trade",
              action_label: "Swap"
            }
          ]
        }),
      xray_error: nil,
      created_auctions: %Read{
        state: :ready,
        value: [a1, a2, a3, a4, a5, %{a6 | title: nil, token_symbol: "UNTITLED"}],
        read_at: now
      },
      agent_drafts: %Read{
        state: :ready,
        value: [
          %{name: c.long_name, symbol: "BARTHOLOMEW", image: c.broken_img},
          %{name: c.vietnamese_name, symbol: "NGUYEN", image: nil},
          %{name: c.rtl_name <> " " <> c.zwj_name, symbol: "RTL", image: c.broken_img},
          %{name: c.xss_literal, symbol: "XSS", image: nil},
          %{name: nil, symbol: nil, image: nil}
        ],
        read_at: now
      },
      stocks_draft: %Read{
        state: :ready,
        value: [
          %{
            name: c.german_compound,
            symbol: "DONAU",
            image: c.broken_img,
            stock_address: @nvda_base
          }
        ],
        read_at: now
      },
      bids:
        AsyncResult.ok([
          sample_bid(1, a1,
            status: :active,
            amount: "12345678.90",
            max_price: "0.30000000000000004"
          ),
          sample_bid(2, a2,
            status: :claimable,
            amount: "999999.99",
            max_price: "1284.5",
            token: t2
          ),
          sample_bid(3, %{a3 | state: :failed},
            status: :returnable,
            amount: "42.5",
            max_price: "1.0"
          ),
          sample_bid(4, a4, status: :awaiting_claim, amount: "1", max_price: "0.00000001"),
          sample_bid(5, a5, status: :claimed, amount: "500000", max_price: "100", token: t4),
          sample_bid(6, a6, status: :returned, amount: "1284", max_price: "12.84")
        ]),
      robinhood_positions: AsyncResult.ok([]),
      books: AsyncResult.ok(%{}),
      token_holdings:
        AsyncResult.ok([
          %{
            chain: :base,
            address: a2.token_address,
            name: a2.title,
            symbol: a2.token_symbol,
            unit: a2.quote_token_symbol,
            held: Decimal.new("12345678.90"),
            staked: Decimal.new("9876543.21"),
            claimable: [
              %{amount: Decimal.new("1284.50"), symbol: "USDC"},
              %{amount: Decimal.new("0.30000000000000004"), symbol: a2.token_symbol}
            ],
            token: t2
          },
          %{
            chain: :robinhood,
            address: a4.token_address,
            name: a4.title,
            symbol: a4.token_symbol,
            unit: a4.quote_token_symbol,
            held: Decimal.new("0.30000000000000004"),
            staked: Decimal.new("0"),
            claimable: [],
            token: t4
          },
          %{
            chain: :base,
            address: a6.token_address,
            name: a6.title,
            symbol: a6.token_symbol,
            unit: a6.quote_token_symbol,
            held: Decimal.new("1"),
            staked: Decimal.new("0"),
            claimable: [],
            token: t6
          }
        ]),
      earn_positions: AsyncResult.ok([]),
      rates: AsyncResult.ok(sample_rates()),
      read_at: %{bids: now, token_holdings: now, robinhood_positions: now, books: now},
      revoke_done: nil
    }
  end

  def portfolio(:huge) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    {spot_primary, spot_dust, earn_pos, approvals, recs} = huge_portfolio_xray_lists()
    {created, drafts, open_bids, past_bids, holdings} = huge_portfolio_activity_lists(c)

    %{
      account_control: signed_in_control(:huge),
      xray_query: @sample_wallet,
      xray:
        AsyncResult.ok(%{
          network: "base",
          address: @sample_wallet,
          input_name: "whale.base.eth",
          block: %{number: 25_000_000, timestamp: DateTime.to_unix(now)},
          summary: %{
            net_worth_usd: "12345678.90",
            spot_usd: "6000000.00",
            earn_usd: "6345678.90",
            debt_usd: "1000000.00",
            idle_cash_usd: "250000.00",
            active_approvals: 1_000,
            unlimited_approvals: 250,
            approvals_status: "ok",
            health_factor: "2.45",
            health_status: "safe",
            totals_complete?: true,
            incomplete_reads: [],
            warning: nil
          },
          spot_balances: spot_primary ++ spot_dust,
          earn_positions: earn_pos,
          borrow_positions: %{
            aave_v3: %{
              status: "safe",
              collateral_usd: "3000000.00",
              debt_usd: "1000000.00",
              health_factor: "2.45"
            },
            compound_v3:
              for i <- 1..25 do
                %{
                  market: "Compound Market ##{i}",
                  debt: "#{i * 100}.00",
                  asset: "USDC",
                  usd_value: "#{i * 100}.00"
                }
              end
          },
          approvals: approvals,
          recommendations: recs
        }),
      xray_error: nil,
      created_auctions: %Read{state: :ready, value: created, read_at: now},
      agent_drafts: %Read{state: :ready, value: drafts, read_at: now},
      stocks_draft: %Read{state: :empty, value: [], read_at: now},
      bids: AsyncResult.ok(open_bids ++ past_bids),
      robinhood_positions: AsyncResult.ok([]),
      books: AsyncResult.ok(%{}),
      token_holdings: AsyncResult.ok(holdings),
      earn_positions: AsyncResult.ok([]),
      rates: AsyncResult.ok(sample_rates()),
      read_at: %{bids: now, token_holdings: now, robinhood_positions: now, books: now},
      revoke_done: nil
    }
  end

  # ---------------------------------------------------------------------------
  # 6. UpcomingLive & StockLive (/autolaunch/stocks & /autolaunch/stocks/:symbol)
  # ---------------------------------------------------------------------------

  def upcoming(:empty) do
    %{stocks: [], count: 0, spreads: %{}}
  end

  def upcoming(:one) do
    s = sample_stock("X", "X", "base", "available")

    %{
      stocks: [s],
      count: 1,
      spreads: %{"X" => %{label: "+1 bp", title: "Base +1 bp", url: "/autolaunch/trade"}}
    }
  end

  def upcoming(:worst) do
    c = BreakUi.catalog()

    stocks = [
      sample_stock(
        "NVDAX-ULTRA-LONG-BASE-TICKER",
        c.long_name <> " Semiconductor Holdings Corp.",
        "base",
        "available",
        status: c.long_status,
        blocker: c.long_paragraph,
        company_url: c.long_url,
        covered_calls_available: true
      ),
      sample_stock("X", c.short_name, "base", "available", company_url: nil, view_url: nil),
      sample_stock("DONAU", c.german_compound, "robinhood", "available", company_url: c.long_url),
      sample_stock("NGUYEN", c.vietnamese_name, "base", "soon", blocker: c.multiline),
      sample_stock("CJK", c.cjk_name <> "株式会社", "robinhood", "soon"),
      sample_stock("RTL", c.rtl_name, "base", "feed_required",
        feed_address: nil,
        feed_status: "missing",
        blocker: "Chainlink feed missing · " <> c.long_paragraph
      ),
      sample_stock("ZWJ", c.zwj_name <> " " <> c.emoji_name, "robinhood", "feed_required",
        token_address: nil,
        feed_address: nil
      ),
      sample_stock("XSS", c.xss_literal, "base", "available")
    ]

    spreads = %{
      "NVDAX-ULTRA-LONG-BASE-TICKER" => %{
        label: "+1,284 bps · Base cheaper (unverified wide venue spread)",
        title: c.long_paragraph,
        url: "/autolaunch/trade"
      },
      "X" => %{label: "-42.5 bps", title: "Negative spread", url: "/autolaunch/trade"},
      "XSS" => %{label: c.xss_literal, title: c.xss_literal, url: "/autolaunch/trade"}
    }

    %{stocks: stocks, count: length(stocks), spreads: spreads}
  end

  def upcoming(:huge) do
    stocks =
      for i <- 1..1_000 do
        chain = if rem(i, 2) == 0, do: "base", else: "robinhood"
        avail = Enum.at(["available", "soon", "feed_required"], rem(i, 3))
        sample_stock("STK#{i}", "Tokenized Equity Corporation ##{i}", chain, avail)
      end

    spreads =
      Map.new(Enum.take(stocks, 100), fn s ->
        {s.symbol,
         %{
           label: "+#{rem(String.length(s.symbol) * 37, 900)} bps",
           title: "Spread",
           url: "/autolaunch/trade"
         }}
      end)

    %{stocks: stocks, count: length(stocks), spreads: spreads}
  end

  def stock(symbol, :empty) do
    s =
      sample_stock(symbol, symbol, "base", "feed_required",
        token_address: nil,
        feed_address: nil,
        company_url: nil,
        view_url: nil,
        tradeable_now: false,
        launch_url: nil,
        trade_url: nil,
        pools: [],
        sibling: nil,
        status: nil,
        blocker: nil
      )

    %{stock: s, chain: :base, spreads: %{}}
  end

  def stock(symbol, :one) do
    s = sample_stock(symbol, "One Equity", "base", "available")

    %{
      stock: s,
      chain: :base,
      spreads: %{symbol => %{label: "+1 bp", title: "+1 bp", url: "/autolaunch/trade"}}
    }
  end

  def stock(symbol, :worst) do
    c = BreakUi.catalog()
    pools = for i <- 1..12, do: worst_stock_pool(i, c)

    s =
      sample_stock(
        symbol,
        c.long_name <> " · " <> c.vietnamese_name <> " · " <> c.rtl_name,
        "base",
        "available",
        status: c.long_status,
        blocker: c.long_paragraph,
        company_url: c.long_url,
        view_url: c.long_url,
        covered_calls_available: true,
        pools: pools,
        sibling: %{
          chain: "robinhood",
          symbol: "NVDAX-ROBINHOOD-LONG",
          url: "/autolaunch/stocks/NVDA"
        }
      )

    %{
      stock: s,
      chain: :base,
      spreads: %{
        symbol => %{
          label: "+1,284 bps · Base cheaper",
          title: c.long_paragraph,
          url: "/autolaunch/trade"
        }
      }
    }
  end

  def stock(symbol, :huge) do
    pools =
      for i <- 1..120 do
        %{
          "venue" => "Liquidity Venue ##{i}",
          "kind" => "v3",
          "identifier" => addr_n(i),
          "manager" => nil,
          "liquidity_usd" => 10_000.0 + i * 500.25,
          "observed_at" => "2026-06-01T12:00:00Z",
          "buy_url" => "/autolaunch/trade",
          "historical" => false
        }
      end

    s = sample_stock(symbol, "High-Pool Stock #{symbol}", "base", "available", pools: pools)
    %{stock: s, chain: :base, spreads: %{}}
  end

  # ---------------------------------------------------------------------------
  # 7. CoveredCallsLive (/autolaunch/stock/covered-call)
  # ---------------------------------------------------------------------------

  def covered_calls(:empty) do
    now = System.system_time(:second)
    dt = DateTime.from_unix!(now)
    m = sample_cc_market("NVDAc")

    %{
      market: m,
      chain_id: 8453,
      book:
        AsyncResult.ok(%{
          market: m,
          unit: @wad,
          multiplier: @wad,
          effective_at: 0,
          price: %{answer: 13_500_000_000, decimals: 8, updated_at: now},
          block: 1,
          now: now,
          read_at: dt,
          listings: [],
          listings_total: 0,
          bids: [],
          bids_total: 0
        }),
      quote: %Read{state: :empty, read_at: dt},
      line: []
    }
  end

  def covered_calls(:one) do
    now = System.system_time(:second)
    dt = DateTime.from_unix!(now)
    m = sample_cc_market("NVDAc")
    exp = List.first(Terms.expiries(now))

    listing = %{
      id: 1,
      seller: @sample_wallet,
      amount: @wad,
      filled: 0,
      strike_per_token: 150_000_000,
      premium_per_token: 5_000_000,
      expiry: exp,
      stock_returned: false,
      strike_paid: 0,
      strike_collected: 0
    }

    bid = %{
      id: 1,
      bidder: @sample_wallet,
      amount: @wad,
      filled: 0,
      strike_per_token: 145_000_000,
      premium_per_token: 4_000_000,
      expiry: exp,
      min_sale: @wad,
      refund_due: 0
    }

    %{
      market: m,
      chain_id: 8453,
      book:
        AsyncResult.ok(%{
          market: m,
          unit: @wad,
          multiplier: @wad,
          effective_at: 0,
          price: %{answer: 13_500_000_000, decimals: 8, updated_at: now},
          block: 1,
          now: now,
          read_at: dt,
          listings: [listing],
          listings_total: 1,
          bids: [bid],
          bids_total: 1
        }),
      quote: sample_cc_quote(exp, @wad, 150_000_000, 5_000_000, 0.0367, dt),
      line: [[now * 1_000, 135.0]]
    }
  end

  def covered_calls(:worst) do
    c = BreakUi.catalog()
    now = System.system_time(:second)
    dt = c.epoch_dt
    m = sample_cc_market("NVDAX-ULTRA-LONG")
    exps = Terms.expiries(now)
    exp1 = Enum.at(exps, 0)
    exp2 = Enum.at(exps, 1) || exp1 + 604_800
    exp3 = Enum.at(exps, 2) || exp2 + 604_800

    listings = [
      %{
        id: 1,
        seller: @sample_wallet,
        amount: 1_284 * @wad,
        filled: 0,
        strike_per_token: 12_345_678_900_000,
        premium_per_token: 999_999_990_000,
        expiry: exp1,
        stock_returned: false,
        strike_paid: 0,
        strike_collected: 0
      },
      %{
        id: 2,
        seller: @sample_wallet,
        amount: 1,
        filled: 0,
        strike_per_token: 1,
        premium_per_token: 1,
        expiry: exp2,
        stock_returned: false,
        strike_paid: 0,
        strike_collected: 0
      },
      %{
        id: 3,
        seller: @sample_wallet,
        amount: 1_000_000 * @wad,
        filled: 142 * @wad,
        strike_per_token: 99_999_999_990_000,
        premium_per_token: 12_345_678_900_000,
        expiry: exp3,
        stock_returned: false,
        strike_paid: 0,
        strike_collected: 0
      }
    ]

    bids = [
      %{
        id: 101,
        bidder: @sample_wallet,
        amount: 1_284 * @wad,
        filled: 0,
        strike_per_token: 12_345_678_900_000,
        premium_per_token: 888_888_880_000,
        expiry: exp1,
        min_sale: 42 * @wad,
        refund_due: 0
      },
      %{
        id: 102,
        bidder: @sample_wallet,
        amount: 1_000_000 * @wad,
        filled: 500_000 * @wad,
        strike_per_token: 500_000_000,
        premium_per_token: 123_456_780_000,
        expiry: exp2,
        min_sale: @wad,
        refund_due: 0
      }
    ]

    presets = [
      %{
        strike_per_token: 12_345_678_900_000,
        above_reference: 142.3456,
        suggested_premium_per_token: 1_234_567_890_000
      },
      %{
        strike_per_token: 24_691_357_800_000,
        above_reference: 1_284.5,
        suggested_premium_per_token: 999_999_990_000
      },
      %{
        strike_per_token: 99_999_999_990_000,
        above_reference: 9_999.99,
        suggested_premium_per_token: 123_456_780_000
      }
    ]

    quote_val = %{
      expiry: exp1,
      amount: 1_284 * @wad,
      strike_per_token: 24_691_357_800_000,
      premium_per_token: 999_999_990_000,
      suggested_premium_per_token: 999_999_990_000,
      presets: presets,
      receipt: %{
        reference_value: 15_851_851_707_600_000,
        premium: 1_283_999_987_160_000,
        fee: 12_839_999_871_600,
        net_premium: 1_271_159_987_288_400,
        strike: 31_703_703_415_200_000,
        net_premium_yield: 14.23456789
      }
    }

    ticket_fields = %{
      "amount" => "1284",
      "expiry" => Integer.to_string(exp1),
      "strike" => "1",
      "custom" => "",
      "premium" => nil
    }

    %{
      market: m,
      chain_id: 8453,
      book:
        AsyncResult.ok(%{
          market: m,
          unit: @wad,
          multiplier: 1_000_000_000_000_000_000 + 300_000_000_000_000_004,
          effective_at: 0,
          price: %{answer: 1_234_567_890_000_000, decimals: 8, updated_at: 0},
          block: 99_999_999,
          now: now,
          read_at: dt,
          listings: listings,
          listings_total: c.huge_int,
          bids: bids,
          bids_total: c.huge_int
        }),
      quote: %Read{state: :ready, value: quote_val, read_at: dt},
      fields: %{sell: ticket_fields, bid: ticket_fields},
      line:
        for i <- 0..30 do
          {(now - (30 - i) * 3600) * 1_000, 12_345_678.9 + i * 1000.0}
        end
        |> Enum.map(&Tuple.to_list/1)
    }
  end

  def covered_calls(:huge) do
    now = System.system_time(:second)
    dt = DateTime.from_unix!(now)
    m = sample_cc_market("NVDAc")
    exps = Terms.expiries(now)
    exp = List.first(exps)

    listings =
      for i <- 1..1_000 do
        %{
          id: i,
          seller: addr_n(i),
          amount: (10 + i) * @wad,
          filled: 0,
          strike_per_token: (140 + rem(i, 80)) * 1_000_000,
          premium_per_token: (2 + rem(i, 15)) * 1_000_000,
          expiry: Enum.at(exps, rem(i, length(exps))),
          stock_returned: false,
          strike_paid: 0,
          strike_collected: 0
        }
      end

    bids =
      for i <- 1..1_000 do
        %{
          id: 10_000 + i,
          bidder: addr_n(10_000 + i),
          amount: (5 + i) * @wad,
          filled: 0,
          strike_per_token: (135 + rem(i, 70)) * 1_000_000,
          premium_per_token: (1 + rem(i, 12)) * 1_000_000,
          expiry: Enum.at(exps, rem(i, length(exps))),
          min_sale: @wad,
          refund_due: 0
        }
      end

    %{
      market: m,
      chain_id: 8453,
      book:
        AsyncResult.ok(%{
          market: m,
          unit: @wad,
          multiplier: @wad,
          effective_at: 0,
          price: %{answer: 13_500_000_000, decimals: 8, updated_at: now},
          block: 25_000_000,
          now: now,
          read_at: dt,
          listings: listings,
          listings_total: 1_000,
          bids: bids,
          bids_total: 1_000
        }),
      quote: sample_cc_quote(exp, @wad, 150_000_000, 5_000_000, 0.0367, dt),
      line:
        for i <- 0..60 do
          [(now - (60 - i) * 3600) * 1_000, 130.0 + rem(i, 12)]
        end
    }
  end

  # ---------------------------------------------------------------------------
  # 8. ExposureLive (/autolaunch/stock/isolated-afters)
  # ---------------------------------------------------------------------------

  def exposure(:empty) do
    %{
      all: [],
      address: nil,
      catalog: %{},
      reading: AsyncResult.ok(nil)
    }
  end

  def exposure(:one) do
    now = System.system_time(:second)
    addr = addr_n(1)

    %{
      all: [addr],
      address: addr,
      catalog: %{addr => "AMZNc · 1 day · Live"},
      reading:
        AsyncResult.ok(
          sample_exposure_series(addr, now,
            symbol: "X",
            name: "X",
            boundaries: [now - 3600, now + 82_800],
            prints: [
              %{
                index: 0,
                at: now - 3600,
                open?: false,
                price: 100 * @wad,
                night: 50 * @wad,
                day: 50 * @wad
              }
            ],
            max_report_delay: 86_400
          )
        )
    }
  end

  def exposure(:worst) do
    c = BreakUi.catalog()
    now = System.system_time(:second)
    addrs = for i <- 1..6, do: addr_n(200 + i)
    [a1, a2, a3, a4, a5, a6] = addrs

    catalog = %{
      a1 => "#{c.long_name} · 1,284 days · Live",
      a2 => "#{c.vietnamese_name} · #{c.cjk_name}",
      a3 => c.rtl_name,
      a4 => c.zwj_name <> " " <> c.emoji_name,
      a5 => c.xss_literal,
      a6 => "X"
    }

    boundaries = [0 | for(i <- 1..15, do: DateTime.to_unix(c.future_dt) + i * 43_200)]

    prints =
      for i <- 0..24 do
        %{
          index: i,
          at: if(i == 0, do: 0, else: now - (25 - i) * 43_200),
          open?: rem(i, 2) == 1,
          price: 12_345_678_900_000_000_000_000_000 + i * @wad,
          night: 12_345_678_000_000_000_000_000_000,
          day: 900_000_000_000_000_000
        }
      end

    series =
      sample_exposure_series(a1, now,
        symbol: "AMZNX-ULTRA-LONG",
        name: c.long_name,
        boundaries: boundaries,
        prints: prints,
        settled: length(prints),
        price: 12_345_678_900_000_000_000_000_000,
        night: 12_345_678_000_000_000_000_000_000,
        day: 900_000_000_000_000_000,
        accounted: 1_284_000 * @wad,
        deposit_cap: 10_000_000 * @wad,
        max_report_delay: 86_400 * c.huge_int,
        read_at: c.epoch_dt,
        overnight_symbol: "AMZNX-ULTRA-LONG-AFTER-HOURS-LEDGER-TOKEN",
        session_symbol: "AMZNX-ULTRA-LONG-MARKET-HOURS-LEDGER-TOKEN"
      )

    %{
      all: addrs,
      address: a1,
      catalog: catalog,
      reading: AsyncResult.ok(series)
    }
  end

  def exposure(:huge) do
    now = System.system_time(:second)
    addrs = for i <- 1..60, do: addr_n(500 + i)
    active_addr = List.last(addrs)

    catalog =
      Map.new(Enum.with_index(addrs, 1), fn {a, i} ->
        {a, "AMZNc Series ##{i} · 30d · #{if i == 60, do: "Live", else: "Ended"}"}
      end)

    prints =
      for i <- 0..999 do
        p = (200 + rem(i * 7, 50)) * @wad

        %{
          index: i,
          at: now - (1_000 - i) * 43_200,
          open?: rem(i, 2) == 1,
          price: p,
          night: div(p, 2),
          day: div(p, 2)
        }
      end

    boundaries = for i <- 0..1_000, do: now - (1_000 - i) * 43_200

    series =
      sample_exposure_series(active_addr, now,
        symbol: "AMZNc",
        name: "Amazon (Base)",
        boundaries: boundaries,
        prints: prints,
        settled: 1_000,
        price: 220 * @wad,
        night: 115 * @wad,
        day: 105 * @wad
      )

    %{
      all: addrs,
      address: active_addr,
      catalog: catalog,
      reading: AsyncResult.ok(series)
    }
  end

  # ---------------------------------------------------------------------------
  # 9. RegentLive (/autolaunch/regent & /autolaunch/convert)
  # ---------------------------------------------------------------------------

  def regent(:empty) do
    c = BreakUi.catalog()

    %{
      overview_loaded?: true,
      convert_loaded?: true,
      facts:
        AsyncResult.ok(
          sample_regent_facts(
            block_number: 1,
            total_supply: "0",
            circulating_supply: "0",
            total_staked: "0",
            revenue_share_denominator: "1",
            staked_share_bps: 0,
            staked_denominator_share: Decimal.new("0"),
            price_usd: :unavailable,
            emission_apr_percent: "0",
            usdc_received_lifetime: "0",
            usdc_credited_lifetime: "0",
            usdc_treasury_lifetime: "0",
            deposits_7d: %{
              count: 0,
              from_block: 0,
              to_block: 0,
              sources: zero_regent_sources(),
              total: %{received: "0", stakers: "0", treasury: "0"}
            },
            locked_until: c.epoch_dt,
            vested_by: c.epoch_dt
          )
        ),
      base_lane: AsyncResult.ok(nil),
      robinhood_lane: AsyncResult.ok(nil),
      convert_base: AsyncResult.ok([]),
      convert_robinhood: AsyncResult.ok([]),
      convert_base_names: [],
      convert_robinhood_names: []
    }
  end

  def regent(:one) do
    now = DateTime.utc_now()

    a_base =
      sample_auction(1,
        title: "X",
        token_symbol: "X",
        state: :graduated,
        kind: :stocks,
        quote_token_symbol: "NVDAc"
      )

    a_rh =
      sample_auction(2,
        title: "A",
        token_symbol: "A",
        state: :graduated,
        chain_id: 4663,
        kind: :stocks,
        quote_token_symbol: "NVDA"
      )

    %{
      overview_loaded?: true,
      convert_loaded?: true,
      facts:
        AsyncResult.ok(
          sample_regent_facts(
            block_number: 1,
            deposits_7d: %{
              count: 1,
              from_block: 1,
              to_block: 2,
              sources: [
                {:memestock_base, %{received: "1.00", stakers: "0.50", treasury: "0.50"}},
                {:token_splitters, %{received: "0", stakers: "0", treasury: "0"}},
                {:robinhood, %{received: "0", stakers: "0", treasury: "0"}},
                {:unattributed, %{received: "0", stakers: "0", treasury: "0"}}
              ],
              total: %{received: "1.00", stakers: "0.50", treasury: "0.50"}
            },
            locked_until: now,
            vested_by: DateTime.add(now, 86_400, :second)
          )
        ),
      base_lane:
        AsyncResult.ok(%{
          block: 1,
          waiting: [%{symbol: "NVDAc", amount: Decimal.new("1")}],
          converted: [%{symbol: "NVDAc", amount: Decimal.new("1")}],
          paid_usdc: "1.00"
        }),
      robinhood_lane:
        AsyncResult.ok(%{
          block: 1,
          waiting: [%{symbol: "NVDA", amount: Decimal.new("1")}],
          converted: [],
          collected_usdg: "0",
          held_usdg: "0",
          bridge: :not_set_up
        }),
      convert_base:
        AsyncResult.ok([sample_convert_row("base-1", a_base, :base, "1.0", "NVDAc", "USDC")]),
      convert_robinhood:
        AsyncResult.ok([sample_convert_row("rh-1", a_rh, :robinhood, "1.0", "NVDA", "USDG")]),
      convert_base_names: ["X"],
      convert_robinhood_names: ["A"]
    }
  end

  def regent(:worst) do
    c = BreakUi.catalog()
    now = DateTime.utc_now()
    auctions = worst_auctions(now)

    sources = [
      {:memestock_base,
       %{received: "12345678.90", stakers: "8000000.00", treasury: "4345678.90"}},
      {:token_splitters, %{received: "1000000.00", stakers: "650000.00", treasury: "350000.00"}},
      {:robinhood, %{received: "0.30000000000000004", stakers: "0.15", treasury: "0.15"}},
      {:unattributed, %{received: "0", stakers: "0", treasury: "0"}},
      {{:tag, c.long_role}, %{received: "1284.50", stakers: "800.00", treasury: "484.50"}},
      {{:tag, c.vietnamese_name <> " · " <> c.cjk_name},
       %{received: "42.50", stakers: "21.25", treasury: "21.25"}},
      {{:tag, c.rtl_name <> " " <> c.zwj_name},
       %{received: "999999.99", stakers: "500000.00", treasury: "499999.99"}},
      {{:tag, c.xss_literal}, %{received: "1.00", stakers: "0.50", treasury: "0.50"}}
    ]

    waiting_many =
      for i <- 1..18 do
        %{
          symbol: if(i == 1, do: "NVDAX-ULTRA-LONG", else: "STK#{i}"),
          amount: Decimal.new("#{1000 * i}.#{i}")
        }
      end

    base_rows =
      auctions
      |> Enum.take(6)
      |> Enum.with_index(1)
      |> Enum.map(&worst_regent_base_row/1)

    rh_rows =
      auctions
      |> Enum.drop(4)
      |> Enum.take(4)
      |> Enum.with_index(1)
      |> Enum.map(fn {a, i} ->
        rh_a = %{a | chain_id: 4663, kind: :stocks, quote_token_symbol: "NVDA"}
        sample_convert_row("convert-rh-#{i}", rh_a, :robinhood, "987654.321", "NVDA", "USDG")
      end)

    %{
      overview_loaded?: true,
      convert_loaded?: true,
      facts:
        AsyncResult.ok(
          sample_regent_facts(
            block_number: 99_999_999,
            total_supply: "1000000000000",
            circulating_supply: "850000000000",
            total_staked: "1207000000000",
            revenue_share_denominator: "1000000000000",
            staked_share_bps: 14_200,
            staked_denominator_share: Decimal.new("1.42"),
            price_usd: "12.3456789",
            emission_apr_percent: "1423.45000000000004",
            usdc_received_lifetime: "12345678.90",
            usdc_credited_lifetime: "9876543.21",
            usdc_treasury_lifetime: "2469135.69",
            deposits_7d: %{
              count: c.huge_int,
              from_block: 99_000_000,
              to_block: 99_999_999,
              sources: sources,
              total: %{received: "14346964.19", stakers: "9150821.90", treasury: "5196142.29"}
            },
            locked_until: c.epoch_dt,
            vested_by: c.future_dt
          )
        ),
      base_lane:
        AsyncResult.ok(%{
          block: 99_999_999,
          waiting: waiting_many,
          converted: waiting_many,
          paid_usdc: "12345678.90"
        }),
      robinhood_lane:
        AsyncResult.ok(%{
          block: 88_888_888,
          waiting: waiting_many,
          converted: waiting_many,
          collected_usdg: "9876543.21",
          held_usdg: "1234567.89",
          bridge: %{
            sent_usdg: "8641975.32",
            arrived_usdc: "1000000.00",
            paid_usdc: "7641975.32"
          }
        }),
      convert_base: AsyncResult.ok(base_rows),
      convert_robinhood: AsyncResult.ok(rh_rows),
      convert_base_names: Enum.map(base_rows, & &1.name),
      convert_robinhood_names: Enum.map(rh_rows, & &1.name)
    }
  end

  def regent(:huge) do
    now = DateTime.utc_now()

    extra_sources =
      for i <- 1..100 do
        {{:tag, "partner-depositor-#{i}"},
         %{received: "#{i * 100}.00", stakers: "#{i * 60}.00", treasury: "#{i * 40}.00"}}
      end

    waiting_huge =
      for i <- 1..1_000 do
        %{symbol: "STK#{i}", amount: Decimal.new("#{i}.5")}
      end

    base_rows =
      for i <- 1..1_000 do
        a =
          sample_auction(i,
            title: "Base Memestock ##{i}",
            token_symbol: "BM#{i}",
            state: :graduated,
            kind: :stocks,
            quote_token_symbol: "NVDAc"
          )

        sample_convert_row("huge-base-#{i}", a, :base, "#{1_001 - i}.25", "NVDAc", "USDC")
      end

    rh_rows =
      for i <- 1..1_000 do
        a =
          sample_auction(2_000 + i,
            title: "Robinhood Memestock ##{i}",
            token_symbol: "RM#{i}",
            state: :graduated,
            chain_id: 4663,
            kind: :stocks,
            quote_token_symbol: "NVDA"
          )

        sample_convert_row("huge-rh-#{i}", a, :robinhood, "#{1_001 - i}.50", "NVDA", "USDG")
      end

    %{
      overview_loaded?: true,
      convert_loaded?: true,
      facts:
        AsyncResult.ok(
          sample_regent_facts(
            block_number: 25_000_000,
            deposits_7d: %{
              count: 1_284,
              from_block: 24_700_000,
              to_block: 25_000_000,
              sources: zero_regent_sources() ++ extra_sources,
              total: %{received: "505000.00", stakers: "303000.00", treasury: "202000.00"}
            },
            locked_until: now,
            vested_by: DateTime.add(now, 86_400 * 365, :second)
          )
        ),
      base_lane:
        AsyncResult.ok(%{
          block: 25_000_000,
          waiting: waiting_huge,
          converted: Enum.take(waiting_huge, 50),
          paid_usdc: "1234567.89"
        }),
      robinhood_lane:
        AsyncResult.ok(%{
          block: 12_000_000,
          waiting: waiting_huge,
          converted: Enum.take(waiting_huge, 50),
          collected_usdg: "654321.00",
          held_usdg: "123456.00",
          bridge: :not_set_up
        }),
      convert_base: AsyncResult.ok(base_rows),
      convert_robinhood: AsyncResult.ok(rh_rows),
      convert_base_names: Enum.take(Enum.map(base_rows, & &1.name), 25),
      convert_robinhood_names: Enum.take(Enum.map(rh_rows, & &1.name), 25)
    }
  end

  # ---------------------------------------------------------------------------
  # 10. LaunchBuilderLive (/autolaunch/create & /autolaunch/agent-business)
  # ---------------------------------------------------------------------------

  def launch_builder(:memestock, :empty) do
    %{
      stocks: [],
      stocks_unavailable?: false,
      draft_values: blank_memestock_values(),
      draft_errors: %{},
      draft_notice: nil
    }
  end

  def launch_builder(:memestock, :one) do
    s = sample_builder_stock("X", "X", @nvda_base)

    %{
      stocks: [s],
      stocks_unavailable?: false,
      draft_values:
        Map.merge(blank_memestock_values(), %{
          "name" => "X",
          "symbol" => "X",
          "description" => "One-line memestock.",
          "stock_address" => @nvda_base
        }),
      draft_errors: %{},
      draft_notice: nil
    }
  end

  def launch_builder(:memestock, :worst) do
    c = BreakUi.catalog()

    stocks = [
      sample_builder_stock("NVDAX-LONG", c.long_name, @nvda_base),
      sample_builder_stock("X", c.short_name, addr_n(2)),
      sample_builder_stock("CJK", c.cjk_name, addr_n(3)),
      sample_builder_stock("RTL", c.rtl_name, addr_n(4)),
      sample_builder_stock("XSS", c.xss_literal, addr_n(5))
    ]

    %{
      stocks: stocks,
      stocks_unavailable?: false,
      draft_values: %{
        "name" => c.long_name <> " · " <> c.vietnamese_name <> " · " <> c.zwj_name,
        "symbol" => "TOOLONG123456789",
        "description" => String.duplicate(c.long_paragraph <> " ", 3),
        "website" => c.long_url,
        "telegram" => c.long_url,
        "discord" => c.long_url,
        "other_link_1" => c.long_url,
        "other_link_2" => c.xss_literal,
        "other_link_3" => "",
        "image" => c.broken_img,
        "stock_address" => @nvda_base
      },
      draft_errors: %{
        "name" => "Name exceeds 64 bytes (backend limit vs uncapped input).",
        "symbol" => "Symbol must be 1–10 uppercase letters/digits (form allows 16).",
        "description" => "Description exceeds 512 bytes (form allows 2,000).",
        "website" => "Website exceeds 256 bytes (form allows 2,048)."
      },
      draft_notice: %{tone: :error, message: c.long_paragraph}
    }
  end

  def launch_builder(:memestock, :huge) do
    stocks =
      for i <- 1..1_000 do
        sample_builder_stock("STK#{i}", "Paired Equity Asset ##{i}", addr_n(i))
      end

    %{
      stocks: stocks,
      stocks_unavailable?: false,
      draft_values: Map.put(blank_memestock_values(), "stock_address", addr_n(1)),
      draft_errors: %{},
      draft_notice: nil
    }
  end

  def launch_builder(:revstake, :empty) do
    %{
      draft_values: blank_revstake_values(),
      draft_errors: %{},
      draft_notice: nil,
      treasury_check: nil
    }
  end

  def launch_builder(:revstake, :one) do
    %{
      draft_values:
        Map.merge(blank_revstake_values(), %{
          "name" => "X",
          "symbol" => "X",
          "description" => "One agent.",
          "treasury" => @sample_wallet,
          "treasury_path" => "safe"
        }),
      draft_errors: %{},
      draft_notice: nil,
      treasury_check: {:ok, :two_of_three_safe}
    }
  end

  def launch_builder(:revstake, :worst) do
    c = BreakUi.catalog()

    %{
      draft_values: %{
        "name" => c.long_name <> " · " <> c.rtl_name <> " · " <> c.zwj_name,
        "symbol" => "REVSTAKE12345678",
        "description" => String.duplicate(c.long_paragraph <> " ", 3),
        "website" => c.long_url,
        "telegram" => c.long_url,
        "discord" => c.long_url,
        "other_link_1" => c.xss_literal,
        "other_link_2" => "",
        "other_link_3" => "",
        "image" => c.broken_img,
        "treasury" => "0x" <> String.duplicate("deadbeef", 12),
        "treasury_path" => "eoa",
        "eoa_acknowledgement" => c.long_paragraph
      },
      draft_errors: %{
        "name" => "Name exceeds 64 bytes.",
        "symbol" => "Ticker exceeds 10 characters.",
        "description" => "Description exceeds 512 bytes.",
        "treasury" =>
          "Treasury must be a 42-character 0x address (field had no maxlength due to param typo)."
      },
      draft_notice: %{tone: :error, message: c.xss_literal <> " · " <> c.long_paragraph},
      treasury_check: {:ok, :wallet}
    }
  end

  def launch_builder(:revstake, :huge) do
    launch_builder(:revstake, :worst)
  end

  # ---------------------------------------------------------------------------
  # 11. BlogController (/autolaunch/blog)
  # ---------------------------------------------------------------------------

  def blog_posts(:empty), do: []

  def blog_posts(:one) do
    [
      %{
        slug: "one-post",
        title: "X",
        description: "One short post.",
        date: ~D[2026-06-01]
      }
    ]
  end

  def blog_posts(:worst) do
    c = BreakUi.catalog()

    [
      %{
        slug: "worst-1",
        title: c.long_name <> " — " <> c.german_compound,
        description: c.long_paragraph,
        date: ~D[1970-01-01]
      },
      %{
        slug: "worst-2",
        title: c.vietnamese_name <> " · " <> c.cjk_name,
        description: c.long_url,
        date: ~D[2027-03-15]
      },
      %{slug: "worst-3", title: c.rtl_name, description: c.multiline, date: ~D[2026-01-01]},
      %{
        slug: "worst-4",
        title: c.zwj_name <> " " <> c.emoji_name,
        description: "",
        date: ~D[2023-06-01]
      },
      %{slug: "worst-5", title: c.xss_literal, description: c.xss_literal, date: ~D[2026-04-12]},
      %{slug: "worst-6", title: c.short_name, description: "", date: ~D[2026-05-01]}
    ]
  end

  def blog_posts(:huge) do
    for i <- 1..1_000 do
      %{
        slug: "autolaunch-note-#{i}",
        title: "Autolaunch Engineering Dispatch ##{i}",
        description: "Release notes and onchain verification summary for dispatch ##{i}.",
        date: Date.add(~D[2026-01-01], rem(i, 365))
      }
    end
  end

  # ---------------------------------------------------------------------------
  # Internal builders
  # ---------------------------------------------------------------------------

  defp worst_auctions(now) do
    c = BreakUi.catalog()

    [
      sample_auction(1,
        title: c.long_name <> " Institutional Autonomous Yield Agent",
        token_symbol: "BARTHOLOMEW",
        kind: :agent,
        chain_id: 8453,
        state: :active,
        creator_human_account_id: 1,
        image: c.broken_img,
        image_color: "#ff5b19",
        website: c.long_url,
        summary: c.long_paragraph,
        current_clearing_price: "12345678.90",
        fdv: Decimal.new("12345678901.23"),
        bid_volume: Decimal.new("12345678.90"),
        bid_volume_usd: Decimal.new("12345678.90"),
        required_currency_raised: "99999999999999999999999999999",
        opened_at: DateTime.add(now, -3600, :second),
        estimated_end_at: DateTime.add(now, 86_400 * 1_284, :second)
      ),
      sample_auction(2,
        title: c.german_compound,
        token_symbol: "DONAU",
        kind: :stocks,
        chain_id: 8453,
        quote_token_symbol: "NVDAc",
        quote_token_address: @nvda_base,
        state: :graduated,
        creator_human_account_id: 2,
        image: nil,
        website: c.long_url,
        current_clearing_price: "0.30000000000000004",
        fdv: Decimal.new("1000000"),
        bid_volume: Decimal.new("1000000"),
        bid_volume_usd: Decimal.new("1000000"),
        opened_at: c.epoch_dt,
        estimated_end_at: c.epoch_dt
      ),
      sample_auction(3,
        title: c.vietnamese_name <> " · " <> c.cjk_name,
        token_symbol: "NGUYEN",
        kind: :stocks,
        chain_id: 4663,
        quote_token_symbol: "NVDA",
        state: :active,
        creator_human_account_id: 3,
        image: c.broken_img,
        current_clearing_price: nil,
        fdv: nil,
        bid_volume: Decimal.new("0"),
        bid_volume_usd: nil,
        opened_at: DateTime.add(now, -600, :second),
        estimated_end_at: DateTime.add(now, 1_200, :second)
      ),
      sample_auction(4,
        title: c.rtl_name,
        token_symbol: "RTL",
        kind: :agent,
        chain_id: 8453,
        state: :ended,
        creator_human_account_id: 4,
        image: nil,
        current_clearing_price: "42.5",
        fdv: Decimal.new("42500000"),
        bid_volume: Decimal.new("42.5"),
        bid_volume_usd: Decimal.new("42.50"),
        opened_at: c.old_dt,
        estimated_end_at: c.old_dt
      ),
      sample_auction(5,
        title: c.zwj_name <> " " <> c.emoji_name,
        token_symbol: "ZWJ",
        kind: :stocks,
        chain_id: 4663,
        quote_token_symbol: "TSLA",
        state: :failed,
        creator_human_account_id: nil,
        image: c.broken_img,
        current_clearing_price: "0.0000000001",
        fdv: Decimal.new("10"),
        bid_volume: Decimal.new("0.01"),
        bid_volume_usd: Decimal.new("0.01"),
        opened_at: c.old_dt,
        estimated_end_at: c.old_dt
      ),
      sample_auction(6,
        title: c.xss_literal,
        token_symbol: "XSS",
        kind: :agent,
        chain_id: 8453,
        state: :active,
        creator_human_account_id: 1,
        image: nil,
        summary: c.xss_literal,
        current_clearing_price: "999999.99",
        fdv: Decimal.new("999999999"),
        bid_volume: Decimal.new("1284"),
        bid_volume_usd: Decimal.new("1284.00"),
        opened_at: DateTime.add(now, -7200, :second),
        estimated_end_at: c.future_dt
      ),
      sample_auction(7,
        title: c.short_name,
        token_symbol: "X",
        kind: :agent,
        chain_id: 8453,
        state: :created,
        creator_human_account_id: nil,
        image: nil,
        current_clearing_price: nil,
        fdv: nil,
        bid_volume: nil,
        bid_volume_usd: nil,
        opened_at: c.future_dt,
        estimated_end_at: DateTime.add(c.future_dt, 86_400, :second)
      ),
      sample_auction(8,
        title: c.french_label <> " · " <> c.nordic_name,
        token_symbol: "NORDIC",
        kind: :stocks,
        chain_id: 8453,
        quote_token_symbol: "AAPLc",
        quote_token_address: addr_n(88),
        state: :graduated,
        creator_human_account_id: 3,
        image: c.broken_img,
        current_clearing_price: "142.00",
        fdv: Decimal.new("142000000"),
        bid_volume: Decimal.new("142000"),
        bid_volume_usd: Decimal.new("142000"),
        opened_at: c.tz_boundary_dt,
        estimated_end_at: c.tz_boundary_dt
      )
    ]
  end

  defp sample_auction(i, opts) do
    now = DateTime.utc_now()
    kind = Keyword.get(opts, :kind, :agent)
    chain_id = Keyword.get(opts, :chain_id, 8453)

    quote_sym =
      Keyword.get(opts, :quote_token_symbol, if(kind == :agent, do: "REGENT", else: "NVDAc"))

    %{
      id: "break-ui-auction-#{i}",
      path_tail: "tail-#{i}",
      chain_id: chain_id,
      kind: kind,
      contracts_version: :v2,
      state: Keyword.get(opts, :state, :active),
      hidden: false,
      title: Keyword.get(opts, :title, "Auction ##{i}"),
      token_symbol: Keyword.get(opts, :token_symbol, "TOK#{i}"),
      quote_token_symbol: quote_sym,
      quote_token_address:
        Keyword.get(
          opts,
          :quote_token_address,
          if(kind == :agent, do: @regent_base, else: @nvda_base)
        ),
      quote_token_decimals: 18,
      summary: Keyword.get(opts, :summary, "Fair-price onchain auction."),
      image: Keyword.get(opts, :image, nil),
      image_color: Keyword.get(opts, :image_color, nil),
      website: Keyword.get(opts, :website, nil),
      creator_address: addr_n(1000 + i),
      creator_human_account_id: Keyword.get(opts, :creator_human_account_id, nil),
      auction_address: addr_n(2000 + i),
      token_address: addr_n(3000 + i),
      current_clearing_price: Keyword.get(opts, :current_clearing_price, "0.42"),
      fdv: Keyword.get(opts, :fdv, Decimal.new("420000")),
      bid_volume: Keyword.get(opts, :bid_volume, Decimal.new("1000")),
      bid_volume_usd: Keyword.get(opts, :bid_volume_usd, Decimal.new("420")),
      required_currency_raised:
        Keyword.get(opts, :required_currency_raised, "1000000000000000000"),
      currency_raised: Decimal.new("1000"),
      minimum_reached: true,
      token_supply: Decimal.new("1000000000"),
      opened_at: Keyword.get(opts, :opened_at, DateTime.add(now, -3600, :second)),
      estimated_end_at: Keyword.get(opts, :estimated_end_at, DateTime.add(now, 86_400, :second)),
      inserted_at: Keyword.get(opts, :inserted_at, DateTime.add(now, -7200, :second))
    }
  end

  defp sample_token(i, auction, opts) do
    now = DateTime.utc_now()

    %{
      id: "break-ui-token-#{i}",
      name: auction.title,
      symbol: auction.token_symbol,
      summary: auction.summary,
      price_quote: Keyword.get(opts, :price_quote, "0.42"),
      market_cap: Keyword.get(opts, :market_cap, Decimal.new("420000")),
      graduated_at: Keyword.get(opts, :graduated_at, now),
      inserted_at: now,
      auction: auction
    }
  end

  defp sample_bid(i, auction, opts) do
    %{
      id: "break-ui-bid-#{i}",
      bid_id: "bid-#{i}",
      status: Keyword.get(opts, :status, :active),
      amount: Keyword.get(opts, :amount, "100"),
      max_price: Keyword.get(opts, :max_price, "0.50"),
      current_clearing_price: auction.current_clearing_price,
      currency_refunded: "0",
      tokens_filled: "100",
      tokens_claimed: "0",
      auction: auction,
      token: Keyword.get(opts, :token, nil)
    }
  end

  defp sample_rates do
    %{
      regent: Decimal.new("0.42"),
      base: %{"NVDAc" => Decimal.new("135.00"), "AAPLc" => Decimal.new("225.00")},
      robinhood: %{"NVDA" => Decimal.new("135.00"), "TSLA" => Decimal.new("250.00")}
    }
  end

  defp sample_trade_asset(symbol, name, decimals, category, address, chain_id) do
    %{
      symbol: symbol,
      name: name,
      decimals: decimals,
      category: category,
      address: address,
      chain_id: chain_id,
      native?: false
    }
  end

  defp sample_stock(symbol, name, chain, availability, opts \\ []) do
    chain_id = if chain == "robinhood", do: 4663, else: 8453
    avail? = availability == "available"

    %{
      symbol: symbol,
      ticker: String.trim_trailing(symbol, "c"),
      name: name,
      chain: chain,
      chain_id: chain_id,
      availability: availability,
      token_address: Keyword.get(opts, :token_address, @nvda_base),
      decimals: 18,
      feed_address:
        Keyword.get(opts, :feed_address, "0x9999999999999999999999999999999999999999"),
      feed_status:
        Keyword.get(
          opts,
          :feed_status,
          if(availability == "feed_required", do: "missing", else: "verified")
        ),
      status:
        Keyword.get(
          opts,
          :status,
          if(avail?, do: "Live on #{String.capitalize(chain)}", else: nil)
        ),
      blocker: Keyword.get(opts, :blocker, nil),
      company_url: Keyword.get(opts, :company_url, "https://example.com"),
      view_url: Keyword.get(opts, :view_url, "https://finance.yahoo.com"),
      pools: Keyword.get(opts, :pools, []),
      tradeable_now: Keyword.get(opts, :tradeable_now, avail?),
      covered_calls_available: Keyword.get(opts, :covered_calls_available, false),
      sibling: Keyword.get(opts, :sibling, nil),
      url: "/autolaunch/stocks/#{symbol}",
      trade_url:
        Keyword.get(
          opts,
          :trade_url,
          if(avail?, do: "/autolaunch/trade?buy=#{symbol}", else: nil)
        ),
      launch_url:
        Keyword.get(
          opts,
          :launch_url,
          if(avail?, do: "/autolaunch/create?token=#{symbol}", else: nil)
        )
    }
  end

  defp sample_cc_market(symbol) do
    %{
      symbol: symbol,
      contract: "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      stock: @nvda_base,
      feed: "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      chain_id: 8453
    }
  end

  defp sample_cc_quote(exp, amount, strike, prem, yield_ratio, dt) do
    presets = [
      %{
        strike_per_token: div(strike * 95, 100),
        above_reference: 5.0,
        suggested_premium_per_token: div(prem * 12, 10)
      },
      %{strike_per_token: strike, above_reference: 10.0, suggested_premium_per_token: prem},
      %{
        strike_per_token: div(strike * 110, 100),
        above_reference: 20.0,
        suggested_premium_per_token: div(prem * 7, 10)
      }
    ]

    %Read{
      state: :ready,
      read_at: dt,
      value: %{
        expiry: exp,
        amount: amount,
        strike_per_token: strike,
        premium_per_token: prem,
        suggested_premium_per_token: prem,
        presets: presets,
        receipt: %{
          reference_value: 135_000_000,
          premium: prem,
          fee: div(prem, 100),
          net_premium: prem - div(prem, 100),
          strike: strike,
          net_premium_yield: yield_ratio
        }
      }
    }
  end

  defp sample_exposure_series(addr, now, opts) do
    symbol = Keyword.get(opts, :symbol, "AMZNc")
    boundaries = Keyword.get(opts, :boundaries, [now - 43_200, now + 43_200])
    prints = Keyword.get(opts, :prints, [])

    %{
      address: addr,
      block: 25_000_000,
      now: now,
      read_at: Keyword.get(opts, :read_at, DateTime.from_unix!(now)),
      asset: @nvda_base,
      oracle: "0xcccccccccccccccccccccccccccccccccccccccc",
      feed: "0xdddddddddddddddddddddddddddddddddddddddd",
      feed_id: "0x" <> String.duplicate("12", 32),
      terms_hash: "0x" <> String.duplicate("ab", 32),
      max_report_delay: Keyword.get(opts, :max_report_delay, 86_400 * 3),
      deposit_cap: Keyword.get(opts, :deposit_cap, 1_000 * @wad),
      boundaries: boundaries,
      status: Keyword.get(opts, :status, :active),
      end_reason: Keyword.get(opts, :end_reason, nil),
      settled: Keyword.get(opts, :settled, length(prints)),
      price: Keyword.get(opts, :price, 200 * @wad),
      night: Keyword.get(opts, :night, 105 * @wad),
      day: Keyword.get(opts, :day, 95 * @wad),
      accounted: Keyword.get(opts, :accounted, 250 * @wad),
      held: Keyword.get(opts, :held, 250 * @wad),
      supply: %{overnight: 250 * @wad, session: 250 * @wad},
      stock: %{
        address: @nvda_base,
        symbol: symbol,
        name: Keyword.get(opts, :name, symbol),
        decimals: 18
      },
      overnight: %{
        address: addr_n(901),
        symbol: Keyword.get(opts, :overnight_symbol, "#{symbol}-AH"),
        name: "After-hours #{symbol}",
        decimals: 18
      },
      session: %{
        address: addr_n(902),
        symbol: Keyword.get(opts, :session_symbol, "#{symbol}-MH"),
        name: "Market-hours #{symbol}",
        decimals: 18
      },
      prints: prints,
      next: %{
        index: length(prints),
        at: now + 43_200,
        open?: true,
        recordable_at: now + 46_800,
        deadline: now + 86_400,
        due?: false
      },
      pools: %{
        overnight: %{address: addr_n(903), usdc_per_token: 105_000_000},
        session: %{address: addr_n(904), usdc_per_token: 95_000_000}
      }
    }
  end

  defp sample_regent_facts(opts) do
    locked_until = Keyword.get(opts, :locked_until, DateTime.utc_now())

    vested_by =
      Keyword.get(opts, :vested_by, DateTime.add(DateTime.utc_now(), 86_400 * 365, :second))

    %{
      block_number: Keyword.get(opts, :block_number, 25_000_000),
      token_address: @regent_base,
      staking_address: "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
      total_supply: Keyword.get(opts, :total_supply, "1000000000"),
      circulating_supply: Keyword.get(opts, :circulating_supply, "600000000"),
      total_staked: Keyword.get(opts, :total_staked, "250000000"),
      revenue_share_denominator: Keyword.get(opts, :revenue_share_denominator, "1000000000"),
      staked_share_bps: Keyword.get(opts, :staked_share_bps, 4_167),
      staked_denominator_share: Keyword.get(opts, :staked_denominator_share, Decimal.new("0.25")),
      price_usd: Keyword.get(opts, :price_usd, "0.42"),
      emission_apr_percent: Keyword.get(opts, :emission_apr_percent, "12.50"),
      usdc_received_lifetime: Keyword.get(opts, :usdc_received_lifetime, "500000.00"),
      usdc_credited_lifetime: Keyword.get(opts, :usdc_credited_lifetime, "125000.00"),
      usdc_treasury_lifetime: Keyword.get(opts, :usdc_treasury_lifetime, "375000.00"),
      deposits_7d:
        Keyword.get(opts, :deposits_7d, %{
          count: 1,
          from_block: 24_900_000,
          to_block: 25_000_000,
          sources: zero_regent_sources(),
          total: %{received: "0", stakers: "0", treasury: "0"}
        }),
      clanker_vault: %{
        address: addr_n(701),
        amount: "100000000",
        locked_until: locked_until,
        vested_by: vested_by
      },
      treasury: %{address: addr_n(702), amount: "150000000"},
      animata_redeemer: %{address: addr_n(703), amount: "75000000"},
      reward_inventory: %{address: addr_n(704), amount: "75000000"}
    }
  end

  defp zero_regent_sources do
    [
      {:memestock_base, %{received: "0", stakers: "0", treasury: "0"}},
      {:token_splitters, %{received: "0", stakers: "0", treasury: "0"}},
      {:robinhood, %{received: "0", stakers: "0", treasury: "0"}},
      {:unattributed, %{received: "0", stakers: "0", treasury: "0"}}
    ]
  end

  defp sample_convert_row(id, auction, chain, accrued, stock_sym, dollar_sym) do
    %{
      id: id,
      name: auction.title,
      symbol: auction.token_symbol,
      href: "/autolaunch/tokens/#{auction.token_symbol}/#{auction.path_tail}",
      launch: %{chain: chain, auction: auction},
      pool:
        {:ok,
         %{
           kind: :stocks,
           currency: %{symbol: stock_sym},
           fees: %{
             regent: %{accrued: accrued, converter: @sample_wallet},
             splitter: %{dollar: %{symbol: dollar_sym}}
           }
         }}
    }
  end

  defp sample_builder_stock(symbol, name, address) do
    %{
      symbol: symbol,
      name: name,
      address: address,
      decimals: 18,
      chain: "base",
      offered_at: DateTime.utc_now(),
      search_text: "#{symbol} #{name}",
      weekly_volume_usd: Decimal.new("1234567.89"),
      weekly_volume_complete: true,
      weekly_volume_through: Date.utc_today()
    }
  end

  defp blank_memestock_values do
    Map.new(
      ~w(name symbol description website telegram discord other_link_1 other_link_2 other_link_3 image stock_address),
      &{&1, ""}
    )
  end

  defp blank_revstake_values do
    ~w(name symbol description website telegram discord other_link_1 other_link_2 other_link_3 image treasury treasury_path eoa_acknowledgement)
    |> Map.new(&{&1, ""})
    |> Map.put("treasury_path", "safe")
  end

  defp addr_n(n) do
    "0x" <> (n |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(40, "0"))
  end

  defp base_usdc_address, do: RegentPayments.USDC.asset()

  defp worst_launch_tokens(auctions, c) do
    auctions
    |> Enum.with_index(1)
    |> Enum.map(fn {a, idx} ->
      {pq, mcap} = worst_token_pricing(rem(idx, 5))

      sample_token(idx, %{a | state: :graduated},
        price_quote: pq,
        market_cap: mcap,
        graduated_at: if(rem(idx, 3) == 0, do: c.epoch_dt, else: c.future_dt)
      )
    end)
  end

  defp worst_token_pricing(0), do: {nil, nil}
  defp worst_token_pricing(1), do: {"12345678.90", Decimal.new("123456789012.34")}
  defp worst_token_pricing(2), do: {"0.30000000000000004", Decimal.new("0.30000000000000004")}
  defp worst_token_pricing(3), do: {"0.000000000042", Decimal.new("1284")}
  defp worst_token_pricing(4), do: {"999999.99", Decimal.new("1000000000")}

  defp huge_launch_auction(kind, i, c, now) do
    state =
      if kind == :tokens,
        do: :graduated,
        else: Enum.at([:active, :created, :ended, :graduated, :failed], rem(i, 5))

    rh? = rem(i, 3) == 0
    stocks? = rh? or rem(i, 2) == 0
    quote_sym = huge_launch_quote_symbol(stocks?, rh?)

    sample_auction(i,
      title: "Launch #{i} — #{if rem(i, 7) == 0, do: c.long_name, else: "Autonomous Vault #{i}"}",
      token_symbol: "T#{i}",
      chain_id: if(rh?, do: 4663, else: 8453),
      kind: if(stocks?, do: :stocks, else: :agent),
      quote_token_symbol: quote_sym,
      state: state,
      creator_human_account_id: rem(i, 5) + 1,
      image: if(rem(i, 10) == 0, do: c.broken_img, else: nil),
      current_clearing_price: "#{rem(i, 100) + 1}.#{rem(i * 37, 99)}",
      fdv: Decimal.new("#{10_000 + i * 1_284}.50"),
      bid_volume: Decimal.new("#{100 + i * 12}.34"),
      bid_volume_usd: Decimal.new("#{1_000 + i * 42}.90"),
      opened_at: DateTime.add(now, -3600 * rem(i, 48), :second),
      estimated_end_at: DateTime.add(now, 3600 * (rem(i, 72) + 1), :second)
    )
  end

  defp huge_launch_quote_symbol(true, true), do: "NVDA"
  defp huge_launch_quote_symbol(true, false), do: "NVDAc"
  defp huge_launch_quote_symbol(false, _rh?), do: "REGENT"

  defp huge_launch_tokens(auctions, now) do
    auctions
    |> Enum.with_index(1)
    |> Enum.map(fn {a, i} ->
      sample_token(i, a,
        price_quote: "#{rem(i, 50) + 1}.#{rem(i * 19, 99)}",
        market_cap: Decimal.new("#{50_000 + i * 1_284}.00"),
        graduated_at: DateTime.add(now, -3600 * i, :second)
      )
    end)
  end

  defp huge_trade_spreads(now) do
    for i <- 1..1_000 do
      base_cents = String.pad_leading(Integer.to_string(rem(i * 13, 100)), 2, "0")
      rh_cents = String.pad_leading(Integer.to_string(rem(i * 7, 100)), 2, "0")

      %{
        ticker: "STK#{i}",
        base_price_usd: "#{100 + rem(i, 400)}.#{base_cents}",
        robinhood_price_usd: "#{99 + rem(i, 400)}.#{rh_cents}",
        spread_bps: 1_001 - i,
        cheaper_chain: if(rem(i, 2) == 0, do: "robinhood", else: "base"),
        base_block: %{timestamp: now},
        robinhood_block: %{timestamp: now}
      }
    end
  end

  defp huge_trade_errors do
    for i <- 1..20 do
      %{
        ticker: "ERR#{i}",
        chain: if(rem(i, 2) == 0, do: "base", else: "robinhood"),
        reason: "quote_timeout"
      }
    end
  end

  defp huge_trade_candidates do
    for i <- 1..80 do
      %{product: "base-vault-#{i}", uplift_bps: 1_000 - i * 5, gas_breakeven_days: i * 17}
    end
  end

  defp huge_trade_steps do
    for i <- 1..25 do
      %{
        tool: "autolaunch_trade_step_#{i}",
        condition: "Step #{i} executes after confirmation of step #{i - 1}",
        arguments: %{"step" => i, "chain" => "base"},
        bindings: %{}
      }
    end
  end

  defp huge_trade_automations(c) do
    for i <- 1..120 do
      %{
        title: "Automated Market Read ##{i} · #{c.compound_name}",
        cron: "#{rem(i, 60)} #{rem(i, 24)} * * *",
        bundle_url: "/api/v1/autolaunch/feed.json?job=#{i}"
      }
    end
  end

  defp huge_portfolio_xray_lists do
    spot_primary =
      for i <- 1..1_000 do
        %{
          symbol: "TOK#{i}",
          name: "Base Spot Token ##{i}",
          balance: "#{i}.#{rem(i * 17, 99)}",
          usd_value: "#{i * 12}.50",
          trade_url: "/autolaunch/trade",
          earn_url: if(rem(i, 3) == 0, do: "/autolaunch/earn", else: nil)
        }
      end

    spot_dust =
      for i <- 1..100 do
        %{
          symbol: "DUST#{i}",
          name: "Dust Asset ##{i}",
          balance: "0.000001",
          usd_value: "0.00",
          trade_url: "/autolaunch/trade",
          earn_url: nil
        }
      end

    earn_pos =
      for i <- 1..1_000 do
        %{
          product_id: "vault-#{i}",
          market: "Earn Vault ##{i} on Base",
          asset: "USDC",
          balance: "#{1_000 + i}.00",
          apy_percent: rem(i, 20) + 1.25,
          usd_value: "#{1_000 + i}.00",
          manage_url: "/autolaunch/earn"
        }
      end

    approvals =
      for i <- 1..1_000 do
        %{
          token_symbol: "TOK#{i}",
          token_address: addr_n(i),
          spender_label: "Router Contract ##{i}",
          spender_address: addr_n(10_000 + i),
          allowance: if(rem(i, 4) == 0, do: "Unlimited", else: "#{i * 100}.00"),
          unlimited?: rem(i, 4) == 0
        }
      end

    recs =
      for i <- 1..25 do
        %{
          severity: Enum.at(["critical", "warning", "info"], rem(i, 3)),
          title: "Portfolio Action ##{i}",
          detail: "Review position ##{i} for improved capital efficiency.",
          action_url: "/autolaunch/earn",
          action_label: "Review"
        }
      end

    {spot_primary, spot_dust, earn_pos, approvals, recs}
  end

  defp huge_portfolio_activity_lists(c) do
    created =
      for i <- 1..120 do
        sample_auction(i,
          title: "My Created Launch ##{i}",
          token_symbol: "MY#{i}",
          state: Enum.at([:active, :graduated, :created, :failed], rem(i, 4))
        )
      end

    drafts =
      for i <- 1..1_000 do
        %{
          name: "Saved Draft ##{i} · #{c.compound_name}",
          symbol: "DR#{i}",
          image: if(rem(i, 10) == 0, do: c.broken_img, else: nil)
        }
      end

    open_bids =
      for i <- 1..1_000 do
        a =
          sample_auction(i,
            title: "Open Bid Launch ##{i}",
            token_symbol: "OB#{i}",
            state: :active
          )

        sample_bid(i, a, status: :active, amount: "#{100 + i}.00", max_price: "0.42")
      end

    past_bids =
      for i <- 1..1_000 do
        a =
          sample_auction(2_000 + i,
            title: "Past Bid Launch ##{i}",
            token_symbol: "PB#{i}",
            state: :graduated
          )

        sample_bid(2_000 + i, a, status: :claimed, amount: "#{50 + i}.00", max_price: "0.25")
      end

    holdings =
      for i <- 1..1_000 do
        a =
          sample_auction(5_000 + i,
            title: "Held Token ##{i}",
            token_symbol: "HT#{i}",
            state: :graduated
          )

        t = sample_token(5_000 + i, a, price_quote: "1.25", market_cap: Decimal.new("1250000"))

        %{
          chain: :base,
          address: a.token_address,
          name: a.title,
          symbol: a.token_symbol,
          unit: a.quote_token_symbol,
          held: Decimal.new("#{i * 10}"),
          staked: Decimal.new("#{i * 5}"),
          claimable:
            if(rem(i, 2) == 0, do: [%{amount: Decimal.new("12.5"), symbol: "USDC"}], else: []),
          token: t
        }
      end

    {created, drafts, open_bids, past_bids, holdings}
  end

  defp worst_stock_pool(i, c) do
    even? = rem(i, 2) == 0

    %{
      "venue" => worst_stock_pool_venue(i, c),
      "kind" => if(even?, do: "v4", else: "v3"),
      "identifier" => if(even?, do: String.duplicate("ab", 32), else: addr_n(i)),
      "manager" => if(even?, do: addr_n(100 + i), else: nil),
      "liquidity_usd" => worst_stock_pool_liquidity(rem(i, 4), c),
      "observed_at" =>
        if(rem(i, 3) == 0, do: "1970-01-01T00:00:00Z", else: "2027-03-15T14:30:00Z"),
      "buy_url" => c.long_url,
      "historical" => rem(i, 5) == 0
    }
  end

  defp worst_stock_pool_venue(1, c), do: c.long_role
  defp worst_stock_pool_venue(2, c), do: c.xss_literal
  defp worst_stock_pool_venue(i, _c), do: "Uniswap V3 Pool ##{i}"

  defp worst_stock_pool_liquidity(0, _c), do: nil
  defp worst_stock_pool_liquidity(1, _c), do: 12_345_678.9
  defp worst_stock_pool_liquidity(2, c), do: c.float_noise
  defp worst_stock_pool_liquidity(3, _c), do: 0

  defp worst_regent_base_row({a, 5}) do
    %{
      id: "convert-base-5",
      name: a.title,
      symbol: a.token_symbol,
      href: "/autolaunch/tokens/#{a.token_symbol}/#{a.path_tail}",
      launch: %{chain: :base, auction: a},
      pool: {:error, :timeout}
    }
  end

  defp worst_regent_base_row({a, i}) do
    accrued = worst_regent_accrued(i)
    sample_convert_row("convert-base-#{i}", a, :base, accrued, a.quote_token_symbol, "USDC")
  end

  defp worst_regent_accrued(1), do: "12345678.90"
  defp worst_regent_accrued(2), do: "0.30000000000000004"
  defp worst_regent_accrued(_i), do: "1284.5"
end
