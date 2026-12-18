defmodule Regents.Autolaunch.Options.Compare do
  @moduledoc false

  alias Regents.Autolaunch.Options.{Config, Math}

  @price_labels %{
    "suggested_price" => "Suggested price",
    "indicative_price" => "Indicative price",
    "indicative" => "Indicative price",
    "funded_bid" => "Funded bid",
    "firm_quote" => "Firm quote",
    "filled" => "Filled",
    "listing" => "Listing",
    "none" => "No price"
  }

  @reasons %{
    "no_bid" => {"No bid is currently available for these terms.", true},
    "stale_source" => {"Market data is older than the allowed freshness window.", true},
    "different_terms" => {"These contracts do not share identical economic terms.", false},
    "retired_market" => {"This series belongs to a retired or inactive factory.", false},
    "restricted" => {"Access to this options venue or action is restricted.", false},
    "wrong_wallet" => {"The wallet does not match the signed-in account.", false},
    "approval_required" => {"A token approval is required before continuing.", false},
    "quote_expired" => {"The quote has expired and must be refreshed.", true},
    "action_paused" => {"This action is paused; deadlines are not extended.", true},
    "simulation_failed" => {"Pre-flight simulation did not succeed.", true},
    "options_disabled" => {"Autolaunch options are currently disabled.", false},
    "invalid_request" => {"One or more request parameters are invalid.", false},
    "unsupported_chain" => {"Only Base (chain 8453) is supported.", false},
    "source_unavailable" => {"The options data source is currently unavailable.", true}
  }

  @reason_codes ~w(
    no_bid stale_source different_terms retired_market restricted wrong_wallet
    approval_required quote_expired action_paused simulation_failed
    options_disabled invalid_request unsupported_chain source_unavailable
  )

  @economic_fields [
    {"chain_id", "Chain", :exact},
    {"underlying", "Underlying asset", :lower},
    {"settlement_asset", "Settlement asset", :settlement},
    {"quote_asset", "Quote asset", :lower},
    {"option_type", "Option type", :lower},
    {"direction", "Direction", :lower},
    {"amount_raw", "Amount", :string},
    {"strike_usdc_per_underlying", "Strike", :string},
    {"style", "Exercise style", :lower},
    {"expiry_s", "Expiry", :exact},
    {"exercise_deadline_s", "Exercise deadline", :exact},
    {"exercise_window_s", "Exercise window", :exact},
    {"multiplier", "Multiplier", :string},
    {"delivery_terms", "Delivery terms", :lower}
  ]

  @structural_differences [
    %{
      field: "transfer_rights",
      label: "Transfer rights",
      summary: "Greek options and Receipts are ERC-20 tokens; CoveredCallsV2 is listing-bound."
    },
    %{
      field: "pool_vs_listing",
      label: "Settlement model",
      summary:
        "Greek Receipts share a pool and pay exercise consideration first in redemption " <>
          "order; CoveredCallsV2 settles per listing."
    },
    %{
      field: "fee_basis",
      label: "Fee basis",
      summary:
        "CoveredCallsV2 charges a fee on premium; Greek applies redemption fees to " <>
          "redemption payout."
    },
    %{
      field: "pause_control",
      label: "Pause control",
      summary:
        "Venues have separate pause and corporate-action controls; pauses do not extend " <>
          "deadlines."
    }
  ]

  def price_label(kind) when is_atom(kind) and not is_nil(kind),
    do: kind |> Atom.to_string() |> price_label()

  def price_label(kind) when is_binary(kind), do: Map.get(@price_labels, kind, "No price")
  def price_label(_kind), do: "No price"

  def reason_codes, do: @reason_codes

  def reason_info(code) when is_atom(code) and not is_nil(code),
    do: code |> Atom.to_string() |> reason_info()

  def reason_info("authentication_required") do
    %{
      code: "authentication_required",
      message: "Sign in to view options positions.",
      retryable: false
    }
  end

  def reason_info(code) when is_binary(code) do
    case Map.get(@reasons, code) do
      {message, retryable} -> %{code: code, message: message, retryable: retryable}
      nil -> %{code: code, message: "Unknown options status reason.", retryable: false}
    end
  end

  def reason_info(_code), do: reason_info("invalid_request")

  def compare_terms(left, right) when is_map(left) and is_map(right) do
    l = Config.stringify_keys(left)
    r = Config.stringify_keys(right)
    differences = collect_differences(l, r)
    structural = structural_for(l["venue"], r["venue"])

    if differences == [] do
      %{
        comparable: true,
        bucket: "matched",
        differences: [],
        headline: nil,
        structural_differences: structural,
        best_price_allowed: true
      }
    else
      %{
        comparable: false,
        bucket: "different_terms",
        differences: differences,
        headline: window_headline(differences),
        structural_differences: structural,
        best_price_allowed: false
      }
    end
  end

  def partition_offers(target, offers) when is_map(target) and is_list(offers) do
    direction = target |> Config.stringify_keys() |> Map.get("direction", "sell")

    {matched_rev, diff_rev} =
      Enum.reduce(offers, {[], []}, fn offer, {matched, diff} ->
        cmp = compare_terms(target, offer)
        annotated = attach_comparison(offer, cmp)

        if cmp.comparable, do: {[annotated | matched], diff}, else: {matched, [annotated | diff]}
      end)

    matched = Enum.reverse(matched_rev)

    %{
      matched: matched,
      different_terms: Enum.reverse(diff_rev),
      best_price_offer_id: select_best_offer_id(matched, direction)
    }
  end

  defp collect_differences(left, right) do
    for {field, label, mode} <- @economic_fields,
        lv = field_value(left, field, mode),
        rv = field_value(right, field, mode),
        lv != rv do
      %{field: field, left: lv, right: rv, label: label}
    end
  end

  defp field_value(map, "settlement_asset", :settlement) do
    (map["settlement_asset"] || map["quote_asset"]) |> normalize_lower()
  end

  defp field_value(map, field, :lower), do: map |> Map.get(field) |> normalize_lower()
  defp field_value(map, field, :string), do: map |> Map.get(field) |> normalize_string()
  defp field_value(map, field, :exact), do: Map.get(map, field)

  defp normalize_lower(val) when is_binary(val), do: String.downcase(val)
  defp normalize_lower(val) when is_atom(val) and not is_nil(val), do: Atom.to_string(val)
  defp normalize_lower(val), do: val

  defp normalize_string(nil), do: nil
  defp normalize_string(val) when is_binary(val), do: val
  defp normalize_string(val) when is_integer(val), do: Integer.to_string(val)
  defp normalize_string(val) when is_atom(val), do: Atom.to_string(val)
  defp normalize_string(val), do: to_string(val)

  defp window_headline(differences) do
    case Enum.find(differences, &(&1.field == "exercise_window_s")) do
      %{left: left, right: right} ->
        if MapSet.new([left, right]) == MapSet.new([3_600, 86_400]),
          do: "You would have 1 hour to exercise instead of 24.",
          else: nil

      nil ->
        nil
    end
  end

  defp structural_for(left, right)
       when is_binary(left) and is_binary(right) and left != right,
       do: @structural_differences

  defp structural_for(left, right)
       when is_atom(left) and is_atom(right) and not is_nil(left) and not is_nil(right) and
              left != right,
       do: @structural_differences

  defp structural_for(_left, _right), do: []

  defp attach_comparison(offer, cmp) when is_map(offer), do: Map.put(offer, :comparison, cmp)

  defp select_best_offer_id(matched, direction) do
    priced =
      for offer <- matched,
          norm = Config.stringify_keys(offer),
          norm["stale"] != true and norm["retired"] != true,
          kind = norm["price_kind"],
          is_binary(kind) and kind != "none",
          {:ok, rat} <- [positive_price_rat(norm)] do
        {norm["id"], kind, rat}
      end

    best_if_uniform_kind(priced, normalize_lower(direction))
  end

  defp best_if_uniform_kind([], _direction), do: nil

  defp best_if_uniform_kind([{_id, first_kind, _rat} | _rest] = priced, direction) do
    if Enum.all?(priced, fn {_id, kind, _rat} -> kind == first_kind end) do
      priced |> pick_winner(direction) |> elem(0)
    else
      nil
    end
  end

  defp pick_winner(priced, direction) do
    Enum.reduce(priced, fn cand, best ->
      if better_entry?(cand, best, direction), do: cand, else: best
    end)
  end

  defp better_entry?({id1, _, {n1, d1}}, {id2, _, {n2, d2}}, direction) do
    lhs = n1 * d2
    rhs = n2 * d1

    cond do
      lhs == rhs -> to_string(id1) < to_string(id2)
      direction == "buy" -> lhs < rhs
      true -> lhs > rhs
    end
  end

  defp positive_price_rat(norm) do
    norm |> first_price_raw() |> parse_price_raw()
  end

  defp first_price_raw(norm) do
    Enum.find_value(
      ["price_raw", "premium_per_token_raw", "indicative_bid", "price"],
      &Map.get(norm, &1)
    )
  end

  defp parse_price_raw(val) when is_integer(val) and val > 0, do: {:ok, {val, 1}}
  defp parse_price_raw(val) when is_binary(val), do: parse_positive_rat(val)
  defp parse_price_raw(_val), do: :error

  defp parse_positive_rat(val) do
    case Math.parse_decimal_rat(val) do
      {:ok, {num, _den} = rat} when num > 0 -> {:ok, rat}
      _other -> :error
    end
  end
end
