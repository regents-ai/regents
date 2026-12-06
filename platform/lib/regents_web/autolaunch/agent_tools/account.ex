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
    Exposure
  }

  alias RegentsWeb.Autolaunch.{AccountAnswer, ApiError, ExposureAnswer, Prelaunch, TradeAnswer}

  @text [allow_empty?: true, trim?: false]
  @raw [trim?: false]
  @uint256_max 2 ** 256 - 1
  @draft_fields ~w(name symbol description website telegram discord other_link_1 other_link_2 other_link_3)a

  actions do
    action :revstake_draft, :map do
      allow_nil? true
      run fn _, %{actor: actor} -> ApiError.data(AccountAnswer.draft("revstake", actor)) end
    end

    action :revstake_draft_save, :map do
      for f <- @draft_fields ++ [:treasury], do: argument(f, :string, constraints: @text)
      argument :treasury_path, :atom, constraints: [one_of: [:safe, :contract, :eoa]]
      argument :image, :map
      run fn input, %{actor: actor} -> __MODULE__.save("revstake", input.arguments, actor) end
    end

    action :memestock_draft, :map do
      allow_nil? true
      run fn _, %{actor: actor} -> ApiError.data(AccountAnswer.draft("memestock", actor)) end
    end

    action :memestock_draft_save, :map do
      for f <- @draft_fields ++ [:stock_address], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: [one_of: [:base, :robinhood]]
      argument :image, :map
      run fn input, %{actor: actor} -> __MODULE__.save("memestock", input.arguments, actor) end
    end

    action :my_positions, :map do
      run fn _, %{actor: actor} -> ApiError.data(AccountAnswer.positions(actor)) end
    end

    action :my_after_hour_stocks, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      run fn %{arguments: %{series: series}}, %{actor: actor} ->
        Exposure.exposure_holdings(series, actor: actor)
        |> ExposureAnswer.answer(:holdings)
        |> ApiError.data()
      end
    end

    action :after_hour_stocks_prepare, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: [:buy, :sell, :mint, :redeem, :update, :end]]

      argument :leg, :atom, constraints: [one_of: [:overnight, :session]]
      argument :amount, :integer, constraints: [min: 1, max: @uint256_max]

      for f <- [:overnight, :session],
          do: argument(f, :integer, constraints: [min: 0, max: @uint256_max])

      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        if Regents.Autolaunch.Prelaunch.read_only?() do
          {:error, Prelaunch.refusal()}
        else
          extra = args |> Map.drop([:series, :kind]) |> drop_nils()

          Exposure.prepare_exposure(args.series, args.kind, extra, actor: actor)
          |> ExposureAnswer.answer(:prepare)
          |> ApiError.data()
        end
      end
    end

    action :bid_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false

      for f <- [:amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      argument :pay_with, :atom, constraints: [one_of: [:USDC]]
      argument :slippage_percent, :string, constraints: @text
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_bid(drop_nils(args), actor: actor) end,
          AgentBid.Refused
        )
      end
    end

    action :bid_settlement_prepare, :map do
      argument :bid, :string, allow_nil?: false, constraints: @raw
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_bid_settlement(drop_nils(args), actor: actor) end,
          AgentBid.Refused
        )
      end
    end

    action :robinhood_bid_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false

      for f <- [:usdg_amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      argument :slippage_percent, :string, constraints: @text
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_robinhood_bid(drop_nils(args), actor: actor) end,
          AgentRobinhoodBid.Refused
        )
      end
    end

    action :robinhood_bid_settlement_prepare, :map do
      argument :bid, :string, allow_nil?: false, constraints: @raw
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn ->
            Regents.Autolaunch.prepare_robinhood_bid_settlement(drop_nils(args), actor: actor)
          end,
          AgentRobinhoodBid.Refused
        )
      end
    end

    action :launch_prepare, :map do
      argument :draft, :uuid, allow_nil?: false
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_launch(drop_nils(args), actor: actor) end,
          AgentLaunch.Refused
        )
      end
    end

    action :finish_prepare, :map do
      argument :auction_id, :uuid, allow_nil?: false
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_finish(drop_nils(args), actor: actor) end,
          AgentFinish.Refused
        )
      end
    end

    action :stake_prepare, :map do
      argument :token_id, :uuid, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:stake, :unstake, :claim]]
      argument :amount, :string, constraints: @text
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        prepare_step(
          fn -> Regents.Autolaunch.prepare_stake(drop_nils(args), actor: actor) end,
          AgentStake.Refused
        )
      end
    end

    action :trade_prepare, :map do
      argument :chain, :atom, allow_nil?: false, constraints: [one_of: [:base, :robinhood]]

      for f <- [:sell, :buy, :amount],
          do: argument(f, :string, allow_nil?: false, constraints: @raw)

      argument :slippage_bps, :integer, constraints: [min: 1, max: 1000]
      argument :signer, :string, constraints: @raw

      run fn %{arguments: args}, %{actor: actor} ->
        if Regents.Autolaunch.Prelaunch.read_only?(),
          do: {:error, Prelaunch.refusal()},
          else: TradeAnswer.prepare(args, actor)
      end
    end
  end

  @doc false
  def save(kind, arguments, actor) do
    if Regents.Autolaunch.Prelaunch.read_only?(),
      do: {:error, Prelaunch.refusal()},
      else:
        kind
        |> AccountAnswer.save_draft(AccountAnswer.draft_params(arguments), actor)
        |> ApiError.data()
  end

  defp prepare_step(fun, refused_mod) do
    if Regents.Autolaunch.Prelaunch.read_only?() do
      {:error, Prelaunch.refusal()}
    else
      case fun.() do
        {:ok, answer} ->
          {:ok, answer}

        {:error, %Ash.Error.Unknown{errors: [%{__struct__: ^refused_mod} = refused | _]}} ->
          {:error, refused}

        {:error, %Ash.Error.Invalid{}} ->
          {:error, refused_mod.exception(reason: :invalid_request)}

        {:error, %Ash.Error.Forbidden{}} ->
          {:error, refused_mod.exception(reason: :invalid_request)}

        {:error, other} ->
          {:error, other}
      end
    end
  end

  defp drop_nils(map), do: Map.reject(map, fn {_k, v} -> is_nil(v) end)

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([
             :revstake_draft_save,
             :memestock_draft_save,
             :after_hour_stocks_prepare,
             :bid_prepare,
             :bid_settlement_prepare,
             :robinhood_bid_prepare,
             :robinhood_bid_settlement_prepare,
             :launch_prepare,
             :finish_prepare,
             :stake_prepare,
             :trade_prepare
           ]) do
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
