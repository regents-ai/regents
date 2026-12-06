defmodule RegentsWeb.Autolaunch.ExposureAnswer do
  @moduledoc false

  alias Regents.Autolaunch.Exposure
  alias RegentsWeb.Autolaunch.{ApiError, Refusal}

  @integer_fields ~w(amount overnight session)

  @blocked %{
    too_small: "This amount is too small for the pool to pay anything back.",
    no_liquidity:
      "This token's pool has no liquidity yet, so it can't be bought or sold until liquidity is added.",
    not_enough_usdc: "This wallet holds less USDC than the amount to spend.",
    not_open: "Minting opens once the series has applied its first close.",
    ended: "This series has ended.",
    above_cap: "This amount would take the series past its deposit cap.",
    backing_short:
      "The series holds less stock than it owes, after the stock's issuer took some, so it takes no new deposits and this return would pay nothing.",
    not_enough_stock: "This wallet holds less of the stock than the amount to mint.",
    approve_first:
      "Approve the amount first; the next step can be sent once the approval is on the chain.",
    pair_required: "Until the series ends, only equal amounts of each token can be returned.",
    more_than_held: "This wallet holds less of a token than the amount to return or sell.",
    too_early: "The next price can be recorded only from an hour after its time.",
    price_too_old:
      "The feed had no price in the 84 hours before this moment, so it can never be recorded; the series can be ended once its recording window has passed.",
    missed_deadline:
      "The recording window for the next price has passed, so it can no longer be applied; the series can be ended.",
    price_available: "The next price was recorded in time, so the series cannot be ended for it.",
    not_overdue: "The recording window for the next price is still open."
  }

  @chain_unavail {:service_unavailable,
                  "Isolated Exposure to After-hours Stocks could not be read from the chain just now."}
  @site_unavail {:service_unavailable,
                 "Isolated Exposure to After-hours Stocks is not available on this site right now."}

  @refusals %{
    unknown_series:
      {:not_found,
       "There is no Isolated Exposure to After-hours Stocks series at that address on this site."},
    unknown_terms:
      {:not_found,
       "There are no Isolated Exposure to After-hours Stocks terms with that fingerprint on this site."},
    leg_required: {:unprocessable_entity, "Name the token to buy or sell: overnight or session."},
    invalid_amount:
      {:unprocessable_entity,
       "Send each amount as a whole number of raw units, above zero in total."},
    invalid_request:
      {:unprocessable_entity,
       "Send only the documented fields: kind as text, a signer address as text, and every amount as a whole number."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required: {:conflict, "This account has no wallet to act with."},
    authentication_required: {:unauthorized, "Nobody is signed in on this site in this browser."},
    chain_unavailable: @chain_unavail,
    invalid_chain_response: @chain_unavail,
    invalid_block_header: @chain_unavail,
    wrong_chain: @chain_unavail,
    exposure_off:
      {:not_found, "Isolated Exposure to After-hours Stocks is not enabled on this site."},
    exposure_deployment_missing: @site_unavail,
    base_deployment_mismatch: @site_unavail,
    missing_deployment_id: @site_unavail
  }

  def send(conn, result, shape), do: ApiError.answer(conn, answer(result, shape))
  def refuse(conn, reason), do: ApiError.answer(conn, {:error, refusal(reason)})

  def answer({:ok, result}, shape), do: {:ok, %{data: present(shape, result)}}
  def answer({:error, error}, _shape), do: {:error, refusal(reason(error))}

  def refusal(reason) do
    {status, message} = Map.fetch!(@refusals, reason)

    hint =
      if reason in [:invalid_amount, :invalid_request],
        do:
          "Use micro-USDC (6 decimals) for a buy amount, raw leg units for sell and redeem, and raw stock units for mint."

    Refusal.new(status, Atom.to_string(reason), message, hint)
  end

  def prepare_input(%{"kind" => kind} = body) when is_binary(kind) do
    if Enum.all?(body, &prepare_field?/1),
      do:
        {:ok,
         body |> Map.delete("kind") |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)},
      else: :error
  end

  def prepare_input(_), do: :error

  defp prepare_field?({k, v}) when k in ["kind", "signer"], do: is_binary(v)
  defp prepare_field?({"leg", v}), do: v in ["overnight", "session"]
  defp prepare_field?({k, v}) when k in @integer_fields, do: is_integer(v)
  defp prepare_field?(_), do: false

  defp reason(%Ash.Error.Invalid{}), do: :invalid_request
  defp reason(error), do: Exposure.reason(error)

  defp present(:list, list), do: Enum.map(list, &present(:series, &1))

  defp present(:series, s) do
    %{
      address: s.address,
      block: s.block,
      now: s.now,
      read_at: s.read_at,
      stock: s.stock,
      after_hours:
        Map.merge(s.overnight, %{
          ledger: s.night,
          supply: s.supply.overnight,
          pool: s.pools.overnight
        }),
      market_hours:
        Map.merge(s.session, %{ledger: s.day, supply: s.supply.session, pool: s.pools.session}),
      oracle: s.oracle,
      feed: s.feed,
      feed_phase: s.phase,
      terms_hash: s.terms_hash,
      terms_url:
        RegentsWeb.Endpoint.url() <> "/autolaunch/stock/isolated-afters/terms/" <> s.terms_hash,
      status: s.status,
      end_reason: s.end_reason,
      price: s.price,
      deposit_cap: s.deposit_cap,
      deposited: s.accounted,
      held: s.held,
      max_report_delay: s.max_report_delay,
      schedule:
        Enum.with_index(
          s.boundaries,
          &%{index: &2, at: &1, kind: if(rem(&2, 2) == 1, do: :open, else: :close)}
        ),
      prints: Enum.map(s.prints, &print/1),
      next: next(s.next)
    }
  end

  defp present(:holdings, h) do
    %{
      series: h.series.address,
      wallet: h.wallet,
      read_at: h.read_at,
      after_hours: h.overnight,
      market_hours: h.session,
      stock: h.stock,
      stock_allowance: h.allowance,
      usdc: h.usdc,
      returnable: %{
        after_hours: h.redeemable.overnight,
        market_hours: h.redeemable.session,
        stock: h.redeemable.paid
      }
    }
  end

  defp present(:prepare, p),
    do: %{
      kind: p.kind,
      signer: p.signer,
      chain: p.chain,
      steps: p.steps,
      approved: p.approved,
      blocked: blocked(p.blocked),
      facts: p.facts
    }

  defp next(nil), do: nil

  defp next(n),
    do: %{
      index: n.index,
      at: n.at,
      kind: if(n.open?, do: :open, else: :close),
      recordable_at: n.recordable_at,
      deadline: n.deadline
    }

  defp print(p),
    do: %{
      index: p.index,
      at: p.at,
      kind: if(p.open?, do: :open, else: :close),
      price: p.price,
      after_hours: p.night,
      market_hours: p.day,
      feed_round_id: p.round_id,
      feed_updated_at: p.updated_at,
      recorded_at: p.finalized_at
    }

  defp blocked(nil), do: nil
  defp blocked(reason), do: %{code: reason, message: Map.fetch!(@blocked, reason)}
end
