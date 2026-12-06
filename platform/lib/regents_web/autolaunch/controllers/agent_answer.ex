defmodule RegentsWeb.Autolaunch.AgentAnswer do
  @moduledoc false

  import Phoenix.Controller, only: [json: 2]

  alias Regents.Autolaunch.{
    AgentBid,
    AgentFinish,
    AgentLaunch,
    AgentPayment,
    AgentRobinhoodBid,
    AgentStake,
    AgentSwap,
    ReadFailure
  }

  alias RegentsWeb.Autolaunch.ApiError

  @hint "See /docs/autolaunch for the signed HTTP and hosted MCP inputs."
  @treasury_checked {:conflict,
                     "Bidding is paused on this auction while its treasury is checked."}
  @unavailable {:service_unavailable, "That did not go through. Try again in a moment."}

  @shared %{
    authentication_required:
      {:unauthorized, "Your person's Regent account could not be read; nothing was prepared."},
    wrong_signer: {:forbidden, "That wallet is not one of your person's own wallets."},
    wallet_required:
      {:conflict,
       "Your person's Regent account has no verified wallet to act with, or signer is not a wallet address."},
    token_not_found: {:not_found, "There is no token listed here with that id."},
    invalid_price:
      {:unprocessable_entity, "Send a max_price above zero that the auction can hold."},
    invalid_slippage:
      {:unprocessable_entity,
       "Send slippage_percent from 0 to 99.99, with at most two decimal places."},
    price_below_admissible_tick:
      {:unprocessable_entity,
       "That max_price does not reach an allowed price above the auction's clearing price."},
    bidding_ended:
      {:conflict, "Bidding has ended on this auction, so the auction would refuse this bid."},
    auction_not_started: {:conflict, "Bidding has not started on this auction."},
    already_exited: {:conflict, "This bid has already been returned."},
    claim_not_open: {:conflict, "Tokens cannot be claimed yet."},
    nothing_to_claim: {:conflict, "This bid has no tokens to claim."},
    bid_not_exited: {:conflict, "Return this bid before claiming its tokens."},
    settlement_reverted: {:conflict, "The auction refused this right now."},
    bid_needs_partial_exit_hints_unavailable:
      {:service_unavailable,
       "This bid was only partly filled and the auction's records for it could not be traced. Try again in a moment."},
    price_history_long:
      {:service_unavailable,
       "This auction's price history is long, and only part of it could be read just now. Try again to read on."},
    bid_unavailable: @unavailable,
    launch_unavailable: @unavailable,
    finish_unavailable: @unavailable,
    stake_unavailable: @unavailable,
    swap_unavailable: @unavailable,
    payment_unavailable: @unavailable
  }

  @kinds %{
    bid: %{
      mod: AgentBid.Refused,
      label: "agent bid",
      fallback: :bid_unavailable,
      hint: nil,
      fields: %{
        prepare: ~w(auction_id amount max_price pay_with slippage_percent signer),
        settle: ~w(signer)
      },
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send only the documented fields, each as text: auction_id, amount, max_price, pay_with, slippage_percent and signer for a bid; signer for a bid's settlement."},
        auction_not_found: {:not_found, "There is no Base auction listed here with that id."},
        invalid_amount:
          {:unprocessable_entity,
           "Send amount as a decimal above zero with no more decimal places than the currency paid allows."},
        invalid_decimal: {:unprocessable_entity, "Send max_price as a decimal above zero."},
        bid_preparation_unavailable: {:conflict, "Bidding is not open on this auction yet."},
        treasury_report_missing: {:conflict, "Bidding is not open on this auction yet."},
        treasury_security_changed: @treasury_checked,
        treasury_configuration_drift: @treasury_checked,
        auction_currency_changed:
          {:conflict,
           "This auction's currency does not match its record. Bidding is paused here."},
        amount_above_balance: {:conflict, "That is more than this wallet holds."},
        usdc_bids_unavailable: {:conflict, "USDC bids are not available on this auction."},
        stock_not_admitted:
          {:conflict, "This stock token is not admitted for USDC bids right now."},
        usdc_route_unavailable:
          {:conflict, "The USDC route did not return a usable estimate. Try a different amount."},
        not_your_bid: {:not_found, "None of your person's wallets holds a bid with that id."},
        position_not_on_chain: {:conflict, "This bid has no on-chain record to settle."},
        bid_not_found: {:conflict, "The auction has no record of this bid."},
        auction_not_ended: {:conflict, "Bidding has not ended on this auction."},
        chain_unavailable:
          {:service_unavailable, "Base could not be read just now. Try again in a moment."}
      }
    },
    robinhood_bid: %{
      mod: AgentRobinhoodBid.Refused,
      label: "agent robinhood bid",
      fallback: :bid_unavailable,
      hint: nil,
      fields: %{
        prepare: ~w(auction_id usdg_amount max_price slippage_percent signer),
        settle: ~w(signer)
      },
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send only the documented fields, each as text: auction_id, usdg_amount, max_price, slippage_percent and signer for a bid; signer for a bid's settlement."},
        auction_not_found:
          {:not_found, "There is no Robinhood Chain auction taking bids here with that id."},
        invalid_amount:
          {:unprocessable_entity,
           "Send usdg_amount as a decimal above zero with at most 6 decimal places."},
        invalid_decimal:
          {:unprocessable_entity, "Send usdg_amount and max_price as plain decimals above zero."},
        bid_preparation_unavailable:
          {:conflict,
           "No bid at that max_price can be placed on this auction now. Set it above the auction's current price."},
        amount_above_balance: {:conflict, "This wallet holds less USDG than that."},
        usdg_route_unavailable:
          {:conflict,
           "USDG cannot be converted for this auction right now. Try a different amount."},
        stock_not_listed:
          {:conflict, "This auction's stock is not one this site lists, so nothing is prepared."},
        not_your_bid:
          {:not_found,
           "None of your person's wallets holds a bid with that id on a Robinhood Chain auction listed here."},
        auction_not_ended: {:conflict, "This bid stays in the auction until bidding ends."},
        failed_bid_returned:
          {:conflict,
           "This bid was returned in full: the launch did not raise enough, and there are no tokens to claim."},
        chain_unavailable:
          {:service_unavailable,
           "Robinhood Chain could not be read just now. Try again in a moment."}
      }
    },
    launch: %{
      mod: AgentLaunch.Refused,
      label: "agent launch",
      fallback: :launch_unavailable,
      hint: nil,
      fields: %{prepare: ~w(signer)},
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send the draft's id as it is given, and only signer in the body, as text."},
        agent_not_paired:
          {:forbidden, "Pair this named agent with your account before private work."},
        launch_draft_not_found: {:not_found, "Your person has no saved draft with that id."},
        launch_metadata_incomplete:
          {:conflict,
           "This draft is missing something the launch needs: a name, ticker, description and picture, each within the launch's limits."},
        agent_treasury_unconfirmed:
          {:conflict,
           "You chose this draft's treasury. Your person confirms it on the create page first."},
        launch_treasury_invalid:
          {:conflict,
           "This draft needs a whole treasury address and its kind. A treasury held by a private key also needs your person's own acknowledgement on the create page."},
        launch_treasury_refused:
          {:conflict,
           "This address cannot be a launch treasury. Save a different one on the draft."},
        treasury_report_missing:
          {:conflict,
           "This draft's treasury has not been checked yet. Your person checks it on the create page."},
        treasury_security_changed:
          {:conflict,
           "The treasury's setup changed since it was checked. Your person checks it again on the create page."},
        treasury_configuration_drift:
          {:conflict,
           "The Safe's transactions were sent before its current setup. Your person sends new ones from the Safe and verifies it again on the create page."},
        launches_paused: {:conflict, "New launches are paused right now."},
        strategy_not_bound:
          {:conflict,
           "This launch factory and its strategy do not match, so nothing was prepared."},
        stock_invalid:
          {:conflict, "This draft names no stock its chain lists. Save one on the draft first."},
        stock_not_admitted:
          {:conflict, "This stock is not open for launches right now. Choose another."},
        stocks_unavailable: {:conflict, "Memestock launches on Base are not open on this site."},
        robinhood_unavailable:
          {:conflict, "Memestock launches on Robinhood Chain are not open on this site."},
        too_many_preparations:
          {:too_many_requests,
           "You already have 20 unused launch steps from the last 24 hours, and each stays good for 24 hours. Prepare a different one once the oldest is a day old."},
        chain_unavailable:
          {:service_unavailable, "The chain could not be read just now. Try again in a moment."}
      }
    },
    finish: %{
      mod: AgentFinish.Refused,
      label: "agent finish",
      fallback: :finish_unavailable,
      hint: nil,
      fields: %{prepare: ~w(signer)},
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send the auction's id as autolaunch_auctions lists it, and only signer in the body, as text."},
        auction_not_found: {:not_found, "There is no auction listed here with that id."},
        auction_finished:
          {:conflict, "This auction is already finished, so the launchpad would refuse this."},
        chain_unavailable:
          {:service_unavailable,
           "The auction's chain could not be read just now. Try again in a moment."}
      }
    },
    stake: %{
      mod: AgentStake.Refused,
      label: "agent stake",
      fallback: :stake_unavailable,
      hint: nil,
      fields: %{prepare: ~w(kind amount signer)},
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send the token's id as autolaunch_tokens lists it, and in the body kind as stake, unstake or claim, amount for unstake only, and signer if you like, each as text."},
        invalid_amount:
          {:unprocessable_entity,
           "Send amount as a decimal above zero with at most 18 decimal places that the staking contract can move at once."},
        nothing_to_stake: {:conflict, "This wallet holds none of this token."},
        amount_above_stake: {:conflict, "That is more than this wallet has staked."},
        chain_unavailable:
          {:service_unavailable,
           "The staking contract could not be read just now. Try again in a moment."}
      }
    },
    swap: %{
      mod: AgentSwap.Refused,
      label: "agent swap",
      fallback: :swap_unavailable,
      hint: @hint,
      fields: %{prepare: ~w(direction amount protection signer)},
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send the token's id as autolaunch_tokens lists it, and in the body direction as buy or sell and amount, with protection and signer if you like, each as text."},
        swap_not_offered:
          {:conflict, "This tool only prepares swaps for tokens on Base mainnet."},
        invalid_amount:
          {:unprocessable_entity,
           "Send amount as a decimal above zero with no more decimal places than the side you spend has, small enough for the pool to take at once."},
        protection_out_of_range:
          {:unprocessable_entity,
           "Send protection as a number from 1 to 10, or leave it out for 6."},
        swap_not_open: {:conflict, "This token cannot be traded until its pool opens."},
        amount_above_balance: {:conflict, "This wallet holds less than that."},
        quote_unavailable:
          {:conflict, "The pool cannot fill this amount right now. Try a smaller amount."},
        chain_unavailable:
          {:service_unavailable, "The pool could not be read just now. Try again in a moment."}
      }
    },
    payment: %{
      mod: AgentPayment.Refused,
      label: "agent payment",
      fallback: :payment_unavailable,
      hint: @hint,
      fields: %{prepare: ~w(kind asset amount signer)},
      refusals: %{
        invalid_request:
          {:unprocessable_entity,
           "Send the token's id as autolaunch_tokens lists it, and in the body kind as pay or sweep, asset as usdc, regent or token, amount for pay only, and signer if you like, each as text."},
        invalid_amount:
          {:unprocessable_entity,
           "Send amount as a decimal above zero with no more decimal places than the asset has."},
        payment_not_offered: {:conflict, "This token does not take payments on this site."},
        payment_not_open:
          {:conflict,
           "Payments are not open on this token yet: it has no revenue split, treasury or payment address yet."},
        split_mismatch:
          {:conflict,
           "This token's revenue split or payment address is not the launch's own, so nothing was prepared."},
        amount_above_balance: {:conflict, "This wallet holds less than that."},
        nothing_to_sweep:
          {:conflict, "There is nothing of that asset waiting at the payment address right now."},
        chain_unavailable:
          {:service_unavailable, "Base could not be read just now. Try again in a moment."}
      }
    }
  }

  def send(conn, _kind, {:ok, answer}), do: json(conn, %{data: answer})
  def send(conn, kind, {:error, error}), do: refuse(conn, kind, extract(kind, error))

  def refuse(conn, kind, reason) do
    {status, code, message, hint} = refusal(kind, reason)

    if hint,
      do: ApiError.send(conn, status, code, message, hint),
      else: ApiError.send(conn, status, code, message)
  end

  def body(kind, reason) do
    {_status, code, message, hint} = refusal(kind, reason)
    if hint, do: ApiError.body(code, message, hint), else: ApiError.body(code, message)
  end

  def input(kind, operation \\ :prepare, body)

  def input(kind, operation, body) when is_map(body) do
    allowed = @kinds[kind].fields[operation]

    if Enum.all?(body, fn {k, v} -> k in allowed and is_binary(v) end),
      do: {:ok, body},
      else: :error
  end

  def input(_kind, _operation, _body), do: :error

  defp extract(:finish, %Ash.Error.Unknown{errors: [%AgentFinish.Refused{} = r]}), do: r

  defp extract(kind, %Ash.Error.Unknown{errors: [%{__struct__: mod, reason: r}]}) do
    if mod == @kinds[kind].mod, do: r, else: unexpected(kind, {mod, r})
  end

  defp extract(_kind, %Ash.Error.Invalid{}), do: :invalid_request
  defp extract(kind, error), do: unexpected(kind, error)

  defp unexpected(kind, error) do
    spec = @kinds[kind]
    ReadFailure.log(spec.label, error)
    spec.fallback
  end

  defp refusal(:finish, %AgentFinish.Refused{reason: :finish_not_open, opens_at: opens_at}),
    do:
      {:conflict, "finish_not_open",
       "Finishing this auction opens at block #{opens_at}; the launchpad refuses it before then.",
       nil}

  defp refusal(kind, %{reason: reason}), do: refusal(kind, reason)

  defp refusal(kind, reason) do
    spec = @kinds[kind]
    {status, message} = Map.get(spec.refusals, reason) || Map.fetch!(@shared, reason)
    {status, Atom.to_string(reason), message, spec.hint}
  end
end
