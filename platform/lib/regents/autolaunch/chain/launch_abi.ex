defmodule Regents.Autolaunch.Chain.LaunchAbi do
  @moduledoc false

  alias Regents.Autolaunch.Chain.Abi

  @factory_abi_path Application.app_dir(
                      :regents,
                      "priv/autolaunch/abi/regents-autolaunch-factory-v3.json"
                    )
  @strategy_abi_path Application.app_dir(
                       :regents,
                       "priv/autolaunch/abi/regent-lbp-strategy-v3.json"
                     )
  @external_resource @factory_abi_path
  @external_resource @strategy_abi_path

  @factory_events %{
    launch_created:
      {"LaunchCreated(uint256,address,address,address,address,address,uint64,uint64)",
       "0x98bf615dd919b6d317dc5bb1beac4c0f8b834256c7076d92cabb8a7e32136ce8"}
  }
  @strategy_functions %{
    factory: {"factory()", "0xc45a0155"},
    hook: {"hook()", "0x7f5a7c7b"},
    lp_locker: {"lpLocker()", "0x03fc2013"},
    start_delay_blocks: {"START_DELAY_BLOCKS()", "0x48bd92bb"},
    auction_duration_blocks: {"AUCTION_DURATION_BLOCKS()", "0x56586874"},
    claim_delay_blocks: {"CLAIM_DELAY_BLOCKS()", "0x4a9923ac"},
    migration_delay_blocks: {"MIGRATION_DELAY_BLOCKS()", "0xbfd822e1"},
    auction_allocation: {"AUCTION_ALLOCATION()", "0x80ff9c38"},
    reserve_allocation: {"RESERVE_ALLOCATION()", "0x7b5c7f03"},
    pending_allocation: {"PENDING_ALLOCATION()", "0xebd6c243"},
    pool_fee: {"POOL_FEE()", "0xdd1b9c4a"},
    pool_tick_spacing: {"POOL_TICK_SPACING()", "0x7381527f"},
    floor_price_q96: {"FLOOR_PRICE_Q96()", "0x14ec99b0"},
    bid_tick_q96: {"BID_TICK_SPACING_Q96()", "0xf54c506c"},
    required_regent_raised: {"REQUIRED_REGENT_RAISED()", "0xcfc7e1db"}
  }
  @terms [
    :start_delay_blocks,
    :auction_duration_blocks,
    :claim_delay_blocks,
    :migration_delay_blocks,
    :auction_allocation,
    :reserve_allocation,
    :pending_allocation,
    :floor_price_q96,
    :bid_tick_q96,
    :required_regent_raised,
    :pool_fee,
    :pool_tick_spacing
  ]
  @entries Map.merge(@factory_events, @strategy_functions)

  Enum.sort(@terms) ==
    Enum.sort(Map.keys(@strategy_functions) -- [:factory, :hook, :lp_locker]) ||
    raise "the launch terms drifted from the declared strategy reads"

  @after_compile __MODULE__
  @doc false
  # sobelow_skip ["Traversal.FileModule"]
  def __after_compile__(_env, _bytecode) do
    factory = @factory_abi_path |> File.read!() |> Jason.decode!()
    strategy = @strategy_abi_path |> File.read!() |> Jason.decode!()

    for {_, {sig, _}} <- @factory_events, do: Abi.declared!(factory, "event", sig)
    for {_, {sig, _}} <- @strategy_functions, do: Abi.declared!(strategy, "function", sig)
  end

  def selector(id), do: @entries |> Map.fetch!(id) |> elem(1)
  def terms, do: @terms
  def term_signature(id), do: @strategy_functions |> Map.fetch!(id) |> elem(0)

  def launch_created(logs, factory) do
    with {:ok, {[launch_id, launcher_w, subject_w], [auction_w, escrow_w, treasury_w, s, e]}}
         when launch_id > 0 <- Abi.one_event(logs, selector(:launch_created), factory, 3, 5),
         {:ok, launcher} <- Abi.word_address(launcher_w),
         {:ok, subject} <- Abi.word_address(subject_w),
         {:ok, auction} <- Abi.word_address(auction_w),
         {:ok, escrow} <- Abi.word_address(escrow_w),
         {:ok, treasury} <- Abi.word_address(treasury_w) do
      {:ok,
       %{
         launch_id: launch_id,
         launcher: launcher,
         subject: subject,
         auction: auction,
         escrow: escrow,
         treasury: treasury,
         start_block: s,
         end_block: e
       }}
    else
      _contradiction -> :error
    end
  end
end
