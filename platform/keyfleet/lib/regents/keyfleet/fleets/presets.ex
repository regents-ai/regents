defmodule Regents.Keyfleet.Fleets.Presets do
  @moduledoc """
  Supply and price arithmetic for DB-backed Keyfleet presets:

    * `:classic` — 1,024 Keys from 10 USDC to 100 USDC (`classic_key_prices.txt`)
    * `:fibonacci` — uncapped Fibonacci level ladder starting at 10 USDC, ×1.2 per level
    * `:accelerant` — 2,000 Keys starting at 10 USDC, ×1.05 per mint
    * `:regents_club` — 1,998 Pass-claimed Keys (never sold)
    * `:trading` — 256-Key sovereign Trading Fleet ladder (10 USDC → 100 USDC)
    * `:personal` — single-owner private multi-agent workspace (1 synthetic Key, no Key sale)

  Resolves each fleet's preset from its DB-backed `Regents.Keyfleet.Fleets.Fleet`
  record (via `Fleets.get_fleet_record/1`), falling back cleanly to seed defaults
  when offline or at compile time.
  """

  alias Regents.Keyfleet.{Fleets, InfluencerCurve}

  @q_usdc 10_000_000
  @accelerant_max_keys 2_000
  @club_supply 1_998
  @trading_max_keys 256
  @personal_supply 1
  @influencer_max_keys InfluencerCurve.max_paid_supply()

  # Classic's price table: one whole number of US cents per key, key 1 first.
  @classic_prices_path Path.expand("classic_key_prices.txt", __DIR__)
  @external_resource @classic_prices_path
  @classic_prices @classic_prices_path
                  |> File.read!()
                  |> String.split("\n", trim: true)
                  |> Enum.map(&(String.to_integer(&1) * 10_000))
                  |> List.to_tuple()
  @classic_supply tuple_size(@classic_prices)

  @fallback_presets %{
    "fibonacci_syndicate" => :fibonacci,
    "fibonacci_cascade" => :fibonacci,
    "fleet_tech_classic" => :classic,
    "fleet_tech_accelerant" => :accelerant,
    "regents_club" => :regents_club,
    "trading_alpha" => :trading
  }

  @doc """
  Where a fleet stands after `total_minted` primary keys: `max_supply` (`nil`
  for uncapped Fibonacci fleets), `completed_levels`, and the next key's id and
  atomic USDC price (`nil` once sold out, for Regents Club, or for Personal Fleets).
  """
  def progress(fleet_id, total_minted) when is_integer(total_minted) and total_minted >= 0 do
    preset = preset(fleet_id)
    max_supply = preset_supply(preset)

    sold_out? =
      preset in [:regents_club, :personal] or (max_supply != nil and total_minted >= max_supply)

    %{
      total_minted: total_minted,
      max_supply: max_supply,
      completed_levels: completed_levels(preset, total_minted),
      next_token_id: if(sold_out?, do: nil, else: total_minted + 1),
      next_price: if(sold_out?, do: nil, else: next_price(preset, total_minted))
    }
  end

  @doc "What the fleet charges for `token_id` in atomic USDC, or `nil` for non-sold presets."
  def issue_price(fleet_id, token_id) when is_integer(token_id) and token_id >= 1 do
    preset = preset(fleet_id)
    supply = preset_supply(preset)

    if preset in [:regents_club, :personal] or (supply != nil and token_id > supply),
      do: nil,
      else: next_price(preset, token_id - 1)
  end

  @doc "A fleet's preset atom resolved from its DB-backed record."
  def preset(fleet_id) when is_binary(fleet_id) do
    case Fleets.get_fleet_record(fleet_id) do
      %{preset: preset} when is_atom(preset) and not is_nil(preset) -> preset
      %{kind: kind} when kind in [:personal, :trading, :influencer] -> kind
      _other -> fallback_preset(fleet_id)
    end
  end

  defp fallback_preset("pf_" <> _), do: :personal
  defp fallback_preset("inf_" <> _), do: :influencer
  defp fallback_preset(id), do: Map.get(@fallback_presets, id, :classic)

  @doc "How many Keys a fleet can ever have (`nil` for uncapped Fibonacci fleets)."
  def max_supply(fleet_id), do: fleet_id |> preset() |> preset_supply()

  @doc "Whether a fleet has no primary Key sale (Regents Club pass claims or Personal Fleets)."
  def given?(fleet_id), do: preset(fleet_id) in [:regents_club, :personal]

  @doc "Whether a fleet's keys come in Fibonacci levels."
  def levelled?(fleet_id), do: preset(fleet_id) == :fibonacci

  @doc "The Fibonacci level that owns a token id."
  def fibonacci_level_of(token_id) when is_integer(token_id) and token_id >= 1,
    do: level_ends() |> Enum.find_index(&(token_id <= &1)) |> Kernel.+(1)

  @doc "A Fibonacci level's price: 10 USDC at level 1, then ×1.2 per level, rounded up."
  def fibonacci_level_price(level) when is_integer(level) and level >= 1,
    do: step(@q_usdc, level - 1, 120)

  @doc "An Accelerant primary mint's price: 10 USDC for the first, then ×1.05 per mint."
  def accelerant_price(mint_index) when mint_index in 0..(@accelerant_max_keys - 1)//1,
    do: step(@q_usdc, mint_index, 105)

  @doc "A Trading Fleet mint's price: 256 Keys stepping cleanly across the Classic 10–100 USDC curve."
  def trading_price(mint_index) when mint_index in 0..(@trading_max_keys - 1)//1 do
    classic_idx = min(mint_index * 4, @classic_supply - 1)
    elem(@classic_prices, classic_idx)
  end

  defp next_price(:fibonacci, minted), do: fibonacci_level_price(fibonacci_level_of(minted + 1))
  defp next_price(:classic, minted), do: elem(@classic_prices, minted)
  defp next_price(:accelerant, minted), do: accelerant_price(minted)
  defp next_price(:trading, minted), do: trading_price(minted)
  defp next_price(:influencer, minted), do: InfluencerCurve.price_at(minted)

  defp preset_supply(:fibonacci), do: nil
  defp preset_supply(:classic), do: @classic_supply
  defp preset_supply(:accelerant), do: @accelerant_max_keys
  defp preset_supply(:regents_club), do: @club_supply
  defp preset_supply(:trading), do: @trading_max_keys
  defp preset_supply(:personal), do: @personal_supply
  defp preset_supply(:influencer), do: @influencer_max_keys

  defp completed_levels(:fibonacci, minted), do: fibonacci_level_of(minted + 1) - 1
  defp completed_levels(_preset, _minted), do: nil

  defp level_supplies,
    do:
      Stream.unfold({1, 2}, fn {previous, current} -> {current, {current, previous + current}} end)

  defp level_ends, do: Stream.scan(level_supplies(), &+/2)

  defp step(price, 0, _numerator), do: price

  defp step(price, steps, numerator),
    do: step(ceil_div(price * numerator, 100), steps - 1, numerator)

  defp ceil_div(a, b), do: div(a + b - 1, b)
end
