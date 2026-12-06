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

  @codes %{
    authentication_required: :authentication_required,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    auction_not_listed: :auction_not_found,
    invalid_slippage: :invalid_slippage,
    invalid_decimal: :invalid_decimal,
    amount_required: :invalid_amount,
    amount_not_representable: :invalid_amount,
    max_price_required: :invalid_price,
    price_out_of_range: :invalid_price,
    price_below_admissible_tick: :price_below_admissible_tick,
    bidding_ended: :bidding_ended,
    bid_preparation_unavailable: :bid_preparation_unavailable,
    amount_above_balance: :amount_above_balance,
    usdg_route_unavailable: :usdg_route_unavailable,
    stock_route_unavailable: :usdg_route_unavailable,
    quote_out_of_range: :usdg_route_unavailable,
    stock_not_listed: :stock_not_listed,
    not_your_bid: :not_your_bid,
    bid_not_found: :not_your_bid,
    auction_not_started: :auction_not_started,
    auction_not_ended: :auction_not_ended,
    already_exited: :already_exited,
    claim_not_open: :claim_not_open,
    nothing_to_claim: :nothing_to_claim,
    bid_not_exited: :bid_not_exited,
    failed_bid_returned: :failed_bid_returned,
    settlement_reverted: :settlement_reverted,
    bid_needs_partial_exit: :settlement_reverted,
    bid_needs_partial_exit_hints_unavailable: :bid_needs_partial_exit_hints_unavailable,
    price_history_long: :price_history_long,
    chain_unavailable: :chain_unavailable,
    invalid_chain_response: :chain_unavailable,
    invalid_block_header: :chain_unavailable,
    wrong_chain: :chain_unavailable,
    invalid_decimals: :chain_unavailable,
    robinhood_unavailable: :bid_unavailable,
    lab_config_changed: :bid_unavailable,
    invalid_auction: :bid_unavailable,
    lab_contract_missing: :bid_unavailable,
    unknown_auction: :bid_unavailable,
    auction_not_found: :bid_unavailable
  }

  @typed [allow_empty?: true, trim?: false]
  @bid_id ~r/\A0x[0-9a-f]{40}:(0|[1-9][0-9]{0,77})\z/
  @max_bid_number Integer.pow(2, 256) - 1
  @signer "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

  def enabled?, do: AgentAction.enabled?(:agent_robinhood_bids)
  def code(reason), do: Map.get(@codes, reason, :bid_unavailable)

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

      argument :signer, :string, description: @signer
      run fn input, %{actor: actor} -> __MODULE__.bid_steps(input.arguments, actor) end
    end

    action :settle, :map do
      description "The return and claim of one of the paired agent's person's own bids on a Robinhood Chain auction."

      argument :bid, :string,
        allow_nil?: false,
        constraints: [trim?: false, match: @bid_id],
        description:
          "The bid's id exactly as autolaunch_my_positions gives it (bid), for a bid on Robinhood Chain."

      argument :signer, :string, description: @signer
      run fn input, %{actor: actor} -> __MODULE__.settlement_steps(input.arguments, actor) end
    end
  end

  def bid_steps(args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _account, signer ->
      with {:ok, auction} <- listed_auction(args.auction_id),
           :ok <- open(auction),
           req =
             args
             |> Map.take([:usdg_amount, :max_price, :slippage_percent])
             |> Map.reject(&is_nil(elem(&1, 1)))
             |> Map.put(:auction, auction.auction_address),
           {:ok, reviewed} <- StockBidActions.review(req, signer),
           :ok <- open(reviewed) do
        {:ok,
         %{
           kind: "bid",
           signer: signer,
           auction: %{id: auction.id, address: auction.auction_address},
           chain: reviewed.chain,
           block: reviewed.block,
           steps: reviewed.steps,
           approved: not Enum.any?(reviewed.steps, &(&1.step == "usdg_approval")),
           facts: reviewed.facts
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent robinhood bid")
  end

  def settlement_steps(%{bid: bid} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn account, signer ->
      with {:ok, auction, number} <- listed_bid(bid),
           {:ok, reviewed} <-
             StockBidSettlementActions.review(
               %{auction: auction.auction_address, bid_id: number},
               signer,
               account.wallet_addresses
             ) do
        {:ok,
         %{
           kind: "settle",
           signer: signer,
           bid: bid,
           auction: %{id: auction.id, address: auction.auction_address},
           chain: reviewed.chain,
           block: reviewed.block,
           steps: reviewed.steps,
           facts: reviewed.facts
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent robinhood bid")
  end

  defp listed_auction(id) do
    with {:ok, auction} <- AgentAction.listed_auction(id) do
      if Lab.chain?(auction.chain_id), do: {:ok, auction}, else: {:error, :auction_not_listed}
    end
  end

  defp listed_bid(bid) when is_binary(bid) do
    with [address, number] <- String.split(bid, ":", parts: 2),
         {parsed, ""} when parsed >= 0 and parsed <= @max_bid_number <- Integer.parse(number),
         {:ok, %Regents.Autolaunch.Auction{} = auction} <-
           Regents.Autolaunch.get_held_robinhood_auction(address,
             actor: %Regents.Account.Actors.System{}
           ) do
      {:ok, auction, number}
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

    policy always() do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
