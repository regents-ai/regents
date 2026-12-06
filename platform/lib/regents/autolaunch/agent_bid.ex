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

  alias Regents.Autolaunch.{AgentAction, BidActions, BidIdentity, BidSettlementActions}
  alias Regents.Autolaunch.AgentBid.Refused

  @approvals ~w(token_approval permit2_approval usdc_approval)
  @typed [allow_empty?: true, trim?: false]
  @signer "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

  @codes %{
    authentication_required: :authentication_required,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    auction_not_found: :auction_not_found,
    invalid_amount: :invalid_amount,
    invalid_decimal: :invalid_decimal,
    invalid_price: :invalid_price,
    invalid_slippage: :invalid_slippage,
    price_below_admissible_tick: :price_below_admissible_tick,
    bidding_ended: :bidding_ended,
    bid_preparation_unavailable: :bid_preparation_unavailable,
    auction_currency_changed: :auction_currency_changed,
    amount_above_balance: :amount_above_balance,
    usdc_bids_unavailable: :usdc_bids_unavailable,
    stock_not_admitted: :stock_not_admitted,
    usdc_route_unavailable: :usdc_route_unavailable,
    not_your_bid: :not_your_bid,
    position_not_on_chain: :position_not_on_chain,
    bid_not_found: :bid_not_found,
    auction_not_started: :auction_not_started,
    auction_not_ended: :auction_not_ended,
    already_exited: :already_exited,
    claim_not_open: :claim_not_open,
    nothing_to_claim: :nothing_to_claim,
    bid_not_exited: :bid_not_exited,
    settlement_reverted: :settlement_reverted,
    bid_needs_partial_exit: :settlement_reverted,
    bid_needs_partial_exit_hints_unavailable: :bid_needs_partial_exit_hints_unavailable,
    price_history_long: :price_history_long,
    treasury_report_missing: :treasury_report_missing,
    treasury_not_verified: :treasury_report_missing,
    treasury_security_changed: :treasury_security_changed,
    treasury_source_reorged: :treasury_security_changed,
    treasury_safe_evidence_mismatch: :treasury_security_changed,
    treasury_evidence_invalid: :treasury_security_changed,
    treasury_evidence_hash_invalid: :treasury_security_changed,
    treasury_transfer_evidence_invalid: :treasury_security_changed,
    treasury_execution_evidence_invalid: :treasury_security_changed,
    treasury_execution_input_invalid: :treasury_security_changed,
    treasury_module_pagination_cycle: :treasury_security_changed,
    treasury_configuration_drift: :treasury_configuration_drift,
    chain_unavailable: :chain_unavailable,
    invalid_chain_response: :chain_unavailable,
    invalid_block_header: :chain_unavailable,
    transaction_missing: :chain_unavailable,
    wrong_chain: :chain_unavailable,
    treasury_observation_incomplete: :chain_unavailable,
    treasury_module_pagination_incomplete: :chain_unavailable,
    invalid_address: :bid_unavailable,
    lab_contract_missing: :bid_unavailable
  }

  def enabled?, do: AgentAction.enabled?(:agent_bids)
  def code(reason), do: Map.get(@codes, reason, :bid_unavailable)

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

      argument :signer, :string, description: @signer
      run fn input, %{actor: actor} -> __MODULE__.bid_steps(input.arguments, actor) end
    end

    action :settle, :map do
      description "The return and claim of one of the paired agent's person's own bids on a Base auction."

      argument :bid, :string,
        allow_nil?: false,
        constraints: BidIdentity.constraints(),
        description:
          "The bid's id exactly as autolaunch_my_positions gives it (bid), for a bid on Base."

      argument :signer, :string, description: @signer
      run fn input, context -> __MODULE__.settlement_steps(input.arguments, context) end
    end
  end

  def bid_steps(args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _account, signer ->
      req =
        args
        |> Map.take([:auction_id, :amount, :max_price, :slippage_percent])
        |> Map.reject(&is_nil(elem(&1, 1)))
        |> Map.put(:pay_with, args[:pay_with] && Atom.to_string(args.pay_with))

      with {:ok, reviewed} <- BidActions.review(req, signer),
           :ok <- bid_open(reviewed) do
        {:ok,
         %{
           kind: "bid",
           signer: signer,
           auction: %{id: reviewed.context.auction_id, address: reviewed.context.auction_address},
           chain: reviewed.chain,
           block: reviewed.block,
           steps: reviewed.steps,
           approved: not Enum.any?(reviewed.steps, &(&1.step in @approvals)),
           facts: reviewed.facts
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :bid_unavailable, "agent bid")
  end

  def settlement_steps(%{bid: bid} = args, context) do
    AgentAction.with_signer(Map.fetch!(context, :actor), args[:signer], fn _account, signer ->
      with {:ok, pos} <- own_bid(bid, context),
           {:ok, reviewed} <- BidSettlementActions.review(pos, signer) do
        {:ok,
         %{
           kind: "settle",
           signer: signer,
           bid: pos.bid_id,
           auction: %{id: pos.auction_id, address: reviewed.context.auction_address},
           chain: reviewed.chain,
           block: reviewed.block,
           steps: reviewed.steps,
           facts: reviewed.facts
         }}
      end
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

    policy always() do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
