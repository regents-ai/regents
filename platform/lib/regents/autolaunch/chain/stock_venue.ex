defmodule Regents.Autolaunch.Chain.StockVenue do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, CcaLists, CcaSettlement, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}

  @new_decimals 18

  def stock_admission([admitted, decimals, route], strict?)
      when admitted in [0, 1] and decimals in 0..255 do
    case {admitted, Abi.word_address(route), route, strict?} do
      {1, {:ok, addr}, _, _} -> {:ok, %{admitted: true, decimals: decimals, route: addr}}
      {0, {:ok, addr}, _, _} -> {:ok, %{admitted: false, decimals: decimals, route: addr}}
      {0, :error, 0, _} -> {:ok, %{admitted: false, decimals: decimals, route: nil}}
      {1, :error, 0, false} -> {:ok, %{admitted: true, decimals: decimals, route: nil}}
      _ -> :error
    end
  end

  def stock_admission([admitted, decimals, route], false) do
    case {Abi.word_address(route), route} do
      {{:ok, addr}, _} -> {:ok, %{admitted: admitted != 0, decimals: decimals, route: addr}}
      {:error, 0} -> {:ok, %{admitted: admitted != 0, decimals: decimals, route: nil}}
      _ -> :error
    end
  end

  def stock_admission(_words, _strict?), do: :error

  def launch_snapshot(%{
        lab: lab,
        launchpad_key: lp_key,
        hook_key: hook_key,
        stock: stock,
        strict?: strict?
      }) do
    with {:ok, config} <- lab.current(),
         opts = lab.rpc_opts(config),
         launchpad = lab.address!(config, lp_key),
         abi = lab.abi!(config, lp_key),
         {:ok, block} <- Rpc.latest_block(opts),
         :ok <- LabRpc.ensure_contract(launchpad, block, opts),
         {:ok, paused} <-
           Rpc.call_bool(launchpad, LabAbi.encode(abi, "launchesPaused()", []), block, opts),
         {:ok, words} <-
           Rpc.call_words(
             launchpad,
             LabAbi.encode(abi, "stockAdmission(address)", [stock]),
             block,
             3,
             opts
           ),
         {:ok, admission} <- stock_admission(words, strict?) do
      {:ok,
       %{
         launchpad: launchpad,
         hook: lab.address!(config, hook_key),
         paused: paused,
         block: block,
         admission: admission
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  def verify_launch(_spec, :pending, _signer, _facts, _config), do: {:ok, %{outcome: :pending}}
  def verify_launch(_spec, :reverted, _signer, _facts, _config), do: {:ok, %{outcome: :reverted}}

  def verify_launch(spec, {:success, logs}, signer, facts, config) do
    launchpad = spec.lab.address!(config, spec.launchpad_key)
    abi = spec.lab.abi!(config, spec.launchpad_key)
    opts = spec.lab.rpc_opts(config)
    shape = spec.shape.(config)

    with {:ok, block} <- LabRpc.block_from_logs(logs),
         {:ok, event} <- launch_created(logs, abi, spec.event_sig, launchpad),
         true <- Address.equal?(event.launcher, signer),
         true <- Address.equal?(event.stock, facts["stock"]),
         {:ok, words} <-
           Rpc.call_words(
             launchpad,
             LabAbi.encode(abi, "launches(uint256)", [event.launch_id]),
             block,
             shape.record_words,
             opts
           ),
         true <- record_matches?(spec.record.(shape, words), event, spec.stock_field),
         {:ok, launch_id} <-
           Rpc.call_uint(
             launchpad,
             LabAbi.encode(abi, "launchIdOfAuction(address)", [event.auction]),
             block,
             opts
           ),
         true <- launch_id == event.launch_id do
      {:ok,
       %{
         outcome: :confirmed,
         result: %{
           "launch_id" => Integer.to_string(event.launch_id),
           "new_token" => event.new_token,
           "auction" => event.auction,
           "stock" => event.stock,
           "start_block" => Integer.to_string(event.start_block),
           "end_block" => Integer.to_string(event.end_block),
           "auction_inventory" => Integer.to_string(event.auction_inventory),
           "migration_reserve" => Integer.to_string(event.migration_reserve),
           "creator_vesting" => Integer.to_string(event.creator_vesting),
           "local_block_hash" => block.hash
         }
       }}
    else
      false -> {:ok, %{outcome: :unverified}}
      :error -> {:ok, %{outcome: :unverified}}
      {:error, reason} -> {:error, reason}
    end
  end

  def launch_created(logs, abi, signature, launchpad) do
    with {:ok, {[launch_id, launcher_w, new_token_w], data}} <-
           LabAbi.event_words(abi, signature, logs, launchpad),
         [stock_w, auction_w, start_block, end_block, inventory, reserve, vesting] <- data,
         {:ok, launcher} <- Abi.word_address(launcher_w),
         {:ok, new_token} <- Abi.word_address(new_token_w),
         {:ok, stock} <- Abi.word_address(stock_w),
         {:ok, auction} <- Abi.word_address(auction_w) do
      {:ok,
       %{
         launch_id: launch_id,
         launcher: launcher,
         new_token: new_token,
         stock: stock,
         auction: auction,
         start_block: start_block,
         end_block: end_block,
         auction_inventory: inventory,
         migration_reserve: reserve,
         creator_vesting: vesting
       }}
    else
      _ -> :error
    end
  end

  defp record_matches?(record, event, stock_field) do
    pairs = [
      {:launcher, :launcher},
      {:new_token, :new_token},
      {:auction, :auction},
      {stock_field, :stock}
    ]

    Enum.all?(pairs, fn {field, key} ->
      case Abi.word_address(Map.fetch!(record, field)) do
        {:ok, addr} -> Address.equal?(addr, Map.fetch!(event, key))
        :error -> false
      end
    end) and record.start_block == event.start_block and record.end_block == event.end_block
  end

  def tick_predecessor(auction_abi, auction, max_price, block, opts) do
    read_next = fn price ->
      with {:ok, [next, _demand]} <-
             Rpc.call_words(
               auction,
               LabAbi.encode(auction_abi, "ticks(uint256)", [price]),
               block,
               2,
               opts
             ),
           do: {:ok, next}
    end

    with {:ok, floor} <-
           Rpc.call_uint(auction, LabAbi.encode(auction_abi, "floorPrice()", []), block, opts),
         {:ok, next_active} <-
           Rpc.call_uint(auction, LabAbi.selector("nextActiveTickPrice()"), block, opts),
         do: CcaLists.tick_hint(read_next, floor, next_active, max_price)
  end

  def eligible_settlement_steps(snapshot, failed_returned_error? \\ false) do
    case snapshot do
      %{
        graduated?: false,
        exit: {:refused, :already_exited},
        bid: %{exited_block: exited_block, tokens_filled: 0}
      }
      when failed_returned_error? and exited_block > 0 ->
        {:error, :failed_bid_returned}

      %{exit: {:refused, :already_exited}, claim: %{} = claim} ->
        {:ok, [claim_step(claim)]}

      %{exit: {:refused, :price_not_recorded}} ->
        {:ok, [%{name: "record", data: LabAbi.selector("checkpoint()")}]}

      %{exit: %{} = exit, claim: %{} = claim} ->
        {:ok, [exit_step(exit), claim_step(claim)]}

      %{exit: %{} = exit, claim: {:refused, _}} ->
        {:ok, [exit_step(exit)]}

      %{exit: {:refused, :already_exited}, claim: {:refused, reason}} ->
        {:error, reason}

      %{exit: {:refused, reason}} ->
        {:error, reason}
    end
  end

  defp exit_step(exit),
    do: %{
      name: "exit",
      data: exit.data,
      tokens_filled: exit.tokens_filled,
      currency_refunded: exit.currency_refunded
    }

  defp claim_step(claim),
    do: %{name: "claim", data: claim.data, tokens_claimed: claim.tokens_claimed}

  def settlement_result(lab, auction_addr, bid_id, owner, "exit", logs, decimals, refund_keys) do
    with {:ok, config} <- lab.current(),
         {:ok, exit} <-
           CcaSettlement.exited(lab.abi!(config, :auction), logs, auction_addr, bid_id, owner) do
      Map.merge(
        %{"tokens_filled_units" => Rpc.format_units(exit.tokens_filled, @new_decimals)},
        refund_keys.(exit, decimals)
      )
    else
      _ -> nil
    end
  end

  def settlement_result(lab, auction_addr, bid_id, owner, "claim", logs, _decimals, claim_keys) do
    with {:ok, config} <- lab.current(),
         {:ok, claim} <-
           CcaSettlement.claimed(lab.abi!(config, :auction), logs, auction_addr, bid_id, owner) do
      claim_keys.(claim, @new_decimals)
    else
      _ -> nil
    end
  end

  def settlement_result(_lab, _addr, _bid_id, _owner, _step, _logs, _decimals, _keys), do: nil

  def decode_bid_words([_start, _mps, exited_block, max_price, owner_w, amount_q96, filled]) do
    case Abi.word_address(owner_w) do
      {:ok, owner} ->
        {:ok,
         %{
           owner: owner,
           exited_block: exited_block,
           exited: exited_block != 0,
           max_price_q96: max_price,
           amount: Bitwise.bsr(amount_q96, 96),
           tokens_filled: filled
         }}

      :error ->
        {:error, :invalid_chain_response}
    end
  end

  def decode_bid_words(_), do: {:error, :invalid_chain_response}
end
