defmodule RegentsWeb.Autolaunch.AgentTools do
  @moduledoc false
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  @market resource_ref(RegentsWeb.Autolaunch.AgentTools.Market)
  @account resource_ref(RegentsWeb.Autolaunch.AgentTools.Account)

  @manifest_files ~w(
    tool_manifest.json exposure_tools.json trade_tools.json agent_bids_tools.json
    agent_robinhood_bids_tools.json agent_launches_tools.json agent_finish_tools.json
    agent_stake_tools.json
  )

  for f <- @manifest_files,
      do: @external_resource(Application.app_dir(:regents, "priv/autolaunch/" <> f))

  @browser_signing [
    " Signed: your browser host signs it with your own agent key, as regents browser does.",
    " Browser sign-in is not agent authority."
  ]
  @browser_tools (for file <- @manifest_files,
                      tool <-
                        :regents
                        |> Application.app_dir("priv/autolaunch/" <> file)
                        |> File.read!()
                        |> Jason.decode!()
                        |> Map.fetch!("tools"),
                      into: %{} do
                    {tool["name"],
                     %{
                       tool
                       | "description" =>
                           String.replace(tool["description"], @browser_signing, "")
                     }}
                  end)

  @ro_closed [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: false
  ]
  @ro_open [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]
  @write_dest [
    read_only_hint: false,
    destructive_hint: true,
    idempotent_hint: false,
    open_world_hint: false
  ]
  @write_open [
    read_only_hint: false,
    destructive_hint: false,
    idempotent_hint: false,
    open_world_hint: true
  ]

  @specs [
    {:autolaunch_stocks, @market, :stocks, @ro_closed},
    {:autolaunch_stock, @market, :stock, @ro_closed},
    {:autolaunch_opportunities, @market, :opportunities, @ro_open},
    {:autolaunch_automations, @market, :automations, @ro_closed},
    {:autolaunch_auctions, @market, :auctions_answer, @ro_closed},
    {:autolaunch_auction, @market, :auction_answer, @ro_closed},
    {:autolaunch_auction_counts, @market, :counts_answer, @ro_closed},
    {:autolaunch_tokens, @market, :tokens_answer, @ro_closed},
    {:autolaunch_token, @market, :token_answer, @ro_closed},
    {:autolaunch_treasury, @market, :treasury_answer, @ro_closed},
    {:autolaunch_bid_quote, @market, :bid_quote_answer, @ro_closed},
    {:autolaunch_after_hour_stocks_list, @market, :after_hour_stocks_list, @ro_open},
    {:autolaunch_after_hour_stocks_series, @market, :after_hour_stocks_series, @ro_open},
    {:autolaunch_revstake_draft, @account, :revstake_draft, @ro_closed},
    {:autolaunch_revstake_draft_save, @account, :revstake_draft_save, @write_dest},
    {:autolaunch_memestock_draft, @account, :memestock_draft, @ro_closed},
    {:autolaunch_memestock_draft_save, @account, :memestock_draft_save, @write_dest},
    {:autolaunch_my_positions, @account, :my_positions, @ro_open},
    {:autolaunch_my_after_hour_stocks, @account, :my_after_hour_stocks, @ro_open},
    {:autolaunch_after_hour_stocks_prepare, @account, :after_hour_stocks_prepare, @ro_open},
    {:autolaunch_bid_prepare, @account, :bid_prepare, @ro_open},
    {:autolaunch_bid_settlement_prepare, @account, :bid_settlement_prepare, @ro_open},
    {:autolaunch_robinhood_bid_prepare, @account, :robinhood_bid_prepare, @ro_open},
    {:autolaunch_robinhood_bid_settlement_prepare, @account, :robinhood_bid_settlement_prepare,
     @ro_open},
    {:autolaunch_launch_prepare, @account, :launch_prepare, @write_open},
    {:autolaunch_finish_prepare, @account, :finish_prepare, @ro_open},
    {:autolaunch_stake_prepare, @account, :stake_prepare, @ro_open},
    {:autolaunch_trade_assets, @market, :trade_assets, @ro_closed},
    {:autolaunch_trade_quote, @market, :trade_quote, @ro_open},
    {:autolaunch_trade_spreads, @market, :trade_spreads, @ro_open},
    {:autolaunch_strategy_plan, @market, :strategy_plan, @ro_closed},
    {:autolaunch_trade_prepare, @account, :trade_prepare, @ro_open},
    {:autolaunch_wallet_xray, @market, :wallet_xray, @ro_open},
    {:autolaunch_prepare_revoke, @account, :prepare_revoke, @ro_open}
  ]

  resources do
    register_resource(RegentsWeb.Autolaunch.AgentTools.Market)
    register_resource(RegentsWeb.Autolaunch.AgentTools.Account)
  end

  tools do
    for {name, mod, action, ann} <- @specs do
      meta = Map.fetch!(@browser_tools, Atom.to_string(name))

      tool name, mod, action do
        title(meta["title"])
        description(meta["description"])
        annotations(ann)
      end
    end
  end
end
