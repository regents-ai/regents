defmodule Regents.Autolaunch.AgentBid.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown
  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentBid do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{AgentAction, BidActions, BidSettlementActions}
  alias Regents.Autolaunch.AgentBid.Refused

  @approvals ~w(token_approval permit2_approval usdc_approval)
  @typed [allow_empty?: true, trim?: false]
  @passthrough ~w(
    auction_not_found invalid_amount invalid_decimal invalid_price invalid_slippage
    price_below_admissible_tick bidding_ended bid_preparation_unavailable auction_currency_changed
    amount_above_balance usdc_bids_unavailable stock_not_admitted usdc_route_unavailable
    not_your_bid position_not_on_chain bid_not_found auction_not_started auction_not_ended
    already_exited claim_not_open nothing_to_claim bid_not_exited settlement_reverted
    bid_needs_partial_exit_hints_unavailable price_history_long treasury_report_missing
    treasury_configuration_drift
  )a
  @id_re ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
  @signer_desc "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

  def enabled?, do: AgentAction.enabled?(:agent_bids)

  def code(reason),
    do:
      AgentAction.map_code(
        reason,
        @passthrough,
        %{bid_needs_partial_exit: :settlement_reverted},
        :bid_unavailable,
        treasury?: true,
        chain: ~w(invalid_chain_response invalid_block_header transaction_missing wrong_chain)a
      )

  actions do
    action :prepare, :map do
      description "One bid's wallet steps on a Base auction, for a wallet of the paired agent's person."

      argument :auction_id, :uuid,
        allow_nil?: false,
        description:
          "The auction's id exactly as autolaunch_auctions lists it, for a Base auction."

      argument :amount, :string,
        allow_nil?: false,
        constraints: @typed,
        description:
          "The total to bid, as a decimal in the currency paid, with at most as many decimal places as that currency has: the auction's own (its quote_token.decimals in autolaunch_auction) or, with pay_with USDC, USDC (6 decimals)."

      argument :max_price, :string,
        allow_nil?: false,
        constraints: @typed,
        description:
          "The most to pay per token, as a decimal in the auction's own currency. It is lowered to the auction's price grid."

      argument :pay_with, :atom,
        constraints: [one_of: [:USDC]],
        description:
          "USDC to pay in USDC on a Memestock auction that takes it; leave it out to pay in the auction's own currency."

      argument :slippage_percent, :string,
        constraints: @typed,
        description:
          "For a USDC bid, the most the stock bought may fall short of the route's estimate, in percent from 0 to 99.99 with at most two decimal places. 5 when left out."

      argument :signer, :string, description: @signer_desc
      run fn input, %{actor: actor} -> __MODULE__.bid_steps(input.arguments, actor) end
    end

    action :settle, :map do
      description "The return and claim of one of the paired agent's person's own bids on a Base auction."

      argument :bid, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 128, trim?: false, match: @id_re],
        description:
          "The bid's id exactly as autolaunch_my_positions gives it (bid), for a bid on Base."

      argument :signer, :string, description: @signer_desc
      run fn input, context -> __MODULE__.settlement_steps(input.arguments, context) end
    end
  end

  def bid_steps(args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      req =
        args
        |> Map.take([:auction_id, :amount, :max_price, :slippage_percent])
        |> Map.reject(&is_nil(elem(&1, 1)))
        |> Map.put(:pay_with, args[:pay_with] && Atom.to_string(args.pay_with))

      with {:ok, r} <- BidActions.review(req, signer), :ok <- bid_open(r) do
        {:ok,
         AgentAction.auction_answer(
           "bid",
           signer,
           r.context.auction_id,
           r.context.auction_address,
           r,
           %{
             approved: not Enum.any?(r.steps, &(&1.step in @approvals))
           }
         )}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent bid")
  end

  def settlement_steps(%{bid: bid} = args, context) do
    AgentAction.with_signer(Map.fetch!(context, :actor), args[:signer], fn _, signer ->
      with {:ok, pos} <- own_bid(bid, context),
           {:ok, r} <- BidSettlementActions.review(pos, signer),
           do:
             {:ok,
              AgentAction.auction_answer(
                "settle",
                signer,
                pos.auction_id,
                r.context.auction_address,
                r,
                %{
                  bid: pos.bid_id
                }
              )}
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent bid")
  end

  defp bid_open(%{blocked: :bidding_ended}), do: {:error, :bidding_ended}
  defp bid_open(_), do: :ok

  defp own_bid(bid, context) do
    case Regents.Autolaunch.get_agent_bid_position(bid, Ash.Context.to_opts(context)) do
      {:ok, %Regents.Autolaunch.Bid{} = pos} -> {:ok, pos}
      {:ok, nil} -> {:error, :not_your_bid}
      {:error, error} -> {:error, error}
    end
  end

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end

  code_interface do
    define :prepare_bid, action: :prepare, functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_bid_settlement,
      action: :settle,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
