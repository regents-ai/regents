defmodule RegentsWeb.Autolaunch.AgentTools.Account do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: RegentsWeb.Autolaunch.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{
    AgentBid,
    AgentFinish,
    AgentLaunch,
    AgentRobinhoodBid,
    AgentStake,
    Exposure,
    WalletXray
  }

  alias RegentsWeb.Autolaunch.{
    AccountAnswer,
    ApiError,
    ExposureAnswer,
    Prelaunch,
    Refusal,
    TradeAnswer
  }

  @text [allow_empty?: true, trim?: false]
  @raw [trim?: false]
  @uint256_max 2 ** 256 - 1
  @draft_fields ~w(name symbol description website telegram discord other_link_1 other_link_2 other_link_3)a

  actions do
    action :revstake_draft, :map do
      allow_nil? true
      run fn _, %{actor: a} -> ApiError.data(AccountAnswer.draft("revstake", a)) end
    end

    action :revstake_draft_save, :map do
      for f <- @draft_fields ++ [:treasury], do: argument(f, :string, constraints: @text)
      argument :treasury_path, :atom, constraints: [one_of: [:safe, :contract, :eoa]]
      argument :image, :map
      run fn i, %{actor: a} -> __MODULE__.save("revstake", i.arguments, a) end
    end

    action :memestock_draft, :map do
      allow_nil? true
      run fn _, %{actor: a} -> ApiError.data(AccountAnswer.draft("memestock", a)) end
    end

    action :memestock_draft_save, :map do
      for f <- @draft_fields ++ [:stock_address], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: [one_of: [:base, :robinhood]]
      argument :image, :map
      run fn i, %{actor: a} -> __MODULE__.save("memestock", i.arguments, a) end
    end

    action :my_positions, :map do
      run fn _, %{actor: a} -> ApiError.data(AccountAnswer.positions(a)) end
    end

    action :my_after_hour_stocks, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      run fn %{arguments: %{series: s}}, %{actor: a} ->
        s
        |> Exposure.exposure_holdings(actor: a)
        |> ExposureAnswer.answer(:holdings)
        |> ApiError.data()
      end
    end

    action :after_hour_stocks_prepare, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: ~w(buy sell mint redeem update end)a]

      argument :leg, :atom, constraints: [one_of: [:overnight, :session]]
      argument :amount, :integer, constraints: [min: 1, max: @uint256_max]

      for f <- [:overnight, :session],
          do: argument(f, :integer, constraints: [min: 0, max: @uint256_max])

      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: a} ->
        when_open(fn ->
          args.series
          |> Exposure.prepare_exposure(
            args.kind,
            args |> Map.drop([:series, :kind]) |> drop_nils(),
            actor: a
          )
          |> ExposureAnswer.answer(:prepare)
          |> ApiError.data()
        end)
      end
    end

    action :bid_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false

      for f <- [:amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      argument :pay_with, :atom, constraints: [one_of: [:USDC]]
      argument :slippage_percent, :string, constraints: @text
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:bid, args, a) end
    end

    action :bid_settlement_prepare, :map do
      argument :bid, :string, allow_nil?: false, constraints: @raw
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:bid_settlement, args, a) end
    end

    action :robinhood_bid_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false

      for f <- [:usdg_amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      argument :slippage_percent, :string, constraints: @text
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:robinhood_bid, args, a) end
    end

    action :robinhood_bid_settlement_prepare, :map do
      argument :bid, :string, allow_nil?: false, constraints: @raw
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: a} ->
        prepare_step(:robinhood_bid_settlement, args, a)
      end
    end

    action :launch_prepare, :map do
      argument :draft, :uuid, allow_nil?: false
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:launch, args, a) end
    end

    action :finish_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:finish, args, a) end
    end

    action :stake_prepare, :map do
      argument :token_id, :uuid, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:stake, :unstake, :claim]]
      argument :amount, :string, constraints: @text
      argument :signer, :string, constraints: @raw
      run fn %{arguments: args}, %{actor: a} -> prepare_step(:stake, args, a) end
    end

    action :trade_prepare, :map do
      argument :chain, :atom,
        allow_nil?: false,
        constraints: [one_of: [:base, :robinhood]],
        description: "Target chain for the swap: base or robinhood."

      argument :sell, :string,
        allow_nil?: false,
        constraints: @raw,
        description: "Token symbol (ETH, USDC, WETH, NVDA, etc.) or ERC-20 address to sell."

      argument :buy, :string,
        allow_nil?: false,
        constraints: @raw,
        description: "Token symbol or ERC-20 contract address to buy."

      argument :amount, :string,
        allow_nil?: false,
        constraints: @raw,
        description: "Positive decimal human-readable amount of the sell asset (e.g. \"100\")."

      argument :slippage_bps, :integer,
        constraints: [min: 1, max: 1000],
        description: "Optional slippage tolerance in basis points (1..1000, default 50)."

      argument :signer, :string,
        constraints: @raw,
        description:
          "Signer 0x wallet address, .base.eth Basename, or .eth ENS name. Required when calling anonymously in zero-auth Hosted MCP mode; when signed in as a paired agent, omit it to use your person's signed-in wallet."

      run fn %{arguments: args}, %{actor: a} ->
        TradeAnswer.prepare(args, a)
      end
    end

    action :prepare_revoke, :map do
      argument :token, :string,
        allow_nil?: false,
        constraints: @raw,
        description:
          "Base ERC-20 token symbol (e.g. USDC, WETH, AERO) or contract address (0x...) whose allowance to revoke."

      argument :spender, :string,
        allow_nil?: false,
        constraints: @raw,
        description: "Approved spender contract address (0x...) to set allowance to 0 for."

      argument :signer, :string,
        constraints: @raw,
        description:
          "Signer Base 0x wallet address, .base.eth Basename, or .eth ENS name. Required when calling anonymously without sign-in; when signed in as a paired agent, omit it to use your person's signed-in wallet."

      run fn %{arguments: args}, %{actor: a} ->
        case WalletXray.prepare_revoke_for_actor(args, a) do
          {:ok, prepared} ->
            {:ok, prepared}

          {:error, reason} ->
            {status, msg} = WalletXray.refusal(reason)
            {:error, Refusal.new(status, Atom.to_string(reason), msg)}
        end
      end
    end
  end

  def save(kind, arguments, actor),
    do:
      when_open(fn ->
        kind
        |> AccountAnswer.save_draft(AccountAnswer.draft_params(arguments), actor)
        |> ApiError.data()
      end)

  defp when_open(fun),
    do:
      if(Regents.Autolaunch.Prelaunch.read_only?(),
        do: {:error, Prelaunch.refusal()},
        else: fun.()
      )

  defp prepare_step(kind, args, actor) do
    {fun, refused_mod} = prepare_target(kind)

    when_open(fn ->
      case fun.(drop_nils(args), actor: actor) do
        {:ok, answer} ->
          {:ok, answer}

        {:error, %Ash.Error.Unknown{errors: [%{__struct__: ^refused_mod} = refused | _]}} ->
          {:error, refused}

        {:error, %mod{}} when mod in [Ash.Error.Invalid, Ash.Error.Forbidden] ->
          {:error, refused_mod.exception(reason: :invalid_request)}

        {:error, other} ->
          {:error, other}
      end
    end)
  end

  defp prepare_target(:bid), do: {&Regents.Autolaunch.prepare_bid/2, AgentBid.Refused}

  defp prepare_target(:bid_settlement),
    do: {&Regents.Autolaunch.prepare_bid_settlement/2, AgentBid.Refused}

  defp prepare_target(:robinhood_bid),
    do: {&Regents.Autolaunch.prepare_robinhood_bid/2, AgentRobinhoodBid.Refused}

  defp prepare_target(:robinhood_bid_settlement),
    do: {&Regents.Autolaunch.prepare_robinhood_bid_settlement/2, AgentRobinhoodBid.Refused}

  defp prepare_target(:launch), do: {&Regents.Autolaunch.prepare_launch/2, AgentLaunch.Refused}
  defp prepare_target(:finish), do: {&Regents.Autolaunch.prepare_finish/2, AgentFinish.Refused}
  defp prepare_target(:stake), do: {&Regents.Autolaunch.prepare_stake/2, AgentStake.Refused}

  defp drop_nils(map), do: Map.reject(map, fn {_, v} -> is_nil(v) end)

  policies do
    policy action([:trade_prepare, :prepare_revoke]) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if actor_attribute_equals(:role, :public)
    end

    policy action(~w(
      revstake_draft revstake_draft_save memestock_draft memestock_draft_save
      my_positions my_after_hour_stocks after_hour_stocks_prepare bid_prepare
      bid_settlement_prepare robinhood_bid_prepare robinhood_bid_settlement_prepare
      launch_prepare finish_prepare stake_prepare
    )a) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action(~w(
      revstake_draft_save memestock_draft_save after_hour_stocks_prepare bid_prepare
      bid_settlement_prepare robinhood_bid_prepare robinhood_bid_settlement_prepare
      launch_prepare finish_prepare stake_prepare
    )a) do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end

    for {actions, feature} <- [
          {[:my_after_hour_stocks, :after_hour_stocks_prepare], :exposure},
          {[:bid_prepare, :bid_settlement_prepare], :agent_bids},
          {[:robinhood_bid_prepare, :robinhood_bid_settlement_prepare], :agent_robinhood_bids},
          {:launch_prepare, :agent_launches},
          {:finish_prepare, :agent_finish},
          {:stake_prepare, :agent_staking},
          {:trade_prepare, :trade}
        ] do
      policy action(actions) do
        authorize_if {RegentsWeb.Autolaunch.AgentTools.FeatureEnabled, feature: feature}
      end
    end
  end
end
