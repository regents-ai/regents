defmodule Regents.Keyfleet.Treasury do
  @moduledoc """
  A fleet's money as its contracts report it: every money event of its fleet
  contract, treasury and reward ledger and of the REGENT buyer for it, the latest reading of its balances,
  and the symbol and decimals of each token they name. Recorded from the
  fleet's contracts by the chain reader and by nothing else. The chain is the
  authority; these records only mirror it.
  """
  use Ash.Domain

  require Ash.Query

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Treasury.Event

  @latest 20
  # How the contracts name ETH wherever they name an asset.
  @native "0x0000000000000000000000000000000000000000"
  # The fleet's USDC, which its contract refuses to be deployed with unless
  # it has six decimals.
  @usdc_decimals 6
  @regent_decimals 18
  # What the history shows: money into the treasury, out of it, shared with
  # the keys by the daily split, and REGENT bought with USDC from Key sales.
  @history_kinds [
    :forwarded,
    :protocol_share_sent,
    :paid,
    :advanced,
    :split_allocated,
    :regent_bought
  ]
  # How long each step anyone may send can wait before it is late, in seconds.
  @late_after %{split: 6 * 3600, send_share: 24 * 3600, convert: 3 * 3600}
  # The least ETH the treasury splits from, as the treasury fixes it.
  @eth_floor 50_000_000_000_000_000
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Treasury.Reading)

    register_resource(Regents.Keyfleet.Treasury.AssetDetails)

    register_resource(Regents.Keyfleet.Treasury.Event)
  end

  @doc "How the fleet's contracts name ETH."
  def native, do: @native

  @doc """
  Every money event recorded from blocks `from..to` of the fleet, and from the
  `transactions` named wherever they were recorded, so a reading of those
  blocks can be checked against the record.
  """
  def recorded_in_blocks!(fleet_id, from, to, transactions \\ []),
    do:
      events_recorded_in_blocks!(fleet_id, from, to, %{transactions: transactions},
        actor: %System{}
      )

  @doc """
  The assets the fleet's deployment names, and so knows by address: ETH, its
  USDC and REGENT, with their symbols and decimals.
  """
  def known_assets(fleet),
    do: %{
      @native => {"ETH", 18},
      fleet.usdc_address => {"USDC", @usdc_decimals},
      fleet.regent_address => {"REGENT", @regent_decimals}
    }

  @doc """
  What an amount of the fleet's assets is shown with: `%{known: addresses,
  details: %{asset => {symbol, decimals}}}`, the assets the deployment names
  (`known_assets/1`) and each asset's symbol and decimals: those of the known
  ones, and every other token's as it reported them, either nil when the
  token has not said.
  """
  def assets(fleet) do
    known = known_assets(fleet)

    details =
      fleet.id
      |> asset_details!()
      |> Map.new(&{&1.asset, {&1.symbol, &1.decimals}})
      |> Map.merge(known)

    %{known: Map.keys(known), details: details}
  end

  @doc """
  The assets the treasury holds and splits, in the order the latest reading
  lists them, or just ETH, REGENT and USDC before the first reading. Each is
  `%{address: address, symbol: symbol, decimals: decimals, usdc?: usdc?,
  known?: known?}`, symbol and decimals nil when the token has not said,
  `usdc?` true only for the fleet's own USDC and `known?` only for the assets
  the deployment names, so a token calling itself USDC or REGENT is never
  taken for it.
  """
  def payable_assets(fleet) do
    %{known: known, details: details} = assets(fleet)

    listed =
      case get_reading!(fleet.id) do
        nil -> [@native, fleet.regent_address, fleet.usdc_address]
        reading -> Enum.map(reading.assets, & &1.asset)
      end

    Enum.map(listed, fn asset ->
      {symbol, decimals} = Map.get(details, asset, {nil, nil})

      %{
        address: asset,
        symbol: symbol,
        decimals: decimals,
        usdc?: asset == fleet.usdc_address,
        known?: asset in known
      }
    end)
  end

  @doc """
  The fleet's latest #{@latest} money events in and out of its treasury and
  of its daily split, newest first, and whether earlier ones were recorded.
  """
  def latest(fleet_id) do
    {shown, earlier} =
      fleet_id
      |> latest_events!(@history_kinds, @latest + 1)
      |> Enum.split(@latest)

    %{shown: shown, earlier?: earlier != []}
  end

  @doc """
  The fleet's money steps anyone may send that have waited too long at its
  latest reading, by the chain's clock then (`late/2` of `waiting_since/3`),
  and none before the first reading.
  """
  def late_steps(fleet) do
    case get_reading!(fleet.id) do
      nil ->
        []

      reading ->
        reading
        |> waiting_since(assets(fleet).details, last_piece_turned_at(fleet.id))
        |> late(reading.block_time)
    end
  end

  @doc """
  When each money step anyone may send started waiting at `reading`, by the
  token `details` of `assets/1` and when the fleet's last piece of USDC turned
  into REGENT (`turned_at`, nil when none has), nil for a step with nothing
  waiting:

    * `split`, the Daily Treasury Slice to Keys: since it opened
      (`next_run_at`, at or before the reading), while the treasury holds at
      least what it splits from of some asset (0.05 ETH, or 100 of a token
      that has said its decimals), below which a release shares nothing;
    * `send_share`: since the protocol share was first read owed to REGENT
      staking;
    * `convert`, USDC from Key sales: since it was first read waiting or a
      piece of it last turned into REGENT, whichever is later.
  """
  def waiting_since(reading, details, turned_at) do
    %{
      split: if(open?(reading) and splits_any?(reading, details), do: reading.next_run_at),
      send_share: reading.protocol_share_owed_since,
      convert: converting_since(reading.conversion_waiting_since, turned_at)
    }
  end

  @doc """
  The steps of `waiting` (`waiting_since/3`) that have waited too long by
  `now`, oldest first, each as `%{step: step, since: since}`: `split` more
  than 6 hours, `send_share` more than 24 and `convert` more than 3.
  """
  def late(waiting, now) do
    waiting
    |> Enum.filter(fn {step, since} ->
      since != nil and DateTime.diff(now, since) > Map.fetch!(@late_after, step)
    end)
    |> Enum.sort_by(&elem(&1, 1), DateTime)
    |> Enum.map(fn {step, since} -> %{step: step, since: since} end)
  end

  @doc """
  When the fleet's latest piece of USDC from Key sales turned into REGENT was
  recorded, or nil when none has.
  """
  def last_piece_turned_at(fleet_id) do
    case latest_events!(fleet_id, [:regent_bought], 1) do
      [bought] -> bought.observed_at
      [] -> nil
    end
  end

  defp converting_since(nil, _turned_at), do: nil
  defp converting_since(waiting_since, nil), do: waiting_since

  defp converting_since(waiting_since, turned_at),
    do: Enum.max([waiting_since, turned_at], DateTime)

  defp open?(%{next_run_at: nil}), do: false
  defp open?(reading), do: not DateTime.after?(reading.next_run_at, reading.block_time)

  defp splits_any?(reading, details) do
    Enum.any?(reading.assets, fn %{asset: asset, held: held} ->
      floor = split_floor(asset, details)
      floor != nil and held >= floor
    end)
  end

  # A token that has not said its decimals has no floor known here.
  defp split_floor(@native, _details), do: @eth_floor

  defp split_floor(asset, details) do
    case details[asset] do
      {_symbol, decimals} when is_integer(decimals) -> 100 * 10 ** decimals
      _unknown -> nil
    end
  end

  @doc """
  Each advance an approved proposal made that has not all come back, oldest
  first, as `%{advance_id: id, operator: address, asset: address, amount:
  amount, outstanding: amount, purpose_hash: hash}`.
  """
  def open_advances(fleet_id) do
    events =
      Event
      |> Ash.Query.filter(fleet_id == ^fleet_id and kind in [:advanced, :advance_returned])
      |> Ash.Query.sort(record_seq: :asc)
      |> Ash.read!()

    events
    |> Enum.reduce(%{}, fn
      %{kind: :advanced} = advance, open ->
        Map.put(open, advance.advance_id, %{
          advance_id: advance.advance_id,
          operator: advance.account,
          asset: advance.asset,
          amount: advance.amount,
          outstanding: advance.amount,
          purpose_hash: advance.purpose_hash,
          record_seq: advance.record_seq
        })

      %{kind: :advance_returned} = returned, open ->
        Map.update!(open, returned.advance_id, &%{&1 | outstanding: returned.outstanding})
    end)
    |> Map.values()
    |> Enum.reject(&Decimal.eq?(&1.outstanding, 0))
    |> Enum.sort_by(& &1.record_seq)
    |> Enum.map(&Map.delete(&1, :record_seq))
  end

  delegate_interface(Regents.Keyfleet.Treasury.Reading, [
    {:can_get_reading, 2},
    {:can_get_reading, 3},
    {:can_get_reading, 4},
    {:can_get_reading?, 2},
    {:can_get_reading?, 3},
    {:can_get_reading?, 4},
    {:can_record_reading, 1},
    {:can_record_reading, 2},
    {:can_record_reading, 3},
    {:can_record_reading?, 1},
    {:can_record_reading?, 2},
    {:can_record_reading?, 3},
    {:changeset_to_record_reading, 0},
    {:changeset_to_record_reading, 1},
    {:changeset_to_record_reading, 2},
    {:get_reading, 1},
    {:get_reading, 2},
    {:get_reading, 3},
    {:get_reading!, 1},
    {:get_reading!, 2},
    {:get_reading!, 3},
    {:query_to_get_reading, 1},
    {:query_to_get_reading, 2},
    {:query_to_get_reading, 3},
    {:record_reading, 0},
    {:record_reading, 1},
    {:record_reading, 2},
    {:record_reading!, 0},
    {:record_reading!, 1},
    {:record_reading!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Treasury.AssetDetails, [
    {:asset_details, 1},
    {:asset_details, 2},
    {:asset_details, 3},
    {:asset_details!, 1},
    {:asset_details!, 2},
    {:asset_details!, 3},
    {:can_asset_details, 2},
    {:can_asset_details, 3},
    {:can_asset_details, 4},
    {:can_asset_details?, 2},
    {:can_asset_details?, 3},
    {:can_asset_details?, 4},
    {:can_record_asset_details, 1},
    {:can_record_asset_details, 2},
    {:can_record_asset_details, 3},
    {:can_record_asset_details?, 1},
    {:can_record_asset_details?, 2},
    {:can_record_asset_details?, 3},
    {:changeset_to_record_asset_details, 0},
    {:changeset_to_record_asset_details, 1},
    {:changeset_to_record_asset_details, 2},
    {:query_to_asset_details, 1},
    {:query_to_asset_details, 2},
    {:query_to_asset_details, 3},
    {:record_asset_details, 0},
    {:record_asset_details, 1},
    {:record_asset_details, 2},
    {:record_asset_details!, 0},
    {:record_asset_details!, 1},
    {:record_asset_details!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Treasury.Event, [
    {:can_events_recorded_before, 5},
    {:can_events_recorded_before, 6},
    {:can_events_recorded_before, 7},
    {:can_events_recorded_before?, 5},
    {:can_events_recorded_before?, 6},
    {:can_events_recorded_before?, 7},
    {:can_events_recorded_in_blocks, 4},
    {:can_events_recorded_in_blocks, 5},
    {:can_events_recorded_in_blocks, 6},
    {:can_events_recorded_in_blocks?, 4},
    {:can_events_recorded_in_blocks?, 5},
    {:can_events_recorded_in_blocks?, 6},
    {:can_latest_events, 4},
    {:can_latest_events, 5},
    {:can_latest_events, 6},
    {:can_latest_events?, 4},
    {:can_latest_events?, 5},
    {:can_latest_events?, 6},
    {:can_record_event, 1},
    {:can_record_event, 2},
    {:can_record_event, 3},
    {:can_record_event?, 1},
    {:can_record_event?, 2},
    {:can_record_event?, 3},
    {:changeset_to_record_event, 0},
    {:changeset_to_record_event, 1},
    {:changeset_to_record_event, 2},
    {:events_recorded_before, 4},
    {:events_recorded_before, 5},
    {:events_recorded_before, 6},
    {:events_recorded_before!, 4},
    {:events_recorded_before!, 5},
    {:events_recorded_before!, 6},
    {:events_recorded_in_blocks, 3},
    {:events_recorded_in_blocks, 4},
    {:events_recorded_in_blocks, 5},
    {:events_recorded_in_blocks!, 3},
    {:events_recorded_in_blocks!, 4},
    {:events_recorded_in_blocks!, 5},
    {:latest_events, 3},
    {:latest_events, 4},
    {:latest_events, 5},
    {:latest_events!, 3},
    {:latest_events!, 4},
    {:latest_events!, 5},
    {:query_to_events_recorded_before, 4},
    {:query_to_events_recorded_before, 5},
    {:query_to_events_recorded_before, 6},
    {:query_to_events_recorded_in_blocks, 3},
    {:query_to_events_recorded_in_blocks, 4},
    {:query_to_events_recorded_in_blocks, 5},
    {:query_to_latest_events, 3},
    {:query_to_latest_events, 4},
    {:query_to_latest_events, 5},
    {:record_event, 0},
    {:record_event, 1},
    {:record_event, 2},
    {:record_event!, 0},
    {:record_event!, 1},
    {:record_event!, 2}
  ])
end
