defmodule Regents.Autolaunch.LabAbi do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.Abi

  @swap_fee_settled "SwapFeeSettled(bytes32,address,address,uint256,uint256,uint256,bool)"
  @fees_deposited "FeesDeposited(uint256,address,address,address,uint256,uint256)"
  @claimed "Claimed(address,address,uint256)"
  @creator_vesting_released "CreatorVestingReleased(uint256,address,uint256)"
  @staker_lane_settled "StakerLaneSettled(bytes32,address,uint256)"
  @protocol_lane_settled "ProtocolLaneSettled(bytes32,uint256,uint256)"
  @regent_lane_settled "RegentLaneSettled(bytes32,uint256,uint256)"
  @bid_submitted "BidSubmitted(uint256,address,uint256,uint128)"
  @bid_placed "StockBidPlaced(address,address,uint256,uint256,uint128,uint256)"
  @rh_launch_params "((string,string,string,string,string),address)"
  @st_launch_params "(string,string,string,string,string,address)"
  @rh_created "StockLaunchCreated(uint256,address,address,address,address,uint64,uint64,uint128,uint128,uint128)"
  @st_created "StockLaunchCreated(uint256,address,address,address,address,uint64,uint64,uint256,uint256,uint256)"
  @st_graduated "StockLaunchGraduated(uint256,address,bytes32,uint160,uint256,uint128,uint128,uint256,uint128,uint256,uint256,uint256)"
  @splitter_created "MemestockSplitterCreated(uint256,address,address,address)"
  @rh_record "(address,address,address,address,uint64,uint64,uint64,uint64,uint8,bytes32,uint160,address,uint256,uint128,uint128,uint256,uint128,uint64,uint128,uint256)"
  @rh_v1_record "(address,address,address,address,uint64,uint64,uint64,uint64,uint128,uint256,uint8,bytes32,uint160,address,uint256,uint128,uint128,uint256)"
  @st_record "(address,address,address,address,address,uint64,uint64,uint64,uint64,uint8,bytes32,uint160,uint256,uint128,uint128,uint256,uint128,uint64,uint128,uint256)"
  @st_v1_record "(address,address,address,address,address,uint64,uint64,uint64,uint64,uint128,uint256,uint8,bytes32,uint160,uint256,uint128,uint128,uint256,uint256,uint128)"
  @rh_fields ~w(
    launcher new_token currency auction start_block end_block claim_block migration_block
    lifecycle pool_id final_sqrt_price_x96 splitter lp_token_id lp_currency_used lp_new_used
    new_only_token_id new_only_used vesting_start_block creator_released retired_new
  )a
  @rh_v1_fields ~w(
    launcher new_token currency auction start_block end_block claim_block migration_block
    required_stock_raised floor_price_q96 lifecycle pool_id final_sqrt_price_x96 splitter
    lp_token_id lp_currency_used lp_new_used retired_new
  )a
  @st_fields ~w(
    launcher new_token stock auction splitter start_block end_block claim_block migration_block
    lifecycle pool_id final_sqrt_price_x96 lp_token_id lp_stock_used lp_new_used
    new_only_token_id new_only_used vesting_start_block creator_released retired_new
  )a
  @st_v3_fields List.replace_at(@st_fields, 17, :vesting_start)
  @st_v1_fields ~w(
    launcher new_token stock auction splitter start_block end_block claim_block migration_block
    required_stock_raised floor_price_q96 lifecycle pool_id final_sqrt_price_x96 lp_token_id
    lp_stock_used lp_new_used retired_new stock_only_token_id stock_only_used
  )a

  @lifecycle %{0 => :none, 1 => :active, 2 => :graduated, 3 => :failed}
  @distribution_fields ~w(
    lifecycle start_block end_block claim_block migration_block reserve lp_regent_used
    lp_subject_used final_sqrt_price_x96 launch_id subject escrow treasury splitter receiver
    pool_id lp_token_id
  )a

  @required %{
    "factory" => [
      f:
        {"launch((string,string,string,string,string,address))", "nonpayable",
         ["uint256", "address", "address", "address"]},
      f: {"launchesPaused()", "view", ["bool"]},
      f: {"strategy()", "view", ["address"]},
      f: {"launches(uint256)", "view", ["(address,address,address,address,address)"]},
      f: {"launchIdOfSubject(address)", "view", ["uint256"]},
      e:
        {"LaunchCreated(uint256,address,address,address,address,address,uint64,uint64)",
         [true, true, true, false, false, false, false, false]}
    ],
    "strategy" => [
      f: {"factory()", "view", ["address"]},
      f: {"hook()", "view", ["address"]},
      f: {"lpLocker()", "view", ["address"]},
      f: {"START_DELAY_BLOCKS()", "view", ["uint64"]},
      f: {"AUCTION_DURATION_BLOCKS()", "view", ["uint64"]},
      f: {"CLAIM_DELAY_BLOCKS()", "view", ["uint64"]},
      f: {"MIGRATION_DELAY_BLOCKS()", "view", ["uint64"]},
      f: {"AUCTION_ALLOCATION()", "view", ["uint128"]},
      f: {"RESERVE_ALLOCATION()", "view", ["uint128"]},
      f: {"PENDING_ALLOCATION()", "view", ["uint256"]},
      f: {"POOL_FEE()", "view", ["uint24"]},
      f: {"POOL_TICK_SPACING()", "view", ["int24"]},
      f: {"FLOOR_PRICE_Q96()", "view", ["uint256"]},
      f: {"BID_TICK_SPACING_Q96()", "view", ["uint256"]},
      f: {"REQUIRED_REGENT_RAISED()", "view", ["uint128"]},
      f:
        {"distribution(address)", "view",
         [
           "(uint8,uint64,uint64,uint64,uint64,uint128,uint128,uint128,uint160,uint256,address,address,address,address,address,bytes32,uint256)"
         ]},
      f: {"migrate(address)", "nonpayable", []}
    ],
    "auction" => [
      f: {"submitBid(uint256,uint128,address,uint256,bytes)", "payable", ["uint256"]},
      f: {"exitBid(uint256)", "nonpayable", []},
      f: {"exitPartiallyFilledBid(uint256,uint64,uint64)", "nonpayable", []},
      f: {"claimTokens(uint256)", "nonpayable", []},
      f: {"bids(uint256)", "view", ["(uint64,uint24,uint64,uint256,address,uint256,uint256)"]},
      f: {"checkpoints(uint64)", "view", ["(uint256,uint256,uint256,uint24,uint64,uint64)"]},
      f: {"startBlock()", "view", ["uint64"]},
      f: {"endBlock()", "view", ["uint64"]},
      f: {"claimBlock()", "view", ["uint64"]},
      f: {"isGraduated()", "view", ["bool"]},
      f: {"clearingPrice()", "view", ["uint256"]},
      f: {"currency()", "view", ["address"]},
      f: {"floorPrice()", "view", ["uint256"]},
      f: {"tickSpacing()", "view", ["uint256"]},
      f: {"MAX_BID_PRICE()", "view", ["uint256"]},
      f: {"checkpoint()", "nonpayable", ["(uint256,uint256,uint256,uint24,uint64,uint64)"]},
      f: {"ticks(uint256)", "view", ["(uint256,uint256)"]},
      e: {"BidSubmitted(uint256,address,uint256,uint128)", [true, true, false, false]},
      e: {"BidExited(uint256,address,uint256,uint256)", [true, true, false, false]},
      e: {"TokensClaimed(uint256,address,uint256)", [true, true, false]}
    ],
    "permit2" => [
      f: {"approve(address,address,uint160,uint48)", "nonpayable", []},
      f: {"allowance(address,address,address)", "view", ["uint160", "uint48", "uint48"]}
    ],
    "hook" => [
      e: {@swap_fee_settled, [true, true, true, false, false, false, false]}
    ],
    "lp_locker" => [
      f: {"collect(uint256)", "nonpayable", ["uint256", "uint256"]},
      f: {"splitterOf(uint256)", "view", ["address"]},
      e: {@fees_deposited, [true, true, false, false, false, false]}
    ],
    "splitter" => [
      f: {"usdc()", "view", ["address"]},
      f: {"totalStaked()", "view", ["uint256"]},
      f: {"stakedOf(address)", "view", ["uint256"]},
      f: {"claimable(address,address)", "view", ["uint256"]},
      f: {"SKIM_BPS()", "view", ["uint256"]},
      f: {"stake(uint256)", "nonpayable", []},
      f: {"unstake(uint256)", "nonpayable", []},
      f: {"claimAll()", "nonpayable", []},
      e: {"Staked(address,uint256)", [true, false]},
      e: {"Unstaked(address,uint256)", [true, false]},
      e: {@claimed, [true, true, false]}
    ],
    "token" => [
      f: {"approve(address,uint256)", "nonpayable", ["bool"]},
      f: {"balanceOf(address)", "view", ["uint256"]},
      f: {"allowance(address,address)", "view", ["uint256"]},
      e: {"Approval(address,address,uint256)", [true, true, false]}
    ]
  }

  def lifecycle(n), do: Map.fetch(@lifecycle, n)
  def graduated?(n), do: lifecycle(n) == {:ok, :graduated}
  def distribution_words, do: length(@distribution_fields)
  def robinhood_record_words, do: length(@rh_fields)

  def sig(:rh_launch), do: "launch(#{@rh_launch_params})"
  def sig(:st_launch), do: "launch(#{@st_launch_params})"
  def sig(:rh_created), do: @rh_created
  def sig(:st_created), do: @st_created
  def sig(:bid_submitted), do: @bid_submitted
  def sig(:bid_placed), do: @bid_placed
  def sig(:staker_settled), do: @staker_lane_settled
  def sig(:vesting_released), do: @creator_vesting_released
  def sig(:fees_deposited), do: @fees_deposited
  def sig(:claimed), do: @claimed

  def memestock_shape(:robinhood, :v2), do: build_shape(:v2, @rh_fields, @protocol_lane_settled)

  def memestock_shape(:robinhood, :v1),
    do: build_shape(:v1, @rh_v1_fields, @protocol_lane_settled)

  def memestock_shape(:stocks, :v3),
    do: %{memestock_shape(:stocks, :v2) | record_fields: @st_v3_fields}

  def memestock_shape(:stocks, :v2), do: build_shape(:v2, @st_fields, @regent_lane_settled)
  def memestock_shape(:stocks, :v1), do: build_shape(:v1, @st_v1_fields, @regent_lane_settled)

  def validate_memestock(kind, abis), do: validate(abis, memestock_required(kind))

  def validate_memestock_v1(:robinhood, abis),
    do:
      validate(
        abis,
        memestock_v1_required(
          @rh_v1_record,
          "settleProtocolLane(bytes32,uint256,uint256)",
          @protocol_lane_settled,
          f: {"nextLaunchId()", "view", ["uint256"]},
          f: {"stockRecords(uint256)", "view", ["(uint256,uint128)"]}
        )
      )

  def validate_memestock_v1(:stocks, abis),
    do:
      validate(
        abis,
        memestock_v1_required(
          @st_v1_record,
          "settleRegentLane(bytes32,uint256,uint256)",
          @regent_lane_settled
        )
      )

  def validate_stocks_v2(abis),
    do: validate(abis, Map.take(memestock_required(:stocks), ~w(launchpad hook locker)))

  @stocks_auction_drop MapSet.new([
                         "exitBid(uint256)",
                         "exitPartiallyFilledBid(uint256,uint64,uint64)",
                         "claimTokens(uint256)",
                         "checkpoints(uint64)",
                         "BidExited(uint256,address,uint256,uint256)",
                         "TokensClaimed(uint256,address,uint256)"
                       ])

  defp memestock_required(:robinhood) do
    %{
      "stocks_launchpad" =>
        memestock_launchpad_required(@rh_launch_params, @rh_record,
          e: {@rh_created, [true, true, true, false, false, false, false, false, false, false]},
          e: {@creator_vesting_released, [true, true, false]},
          e: {@splitter_created, [true, true, true, false]}
        ),
      "stocks_hook" =>
        memestock_hook_required(
          "settleProtocolLane(bytes32,uint256,uint256)",
          @protocol_lane_settled
        ),
      "stocks_locker" => common_required(:stocks_locker),
      "splitter" => common_required(:stocks_splitter),
      "bid_adapter" => memestock_bid_adapter_required("bidWithUsdg", "usdg"),
      "stock_route" => [f: {"quoteExactIn(address,address,uint256)", "view", ["uint256"]}],
      "auction" => @required["auction"],
      "erc20" =>
        @required["token"] ++
          [f: {"decimals()", "view", ["uint8"]}, f: {"symbol()", "view", ["string"]}]
    }
  end

  defp memestock_required(:stocks) do
    %{
      "launchpad" =>
        memestock_launchpad_required(@st_launch_params, @st_record,
          e: {@st_created, [true, true, true, false, false, false, false, false, false, false]},
          e:
            {@st_graduated,
             [true, true, false, false, false, false, false, false, false, false, false, false]},
          e: {@splitter_created, [true, true, true, false]},
          e: {@creator_vesting_released, [true, true, false]}
        ),
      "bid_adapter" => memestock_bid_adapter_required("bidWithUsdc", "usdc"),
      "route" => [
        f: {"quoteExactIn(address,address,uint256)", "view", ["uint256"]},
        f: {"stock()", "view", ["address"]},
        f: {"usdc()", "view", ["address"]}
      ],
      "hook" =>
        memestock_hook_required(
          "settleRegentLane(bytes32,uint256,uint256)",
          @regent_lane_settled
        ),
      "locker" => common_required(:stocks_locker),
      "splitter" => common_required(:stocks_splitter),
      "auction" =>
        Enum.reject(@required["auction"], fn
          {_, {sig, _, _}} -> sig in @stocks_auction_drop
          {_, {sig, _}} -> sig in @stocks_auction_drop
        end),
      "erc20" =>
        @required["token"] ++
          [
            f: {"transfer(address,uint256)", "nonpayable", ["bool"]},
            f: {"decimals()", "view", ["uint8"]}
          ],
      "permit2" => @required["permit2"]
    }
  end

  defp common_required(:stocks_locker),
    do:
      @required["lp_locker"] ++
        [e: {"PositionLocked(uint256,bytes32,address)", [true, true, true]}]

  defp common_required(:stocks_splitter) do
    @required["splitter"]
    |> Enum.reject(&match?({:f, {"usdc()", _, _}}, &1))
    |> Kernel.++(
      f: {"memestock()", "view", ["address"]},
      f: {"stock()", "view", ["address"]},
      f: {"dollar()", "view", ["address"]},
      f: {"claim(address)", "nonpayable", []}
    )
  end

  defp memestock_launchpad_required(launch_params, record_sig, events) do
    [
      f: {"launch(#{launch_params})", "nonpayable", ["uint256", "address", "address"]},
      f: {"launches(uint256)", "view", [record_sig]},
      f: {"launchIdOfAuction(address)", "view", ["uint256"]},
      f: {"launchIdOfToken(address)", "view", ["uint256"]},
      f: {"nextLaunchId()", "view", ["uint256"]},
      f: {"migrate(uint256)", "nonpayable", []},
      f: {"launchesPaused()", "view", ["bool"]},
      f: {"stockAdmission(address)", "view", ["bool", "uint8", "address"]},
      f: {"creatorReleasable(uint256)", "view", ["uint256"]},
      f: {"releaseCreatorVesting(uint256)", "nonpayable", ["uint256"]},
      f: {"hook()", "view", ["address"]},
      f: {"locker()", "view", ["address"]},
      f: {"splitterImplementation()", "view", ["address"]}
    ] ++ events
  end

  defp memestock_bid_adapter_required(bid_fn, dollar_fn) do
    [
      f:
        {"#{bid_fn}(address,uint256,uint128,uint256,uint256,uint256)", "nonpayable",
         ["uint256", "uint128"]},
      f: {"#{dollar_fn}()", "view", ["address"]},
      f: {"launchpad()", "view", ["address"]},
      e: {@bid_placed, [true, true, true, false, false, false]}
    ]
  end

  defp memestock_v1_required(record_sig, settle_sig, settled_ev, extra \\ []) do
    %{
      "launchpad" =>
        [
          f: {"launches(uint256)", "view", [record_sig]},
          f: {"launchIdOfAuction(address)", "view", ["uint256"]},
          f: {"migrate(uint256)", "nonpayable", []},
          f: {"stockAdmission(address)", "view", ["bool", "uint8", "address"]}
        ] ++ extra,
      "hook" => memestock_hook_v1_required(settle_sig, settled_ev),
      "locker" => common_required(:stocks_locker)
    }
  end

  defp memestock_hook_required(settle_sig, settled_ev) do
    memestock_hook_base(settle_sig, settled_ev) ++
      [
        f: {"launchpad()", "view", ["address"]},
        f: {"accrued(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256", "uint256"]},
        f: {"settleCreatorLane(bytes32)", "nonpayable", ["uint256"]},
        e:
          {"HookFeeAccrued(bytes32,uint256,uint256,uint256,uint256)",
           [true, false, false, false, false]},
        e: {"CreatorLaneSettled(bytes32,address,uint256)", [true, true, false]}
      ]
  end

  defp memestock_hook_v1_required(settle_sig, settled_ev) do
    memestock_hook_base(settle_sig, settled_ev) ++
      [
        f: {"accrued(bytes32)", "view", ["uint256", "uint256"]},
        f: {"settled(bytes32)", "view", ["uint256", "uint256", "uint256"]},
        e: {"HookFeeAccrued(bytes32,uint256,uint256,uint256)", [true, false, false, false]}
      ]
  end

  defp memestock_hook_base(settle_sig, settled_ev) do
    [
      f: {"settleStakerLane(bytes32)", "nonpayable", ["uint256"]},
      f: {"executor()", "view", ["address"]},
      f: {settle_sig, "nonpayable", []},
      e: {settled_ev, [true, false, false]},
      e: {@staker_lane_settled, [true, true, false]}
    ]
  end

  defp build_shape(ver, fields, regent_ev) when ver in [:v1, :v2] do
    lanes = if ver == :v2, do: [:creator, :regent, :stakers], else: [:regent, :stakers]
    settled = %{regent: regent_ev, stakers: @staker_lane_settled}

    %{
      record_fields: fields,
      record_words: length(fields),
      lanes: lanes,
      fee_accrued:
        if(ver == :v2,
          do: "HookFeeAccrued(bytes32,uint256,uint256,uint256,uint256)",
          else: "HookFeeAccrued(bytes32,uint256,uint256,uint256)"
        ),
      lane_settled:
        if(ver == :v2,
          do: Map.put(settled, :creator, "CreatorLaneSettled(bytes32,address,uint256)"),
          else: settled
        )
    }
  end

  def record(%{record_fields: fields}, words) when length(words) == length(fields),
    do: fields |> Enum.zip(words) |> Map.new()

  def distribution(words) when length(words) == length(@distribution_fields),
    do: @distribution_fields |> Enum.zip(words) |> Map.new()

  def swap_fee_settled_signature, do: @swap_fee_settled
  def fees_deposited_signature, do: @fees_deposited

  def validate(abis, required \\ @required)

  def validate(abis, required) when is_map(abis) and is_map(required) do
    Enum.reduce_while(required, :ok, fn {contract, requirements}, :ok ->
      abi = Map.get(abis, contract, [])

      if Enum.all?(requirements, &requirement_declared?(abi, &1)),
        do: {:cont, :ok},
        else: {:halt, {:error, :missing_required_abi}}
    end)
  end

  def validate(_abis, _required), do: {:error, :invalid_abis}

  def validate_v2(abis),
    do: validate(abis, Map.take(@required, ~w(factory strategy hook lp_locker)))

  def encode(abi, signature, arguments) when is_list(arguments) do
    inputs = function!(abi, signature)["inputs"] || []

    if length(inputs) != length(arguments),
      do: raise(ArgumentError, "ABI argument count does not match #{signature}")

    selector(signature) <> encode_sequence(inputs, arguments)
  end

  def encode_values(inputs, values)
      when is_list(inputs) and is_list(values) and length(inputs) == length(values),
      do: "0x" <> encode_sequence(inputs, values)

  def selector(signature), do: String.slice(Abi.topic0(signature), 0, 10)
  def topic(signature), do: Abi.topic0(signature)

  def decode_words("0x" <> hex) when rem(byte_size(hex), 64) == 0 do
    case Base.decode16(hex, case: :mixed) do
      {:ok, bytes} -> {:ok, for(<<word::unsigned-256 <- bytes>>, do: word)}
      :error -> {:error, :invalid_chain_response}
    end
  end

  def decode_words(_value), do: {:error, :invalid_chain_response}

  def event_words(abi, signature, logs, emitter) do
    inputs = event!(abi, signature)["inputs"]
    indexed = Enum.count(inputs, & &1["indexed"])
    Abi.one_event(logs, topic(signature), emitter, indexed, length(inputs) - indexed)
  end

  defp requirement_declared?(abi, {:f, {signature, mutability, outputs}}) do
    Enum.any?(abi, fn entry ->
      entry["type"] == "function" and canonical_signature(entry) == signature and
        entry["stateMutability"] == mutability and
        Enum.map(entry["outputs"] || [], &canonical_type/1) == outputs
    end)
  end

  defp requirement_declared?(abi, {:e, {signature, indexed}}) do
    Enum.any?(abi, fn entry ->
      entry["type"] == "event" and canonical_signature(entry) == signature and
        entry["anonymous"] == false and
        Enum.map(entry["inputs"] || [], & &1["indexed"]) == indexed
    end)
  end

  defp function!(abi, signature) do
    Enum.find(abi, fn entry ->
      entry["type"] == "function" and canonical_signature(entry) == signature and
        entry["stateMutability"] in ["pure", "view", "nonpayable", "payable"] and
        is_list(entry["outputs"])
    end) || raise ArgumentError, "lab ABI is missing #{signature}"
  end

  defp event!(abi, signature) do
    Enum.find(abi, fn entry ->
      entry["type"] == "event" and canonical_signature(entry) == signature and
        Enum.all?(entry["inputs"] || [], &is_boolean(&1["indexed"]))
    end) || raise ArgumentError, "lab ABI is missing #{signature}"
  end

  defp canonical_signature(%{"type" => type, "name" => name, "inputs" => inputs})
       when type in ["function", "event"] and is_binary(name) and is_list(inputs),
       do: "#{name}(#{Enum.map_join(inputs, ",", &canonical_type/1)})"

  defp canonical_signature(_entry), do: nil

  defp canonical_type(%{"type" => "tuple", "components" => components}) when is_list(components),
    do: "(" <> Enum.map_join(components, ",", &canonical_type/1) <> ")"

  defp canonical_type(%{"type" => type}) when is_binary(type), do: type

  defp encode_sequence(inputs, values) do
    {types, prepared} =
      inputs
      |> Enum.zip(values)
      |> Enum.map(fn {spec, value} -> prepare_arg(spec, value) end)
      |> Enum.unzip()

    prepared |> ABI.TypeEncoder.encode(types) |> Base.encode16(case: :lower)
  end

  defp prepare_arg(%{"type" => "tuple", "components" => components}, value) do
    {types, items} =
      components
      |> Enum.zip(tuple_values!(components, value))
      |> Enum.map(fn {spec, item} -> prepare_arg(spec, item) end)
      |> Enum.unzip()

    {{:tuple, types}, List.to_tuple(items)}
  end

  defp prepare_arg(%{"type" => type} = spec, values) when is_list(values) do
    if not String.ends_with?(type, "[]"), do: raise(ArgumentError, "invalid array")
    element_spec = %{spec | "type" => String.replace_suffix(type, "[]", "")}
    element_type = abi_type(element_spec)
    {{:array, element_type}, Enum.map(values, &elem(prepare_arg(element_spec, &1), 1))}
  end

  defp prepare_arg(%{"type" => "address"}, value) do
    case Address.argument(value) do
      {:ok, bytes} -> {:address, bytes}
      :error -> raise ArgumentError, "invalid address"
    end
  end

  defp prepare_arg(%{"type" => "bool"}, value) when is_boolean(value), do: {:bool, value}
  defp prepare_arg(%{"type" => "string"}, value) when is_binary(value), do: {:string, value}

  defp prepare_arg(%{"type" => "bytes"}, "0x" <> hex) do
    case Base.decode16(hex, case: :mixed) do
      {:ok, bytes} -> {:bytes, bytes}
      :error -> raise ArgumentError, "invalid bytes"
    end
  end

  defp prepare_arg(%{"type" => "bytes" <> width}, "0x" <> hex) when width != "" do
    size = String.to_integer(width)

    with true <- size in 1..32 and byte_size(hex) == size * 2,
         {:ok, bytes} <- Base.decode16(hex, case: :mixed) do
      {{:bytes, size}, bytes}
    else
      _ -> raise ArgumentError, "fixed bytes are invalid"
    end
  end

  defp prepare_arg(%{"type" => "uint" <> width}, value) when is_integer(value) and value >= 0 do
    bits = if(width == "", do: 256, else: String.to_integer(width))

    if bits in 8..256//8 and value < Integer.pow(2, bits),
      do: {{:uint, bits}, value},
      else: raise(ArgumentError, "unsigned integer is out of range")
  end

  defp prepare_arg(%{"type" => "int" <> width}, value) when is_integer(value) do
    bits = if(width == "", do: 256, else: String.to_integer(width))
    bound = Integer.pow(2, bits - 1)

    if bits in 8..256//8 and value >= -bound and value < bound,
      do: {{:int, bits}, value},
      else: raise(ArgumentError, "signed integer is out of range")
  end

  defp prepare_arg(spec, _value),
    do: raise(ArgumentError, "unsupported lab ABI input #{inspect(spec["type"])}")

  defp abi_type(%{"type" => "tuple", "components" => components}),
    do: {:tuple, Enum.map(components, &abi_type/1)}

  defp abi_type(%{"type" => type} = spec) do
    if String.ends_with?(type, "[]") do
      {:array, abi_type(%{spec | "type" => String.replace_suffix(type, "[]", "")})}
    else
      ABI.FunctionSelector.decode("f(#{type})").types |> List.first()
    end
  end

  defp tuple_values!(components, values)
       when is_list(values) and length(components) == length(values),
       do: values

  defp tuple_values!(components, values) when is_map(values),
    do: Enum.map(components, &tuple_value(values, &1["name"]))

  defp tuple_values!(_components, _values), do: raise(ArgumentError, "invalid tuple")

  defp tuple_value(values, name) do
    Map.get_lazy(values, name, fn ->
      Enum.find_value(values, &named_tuple_value(&1, name))
    end)
  end

  defp named_tuple_value({k, v}, name), do: if(to_string(k) == name, do: v)
end
