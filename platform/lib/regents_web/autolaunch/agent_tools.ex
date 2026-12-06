defmodule RegentsWeb.Autolaunch.AgentTools do
  @moduledoc false
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  alias RegentsWeb.Autolaunch.AgentTools.{Account, Market}

  @manifest_files [
    "priv/autolaunch/tool_manifest.json",
    "priv/autolaunch/exposure_tools.json",
    "priv/autolaunch/trade_tools.json",
    "priv/autolaunch/agent_bids_tools.json",
    "priv/autolaunch/agent_robinhood_bids_tools.json",
    "priv/autolaunch/agent_launches_tools.json",
    "priv/autolaunch/agent_finish_tools.json",
    "priv/autolaunch/agent_stake_tools.json"
  ]

  for path <- @manifest_files, do: @external_resource(Application.app_dir(:regents, path))

  @browser_signing [
    " Signed: your browser host signs it with your own agent key, as regents browser does.",
    " Browser sign-in is not agent authority."
  ]
  @browser_tools (for file <- @manifest_files,
                      tool <-
                        :regents
                        |> Application.app_dir(file)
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
    {:autolaunch_stocks, Market, :stocks, @ro_closed},
    {:autolaunch_stock, Market, :stock, @ro_closed},
    {:autolaunch_opportunities, Market, :opportunities, @ro_open},
    {:autolaunch_automations, Market, :automations, @ro_closed},
    {:autolaunch_auctions, Market, :auctions_answer, @ro_closed},
    {:autolaunch_auction, Market, :auction_answer, @ro_closed},
    {:autolaunch_auction_counts, Market, :counts_answer, @ro_closed},
    {:autolaunch_tokens, Market, :tokens_answer, @ro_closed},
    {:autolaunch_token, Market, :token_answer, @ro_closed},
    {:autolaunch_treasury, Market, :treasury_answer, @ro_closed},
    {:autolaunch_bid_quote, Market, :bid_quote_answer, @ro_closed},
    {:autolaunch_after_hour_stocks_list, Market, :after_hour_stocks_list, @ro_open},
    {:autolaunch_after_hour_stocks_series, Market, :after_hour_stocks_series, @ro_open},
    {:autolaunch_revstake_draft, Account, :revstake_draft, @ro_closed},
    {:autolaunch_revstake_draft_save, Account, :revstake_draft_save, @write_dest},
    {:autolaunch_memestock_draft, Account, :memestock_draft, @ro_closed},
    {:autolaunch_memestock_draft_save, Account, :memestock_draft_save, @write_dest},
    {:autolaunch_my_positions, Account, :my_positions, @ro_open},
    {:autolaunch_my_after_hour_stocks, Account, :my_after_hour_stocks, @ro_open},
    {:autolaunch_after_hour_stocks_prepare, Account, :after_hour_stocks_prepare, @ro_open},
    {:autolaunch_bid_prepare, Account, :bid_prepare, @ro_open},
    {:autolaunch_bid_settlement_prepare, Account, :bid_settlement_prepare, @ro_open},
    {:autolaunch_robinhood_bid_prepare, Account, :robinhood_bid_prepare, @ro_open},
    {:autolaunch_robinhood_bid_settlement_prepare, Account, :robinhood_bid_settlement_prepare,
     @ro_open},
    {:autolaunch_launch_prepare, Account, :launch_prepare, @write_open},
    {:autolaunch_finish_prepare, Account, :finish_prepare, @ro_open},
    {:autolaunch_stake_prepare, Account, :stake_prepare, @ro_open},
    {:autolaunch_trade_assets, Market, :trade_assets, @ro_closed},
    {:autolaunch_trade_quote, Market, :trade_quote, @ro_open},
    {:autolaunch_trade_spreads, Market, :trade_spreads, @ro_open},
    {:autolaunch_strategy_plan, Market, :strategy_plan, @ro_closed},
    {:autolaunch_trade_prepare, Account, :trade_prepare, @ro_open}
  ]

  resources do
    resource Market
    resource Account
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

defmodule RegentsWeb.Autolaunch.AgentTools.FeatureEnabled do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @flags [
    :exposure,
    :agent_bids,
    :agent_robinhood_bids,
    :agent_launches,
    :agent_finish,
    :agent_staking
  ]

  @impl true
  def describe(opts), do: "Autolaunch feature #{Keyword.fetch!(opts, :feature)} is enabled"

  @impl true
  def match?(_actor, _context, opts) do
    case Keyword.fetch!(opts, :feature) do
      :trade ->
        match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_base_deployment)) or
          match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_robinhood_deployment))

      flag when flag in @flags ->
        Application.get_env(:regents, flag, :off) == :on
    end
  end
end
