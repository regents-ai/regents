defmodule Regents.Autolaunch.AgentRobinhoodBid.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown
  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentRobinhoodBid do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.AgentAction
  alias Regents.Autolaunch.AgentRobinhoodBid.Refused
  alias Regents.Autolaunch.Robinhood.{Lab, StockBidActions, StockBidSettlementActions}

  @passthrough ~w(
    invalid_slippage invalid_decimal price_below_admissible_tick bidding_ended
    bid_preparation_unavailable amount_above_balance usdg_route_unavailable stock_not_listed
    not_your_bid auction_not_started auction_not_ended already_exited claim_not_open
    nothing_to_claim bid_not_exited failed_bid_returned settlement_reverted
    bid_needs_partial_exit_hints_unavailable price_history_long
  )a
  @aliases AgentAction.chain_aliases(
             ~w(invalid_chain_response invalid_block_header wrong_chain invalid_decimals)a
           )
           |> Map.merge(%{
             auction_not_listed: :auction_not_found,
             amount_required: :invalid_amount,
             amount_not_representable: :invalid_amount,
             max_price_required: :invalid_price,
             price_out_of_range: :invalid_price,
             stock_route_unavailable: :usdg_route_unavailable,
             quote_out_of_range: :usdg_route_unavailable,
             bid_not_found: :not_your_bid,
             bid_needs_partial_exit: :settlement_reverted
           })
  @typed [allow_empty?: true, trim?: false]
  @bid_id ~r/\A0x[0-9a-f]{40}:(0|[1-9][0-9]{0,77})\z/
  @max_bid_number Integer.pow(2, 256) - 1

  def enabled?, do: AgentAction.enabled?(:agent_robinhood_bids)
  def code(reason), do: AgentAction.map_code(reason, @passthrough, @aliases, :bid_unavailable)

  actions do
    action :prepare, :map do
      description "One USDG bid's wallet steps on a Robinhood Chain auction, for a wallet of the paired agent's person."

      argument :auction_id, :uuid,
        allow_nil?: false,
        description:
          "The auction's id exactly as autolaunch_auctions lists it, for a Robinhood Chain auction."

      argument :usdg_amount, :string,
        allow_nil?: false,
        constraints: @typed,
        description:
          "The total to bid in USDG, as a decimal with at most 6 decimal places. The bid converts it into the auction's stock and returns what is left over."

      argument :max_price, :string,
        allow_nil?: false,
        constraints: @typed,
        description:
          "The most to pay per token, as a decimal in the auction's stock. It is lowered to the auction's price grid."

      argument :slippage_percent, :string,
        constraints: @typed,
        description:
          "The most the stock bought may fall short of the route's estimate, in percent from 0 to 99.99 with at most two decimal places. 5 when left out."

      argument :signer, :string, description: AgentAction.signer_desc()
      run fn input, %{actor: actor} -> __MODULE__.bid_steps(input.arguments, actor) end
    end

    action :settle, :map do
      description "The return and claim of one of the paired agent's person's own bids on a Robinhood Chain auction."

      argument :bid, :string,
        allow_nil?: false,
        constraints: [trim?: false, match: @bid_id],
        description:
          "The bid's id exactly as autolaunch_my_positions gives it (bid), for a bid on Robinhood Chain."

      argument :signer, :string, description: AgentAction.signer_desc()
      run fn input, %{actor: actor} -> __MODULE__.settlement_steps(input.arguments, actor) end
    end
  end

  def bid_steps(args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      with {:ok, a} <- listed_auction(args.auction_id),
           :ok <- open(a),
           req =
             args
             |> Map.take([:usdg_amount, :max_price, :slippage_percent])
             |> Map.reject(&is_nil(elem(&1, 1)))
             |> Map.put(:auction, a.auction_address),
           {:ok, r} <- StockBidActions.review(req, signer),
           :ok <- open(r) do
        {:ok,
         %{
           kind: "bid",
           signer: signer,
           auction: %{id: a.id, address: a.auction_address},
           chain: r.chain,
           block: r.block,
           steps: r.steps,
           approved: not Enum.any?(r.steps, &(&1.step == "usdg_approval")),
           facts: r.facts
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent robinhood bid")
  end

  def settlement_steps(%{bid: bid} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn account, signer ->
      with {:ok, a, num} <- listed_bid(bid),
           {:ok, r} <-
             StockBidSettlementActions.review(
               %{auction: a.auction_address, bid_id: num},
               signer,
               account.wallet_addresses
             ) do
        {:ok,
         %{
           kind: "settle",
           signer: signer,
           bid: bid,
           auction: %{id: a.id, address: a.auction_address},
           chain: r.chain,
           block: r.block,
           steps: r.steps,
           facts: r.facts
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent robinhood bid")
  end

  defp listed_auction(id) do
    with {:ok, a} <- AgentAction.listed_auction(id),
         do: if(Lab.chain?(a.chain_id), do: {:ok, a}, else: {:error, :auction_not_listed})
  end

  defp listed_bid(bid) when is_binary(bid) do
    with [addr, num] <- String.split(bid, ":", parts: 2),
         {parsed, ""} when parsed >= 0 and parsed <= @max_bid_number <- Integer.parse(num),
         {:ok, %Regents.Autolaunch.Auction{} = a} <-
           Regents.Autolaunch.get_held_robinhood_auction(addr,
             actor: %Regents.Account.Actors.System{}
           ) do
      {:ok, a, num}
    else
      {:error, error} -> {:error, error}
      _ -> {:error, :not_your_bid}
    end
  end

  defp listed_bid(_), do: {:error, :not_your_bid}

  defp open(%Regents.Autolaunch.Auction{state: s}) when s in [:ended, :graduated, :failed],
    do: {:error, :bidding_ended}

  defp open(%Regents.Autolaunch.Auction{}), do: :ok
  defp open(%{blocked: nil}), do: :ok
  defp open(%{blocked: reason}), do: {:error, reason}

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end
end
