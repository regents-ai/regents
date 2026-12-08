defmodule Regents.Keyfleet.Influencer do
  @moduledoc """
  Base mainnet (`8453`) contract bindings, deterministic `CREATE2` factory
  deployment configuration, on-chain verification, and live key-holder access
  reads for Keyfleet v2 Influencer Fleets (`KeyfleetInfluencerFactory.sol` &
  `KeyfleetInfluencer.sol`).

  Every Influencer Fleet registered in `keyfleet_app.fleets` MUST pass
  `verify_deployed_fleet/2`, which checks on Base RPC that:

    1. `BASE_INFLUENCER_FACTORY.isInfluencerFleet(fleet_address)` is `true`
    2. `fleet.FACTORY()` matches `BASE_INFLUENCER_FACTORY`
    3. `fleet.INFLUENCER_ID()`, `creator()`, `BASE_PRICE()`, `QUAD_SLOPE()`,
       `paidSupply()`, `profile()`, and `personalFleetSlug()` all decode cleanly
       within immutable contract bounds.

  This guarantees no client can register an arbitrary or spoofed contract
  address.
  """

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.Chain.JsonRpc
  alias Regents.Keyfleet.{Fleets, InfluencerCurve}
  alias Regents.Keyfleet.Fleets.Fleet

  @artifact_path Application.app_dir(:regents, "priv/keyfleet/base.influencer-v2.json")
  @external_resource @artifact_path
  @artifact @artifact_path |> File.read!() |> Jason.decode!()

  @base_chain_id @artifact["chainId"]
  @base_usdc String.downcase(@artifact["usdc"])
  @base_usdc_checksum @artifact["usdc"]
  @base_regent_staking String.downcase(@artifact["regentStaking"])
  @base_regent_staking_checksum @artifact["regentStaking"]
  @create2_deployer String.downcase(@artifact["create2Deployer"])
  @create2_deployer_checksum @artifact["create2Deployer"]
  @influencer_factory_salt String.downcase(@artifact["salt"])
  @init_code_hash String.downcase(@artifact["initCodeHash"])
  @base_influencer_factory String.downcase(@artifact["predictedFactory"])
  @base_influencer_factory_checksum @artifact["predictedFactory"]
  @create2_calldata @artifact["create2Calldata"]

  @zero_address "0x0000000000000000000000000000000000000000"
  @address_regex ~r/\A0x[0-9a-f]{40}\z/

  # Verified 4-byte Solidity function selectors (matching KeyfleetInfluencerFactory & KeyfleetInfluencer).
  @sel_is_influencer_fleet "0x6c2e5da5"
  @sel_factory "0x2dd31000"
  @sel_influencer_id "0x459570db"
  @sel_creator "0x02d05d3f"
  @sel_base_price "0xf86325ed"
  @sel_quad_slope "0x67396c84"
  @sel_paid_supply "0x631525c3"
  @sel_spot_price "0x398482d8"
  @sel_curve_reserve "0xbefdcf9b"
  @sel_stakers_fee_owed "0x08032184"
  @sel_profile "0xab60636c"
  @sel_personal_fleet_slug "0x839c0c1c"
  @sel_keys_of "0x0e959b29"
  @sel_paid_keys_of "0x3c88a431"
  @sel_pending_rewards "0x31d7a262"

  # Verified 4-byte write selectors for non-custodial unsigned Base (8453) tx preparation.
  @sel_create_influencer_fleet "0x2d98193c"
  @sel_erc20_approve "0x095ea7b3"
  @sel_buy_keys "0xe7c0a53b"
  @sel_sell_keys "0xdfc22077"
  @sel_claim_rewards "0xef5cfb8c"
  @sel_flush_staker_fees "0x6811406e"

  @default_tx_deadline_seconds 1_200
  @max_uint256 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF

  @cache_table :regents_influencer_keys_cache
  @keys_cache_ttl_ms 30_000
  @factory_code_cache_ttl_ms 60_000

  @type verified_fleet :: %{
          influencer_address: String.t(),
          influencer_factory_address: String.t(),
          influencer_id: pos_integer(),
          creator_address: String.t(),
          base_price: pos_integer(),
          quad_slope: pos_integer(),
          paid_supply: non_neg_integer(),
          name: String.t(),
          description: String.t(),
          image_link: String.t(),
          personal_fleet_slug: String.t()
        }

  @type tx_step :: %{
          to: String.t(),
          data: String.t(),
          value: String.t(),
          description: String.t()
        }

  @spec base_chain_id() :: pos_integer()
  def base_chain_id, do: @base_chain_id

  @spec base_usdc() :: String.t()
  def base_usdc, do: @base_usdc

  @spec base_regent_staking() :: String.t()
  def base_regent_staking, do: @base_regent_staking

  @spec create2_deployer() :: String.t()
  def create2_deployer, do: @create2_deployer

  @spec influencer_factory_salt() :: String.t()
  def influencer_factory_salt, do: @influencer_factory_salt

  @spec init_code_hash() :: String.t()
  def init_code_hash, do: @init_code_hash

  @spec base_influencer_factory() :: String.t()
  def base_influencer_factory, do: @base_influencer_factory

  @spec create2_calldata() :: String.t()
  def create2_calldata, do: @create2_calldata

  @doc """
  Checks whether the pinned deterministic Base `KeyfleetInfluencerFactory`
  already has bytecode on-chain (`eth_getCode`), cached briefly in ETS.

  Returns `true`, `false`, or `nil` when Base read RPC is unconfigured or
  unreachable.
  """
  @spec factory_deployed?(keyword()) :: boolean() | nil
  def factory_deployed?(opts \\ []) do
    reader =
      Keyword.get(opts, :factory_deployed_reader) ||
        Application.get_env(:regents, :influencer_factory_deployed_reader)

    cond do
      is_function(reader, 0) ->
        reader.()

      not Keyword.get(opts, :skip_cache, false) and cached_factory_deployed() != :miss ->
        cached_factory_deployed()

      true ->
        code_reader = Keyword.get(opts, :code_reader, &default_eth_get_code/1)
        read_and_cache_factory_deployed(code_reader)
    end
  end

  @doc """
  Human-readable message for Influencer verification or registration errors,
  shared across LiveViews and HTTP/MCP error responses.
  """
  @spec error_message(term()) :: String.t()
  def error_message(:invalid_address),
    do: "Enter a valid 42-character Base contract address (0x…)."

  def error_message(:factory_not_deployed),
    do:
      "The deterministic Base KeyfleetInfluencerFactory (#{short_factory()}) is not deployed on-chain yet. Use Deploy Influencer Fleet — the first deployment automatically bootstraps the factory via CREATE2."

  def error_message(:not_factory_fleet),
    do:
      "Refused: that address is not deployed by the pinned Base KeyfleetInfluencerFactory (#{short_factory()})."

  def error_message(:factory_mismatch),
    do: "Refused: contract FACTORY() does not match the pinned Base KeyfleetInfluencerFactory."

  def error_message(:rpc_unconfigured),
    do: "Base read RPC verification is unavailable in this environment."

  def error_message(:curve_out_of_bounds),
    do: "Refused: on-chain bonding curve parameters are outside contract bounds."

  def error_message(:invalid_creator),
    do: "Refused: contract creator address is missing or zero."

  def error_message(:invalid_influencer_id),
    do: "Refused: contract INFLUENCER_ID() must be a positive integer."

  def error_message(:invalid_name),
    do: "Refused: contract profile name must not be empty."

  def error_message(:invalid_abi),
    do: "On-chain verification failed: contract did not return valid KeyfleetInfluencer ABI data."

  def error_message(reason) when is_atom(reason),
    do:
      "On-chain verification failed (#{reason}). Only real factory-deployed fleets can be registered."

  def error_message(_other),
    do: "On-chain verification failed. Only real factory-deployed fleets can be registered."

  defp short_factory do
    String.slice(@base_influencer_factory_checksum, 0, 6) <>
      "…" <> String.slice(@base_influencer_factory_checksum, -4, 4)
  end

  @doc """
  JSON-serializable Base mainnet (`8453`) deployment & trading configuration
  passed into the `InfluencerWallet` browser hook.
  """
  @spec deployment_config() :: map()
  def deployment_config do
    %{
      chain_id: @base_chain_id,
      usdc_address: @base_usdc_checksum,
      regent_staking_address: @base_regent_staking_checksum,
      create2_deployer: @create2_deployer_checksum,
      factory_address: @base_influencer_factory_checksum,
      factory_salt: @influencer_factory_salt,
      init_code_hash: @init_code_hash,
      create2_calldata: @create2_calldata
    }
  end

  @doc """
  Builds deterministic unsigned Base (`8453`) deployment transaction steps for a
  new Influencer Fleet:

    1. Optional deterministic `CREATE2` deployment of `KeyfleetInfluencerFactory`
       via `0x4e59b44847b379578588920cA78FbF26c0B4956C` (omitted when
       `include_factory_deploy: false`).
    2. `KeyfleetInfluencerFactory.createInfluencerFleet(...)` (`0x2d98193c`).
  """
  @spec encode_deploy_steps(map(), keyword()) :: {:ok, [tx_step()]} | {:error, atom()}
  def encode_deploy_steps(params, opts \\ [])

  def encode_deploy_steps(%{} = params, opts) when is_list(opts) do
    base_price = fetch_param(params, :base_price) || InfluencerCurve.default_base_price()
    quad_slope = fetch_param(params, :quad_slope) || InfluencerCurve.default_quad_slope()

    with {:ok, name} <- validate_bounded_text(fetch_param(params, :name), 1, 100, :invalid_name),
         {:ok, description} <-
           validate_bounded_text(
             fetch_param(params, :description) || "",
             0,
             240,
             :invalid_description
           ),
         {:ok, image_link} <-
           validate_bounded_text(
             fetch_param(params, :image_link) || "",
             0,
             512,
             :invalid_image_link
           ),
         {:ok, personal_slug} <-
           validate_bounded_text(
             fetch_param(params, :personal_fleet_slug) || "",
             0,
             100,
             :invalid_personal_fleet_slug
           ),
         {:ok, base_price, quad_slope} <- validate_curve_bounds(base_price, quad_slope) do
      create_step = %{
        to: @base_influencer_factory_checksum,
        data:
          encode_create_influencer_fleet(
            base_price,
            quad_slope,
            name,
            description,
            image_link,
            personal_slug
          ),
        value: "0",
        description:
          "Call KeyfleetInfluencerFactory.createInfluencerFleet for #{name} on Base (chain #{@base_chain_id})."
      }

      steps =
        if Keyword.get(opts, :include_factory_deploy, true) do
          factory_step = %{
            to: @create2_deployer_checksum,
            data: @create2_calldata,
            value: "0",
            description:
              "Deploy deterministic CREATE2 KeyfleetInfluencerFactory at #{@base_influencer_factory_checksum} on Base (skip if code already exists)."
          }

          [factory_step, create_step]
        else
          [create_step]
        end

      {:ok, steps}
    end
  end

  def encode_deploy_steps(_params, _opts), do: {:error, :invalid_params}

  @doc """
  Builds deterministic unsigned Base (`8453`) transaction steps to buy `amount`
  subscriber Keys on an Influencer Fleet bonding curve:

    1. Base `USDC.approve(fleet_address, max_total_cost)` (`0x095ea7b3`).
    2. `KeyfleetInfluencer.buyKeys(amount, max_total_cost, receiver, deadline)` (`0xe7c0a53b`).
  """
  @spec encode_buy_steps(String.t(), pos_integer(), pos_integer(), String.t(), pos_integer()) ::
          {:ok, [tx_step()]} | {:error, atom()}
  def encode_buy_steps(
        fleet_address,
        amount,
        max_total_cost,
        receiver,
        deadline \\ default_tx_deadline()
      ) do
    with {:ok, fleet} <- validate_nonzero_address(fleet_address, :invalid_address),
         {:ok, recv} <- validate_nonzero_address(receiver, :invalid_recipient),
         :ok <- validate_pos_uint256(amount, :invalid_amount),
         :ok <- validate_pos_uint256(max_total_cost, :invalid_max_total_cost),
         :ok <- validate_pos_uint256(deadline, :invalid_deadline) do
      approve_data =
        @sel_erc20_approve <>
          Base.encode16(abi_address(fleet) <> abi_uint256(max_total_cost), case: :lower)

      buy_data =
        @sel_buy_keys <>
          Base.encode16(
            abi_uint256(amount) <>
              abi_uint256(max_total_cost) <>
              abi_address(recv) <>
              abi_uint256(deadline),
            case: :lower
          )

      {:ok,
       [
         %{
           to: @base_usdc_checksum,
           data: approve_data,
           value: "0",
           description:
             "Approve Base USDC (#{InfluencerCurve.format_usdc(max_total_cost)} max) for Influencer Fleet #{fleet}."
         },
         %{
           to: fleet,
           data: buy_data,
           value: "0",
           description:
             "Buy #{amount} Influencer Key(s) on Base with #{InfluencerCurve.format_usdc(max_total_cost)} max total cost."
         }
       ]}
    end
  end

  @doc """
  Builds a deterministic unsigned Base (`8453`) transaction step for
  `KeyfleetInfluencer.sellKeys(amount, min_net_payout, recipient, deadline)` (`0xdfc22077`).
  """
  @spec encode_sell_step(String.t(), pos_integer(), non_neg_integer(), String.t(), pos_integer()) ::
          {:ok, tx_step()} | {:error, atom()}
  def encode_sell_step(
        fleet_address,
        amount,
        min_net_payout,
        recipient,
        deadline \\ default_tx_deadline()
      ) do
    with {:ok, fleet} <- validate_nonzero_address(fleet_address, :invalid_address),
         {:ok, dest} <- validate_nonzero_address(recipient, :invalid_recipient),
         :ok <- validate_pos_uint256(amount, :invalid_amount),
         :ok <- validate_uint256(min_net_payout, :invalid_min_net_payout),
         :ok <- validate_pos_uint256(deadline, :invalid_deadline) do
      sell_data =
        @sel_sell_keys <>
          Base.encode16(
            abi_uint256(amount) <>
              abi_uint256(min_net_payout) <>
              abi_address(dest) <>
              abi_uint256(deadline),
            case: :lower
          )

      {:ok,
       %{
         to: fleet,
         data: sell_data,
         value: "0",
         description:
           "Sell #{amount} Influencer Key(s) on Base for at least #{InfluencerCurve.format_usdc(min_net_payout)} net USDC."
       }}
    end
  end

  @doc """
  Builds a deterministic unsigned Base (`8453`) transaction step for
  `KeyfleetInfluencer.claimRewards(recipient)` (`0xef5cfb8c`).
  """
  @spec encode_claim_step(String.t(), String.t()) :: {:ok, tx_step()} | {:error, atom()}
  def encode_claim_step(fleet_address, recipient) do
    with {:ok, fleet} <- validate_nonzero_address(fleet_address, :invalid_address),
         {:ok, dest} <- validate_nonzero_address(recipient, :invalid_recipient) do
      {:ok,
       %{
         to: fleet,
         data: encode_address_call(@sel_claim_rewards, dest),
         value: "0",
         description: "Claim accrued 2% Influencer Fleet USDC rewards to #{dest}."
       }}
    end
  end

  @doc """
  Builds a deterministic unsigned Base (`8453`) transaction step for
  `KeyfleetInfluencer.flushStakerFees()` (`0x6811406e`).
  """
  @spec encode_flush_step(String.t()) :: {:ok, tx_step()} | {:error, atom()}
  def encode_flush_step(fleet_address) do
    with {:ok, fleet} <- validate_nonzero_address(fleet_address, :invalid_address) do
      {:ok,
       %{
         to: fleet,
         data: @sel_flush_staker_fees,
         value: "0",
         description:
           "Flush accrued 1% REGENT staker USDC fees from #{fleet} to RegentRevenueStaking."
       }}
    end
  end

  @doc """
  Verifies on Base RPC that `fleet_address` was deployed by the pinned
  `BASE_INFLUENCER_FACTORY` and reads its immutable curve parameters, creator,
  id, supply, profile, and optional graduated Personal Fleet slug.

  Accepts `:verifier` (a 1-arity function) or `:rpc_caller` (a 2-arity function
  `(to, data) -> {:ok, hex_string} | {:error, reason}`), or Application env
  `:influencer_verifier` for deterministic tests.
  """
  @spec verify_deployed_fleet(String.t(), keyword()) ::
          {:ok, verified_fleet()} | {:error, term()}
  def verify_deployed_fleet(fleet_address, opts \\ [])

  def verify_deployed_fleet(fleet_address, opts) when is_binary(fleet_address) do
    case normalize_address(fleet_address) do
      {:ok, addr} ->
        verifier =
          Keyword.get(opts, :verifier) ||
            Application.get_env(:regents, :influencer_verifier)

        if is_function(verifier, 1) do
          validate_verified_payload(verifier.(addr), addr)
        else
          rpc = Keyword.get(opts, :rpc_caller, &default_eth_call/2)
          verify_on_rpc(addr, rpc)
        end

      :error ->
        {:error, :invalid_address}
    end
  end

  def verify_deployed_fleet(_fleet_address, _opts), do: {:error, :invalid_address}

  @doc """
  Verifies `fleet_address` on-chain and registers it in `keyfleet_app.fleets`
  under system authority. Re-registering an already-verified address returns
  the existing `%Fleet{}` record idempotently and syncs `creator_address` if
  on-chain creatorship changed via `acceptCreator`.
  """
  @spec register_verified_fleet(String.t(), keyword()) :: {:ok, Fleet.t()} | {:error, term()}
  def register_verified_fleet(fleet_address, opts \\ []) do
    with {:ok, verified} <- verify_deployed_fleet(fleet_address, opts) do
      case Fleets.get_fleet_by_influencer_address(verified.influencer_address,
             actor: %SystemActor{}
           ) do
        {:ok, %Fleet{} = existing} ->
          sync_existing_creator(existing, verified.creator_address)

        _not_found ->
          insert_verified_fleet(verified, opts)
      end
    end
  end

  defp sync_existing_creator(%Fleet{creator_address: current} = existing, verified_creator)
       when is_binary(verified_creator) do
    normalized = String.downcase(String.trim(verified_creator))

    if is_binary(current) and String.downcase(current) == normalized do
      {:ok, existing}
    else
      Fleets.sync_influencer_creator(existing, %{creator_address: normalized},
        actor: %SystemActor{}
      )
    end
  end

  # Registration is permissionless (anyone may index a genuine factory fleet),
  # but a caller-chosen `:slug` / `:forked_from_fleet_id` is honored only when
  # the verified on-chain creator is one of `:claimant_wallets`, so nobody can
  # front-run indexing of someone else's fleet under an impersonating URL.
  defp insert_verified_fleet(verified, opts) do
    claimed? = creator_claimed?(verified.creator_address, Keyword.get(opts, :claimant_wallets))
    slug_opt = if claimed?, do: present_string(Keyword.get(opts, :slug))

    forked_from =
      present_string(verified.personal_fleet_slug) ||
        if(claimed?, do: present_string(Keyword.get(opts, :forked_from_fleet_id)))

    attrs = %{
      name: String.slice(verified.name, 0, 100),
      description: truncate_nil(verified.description, 240),
      slug: slug_opt,
      influencer_address: verified.influencer_address,
      influencer_factory_address: verified.influencer_factory_address,
      creator_address: verified.creator_address,
      influencer_id: verified.influencer_id,
      influencer_base_price: verified.base_price,
      influencer_quad_slope: verified.quad_slope,
      forked_from_fleet_id: truncate_nil(forked_from, 100)
    }

    Fleets.register_influencer_fleet(attrs, actor: %SystemActor{})
  end

  defp present_string(s) when is_binary(s) and s != "", do: s
  defp present_string(_other), do: nil

  defp creator_claimed?(creator, wallets) when is_binary(creator) and is_list(wallets) do
    Enum.any?(wallets, fn wallet ->
      normalize_address(wallet) == {:ok, String.downcase(creator)}
    end)
  end

  defp creator_claimed?(_creator, _wallets), do: false

  @doc """
  Reads the number of Keys (`keysOf(wallet_address)`) held by `wallet_address`
  in an Influencer Fleet contract on Base, with a 30-second ETS cache. When the
  read fails and `wallet_address` matches `opts[:creator_address]`, answers the
  Genesis Key (`1`); a successful read is always taken as-is.
  """
  @spec onchain_keys_of(String.t(), String.t(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def onchain_keys_of(influencer_address, wallet_address, opts \\ [])

  def onchain_keys_of(influencer_address, wallet_address, opts)
      when is_binary(influencer_address) and is_binary(wallet_address) do
    with {:ok, contract} <- normalize_address(influencer_address),
         {:ok, wallet} <- normalize_address(wallet_address) do
      creator? = matches_creator?(wallet, Keyword.get(opts, :creator_address))
      result = read_keys_count(contract, wallet, opts)
      apply_creator_floor(result, creator?)
    else
      :error -> {:error, :invalid_address}
    end
  end

  def onchain_keys_of(_influencer_address, _wallet_address, _opts),
    do: {:error, :invalid_address}

  defp read_keys_count(contract, wallet, opts) do
    reader =
      Keyword.get(opts, :keys_reader) ||
        Application.get_env(:regents, :influencer_keys_reader)

    cond do
      is_function(reader, 2) ->
        reader.(contract, wallet)

      not Keyword.get(opts, :skip_cache, false) and cached_keys(contract, wallet) != :miss ->
        {:ok, cached_keys(contract, wallet)}

      true ->
        rpc = Keyword.get(opts, :rpc_caller, &default_eth_call/2)
        fetch_and_cache_keys(contract, wallet, rpc)
    end
  end

  # A live chain answer is authoritative (a creator who handed off creatorship
  # via `acceptCreator` no longer holds Genesis Key #1); the recorded creator is
  # floored to 1 Key only when Base RPC is unreachable.
  defp apply_creator_floor({:ok, count}, _creator?) when is_integer(count) and count >= 0,
    do: {:ok, count}

  defp apply_creator_floor({:error, _reason}, true), do: {:ok, 1}
  defp apply_creator_floor({:error, reason}, false), do: {:error, reason}

  @doc """
  Reads live on-chain bonding-curve state (`paid_supply`, `spot_price`,
  `curve_reserve`, `stakers_fee_owed`, plus wallet `keys_held`,
  `paid_keys_held`, and `pending_rewards` when `wallet_address` is supplied).

  Falls back cleanly to deterministic `InfluencerCurve` defaults at
  `paid_supply: 0` when Base RPC is unreachable (e.g. offline/test mode).
  """
  @spec live_state(Fleet.t() | map(), String.t() | nil, keyword()) :: map()
  def live_state(fleet, wallet_address \\ nil, opts \\ []) do
    base_price = Map.get(fleet, :influencer_base_price) || InfluencerCurve.default_base_price()
    quad_slope = Map.get(fleet, :influencer_quad_slope) || InfluencerCurve.default_quad_slope()
    contract = Map.get(fleet, :influencer_address)
    creator = Map.get(fleet, :creator_address)

    reader =
      Keyword.get(opts, :state_reader) ||
        Application.get_env(:regents, :influencer_state_reader)

    fallback = fallback_live_state(base_price, quad_slope, creator, wallet_address)

    cond do
      is_function(reader, 2) ->
        case reader.(fleet, wallet_address) do
          {:ok, %{} = state} -> Map.merge(fallback, state)
          _other -> fallback
        end

      is_binary(contract) ->
        rpc = Keyword.get(opts, :rpc_caller, &default_eth_call/2)
        read_live_state_from_rpc(contract, wallet_address, fallback, rpc)

      true ->
        fallback
    end
  end

  @doc "Clears cached `keysOf` entries (for tests or post-trade refresh)."
  @spec clear_cache() :: :ok
  def clear_cache do
    if :ets.whereis(@cache_table) != :undefined do
      :ets.delete_all_objects(@cache_table)
    end

    :ok
  end

  @doc "Normalizes a 20-byte Ethereum hex address to lowercase `0x...`."
  @spec normalize_address(String.t() | nil) :: {:ok, String.t()} | :error
  def normalize_address(value) when is_binary(value) do
    downcased = value |> String.trim() |> String.downcase()
    if Regex.match?(@address_regex, downcased), do: {:ok, downcased}, else: :error
  end

  def normalize_address(_value), do: :error

  @doc false
  @spec encode_address_call(String.t(), String.t()) :: String.t()
  def encode_address_call(selector, "0x" <> hex_addr) when byte_size(hex_addr) == 40 do
    selector <> String.duplicate("0", 24) <> String.downcase(hex_addr)
  end

  @doc false
  @spec decode_uint256(String.t()) :: {:ok, non_neg_integer()} | {:error, :invalid_abi}
  def decode_uint256("0x" <> hex) when byte_size(hex) >= 64 do
    case Integer.parse(binary_part(hex, 0, 64), 16) do
      {value, ""} -> {:ok, value}
      _other -> {:error, :invalid_abi}
    end
  end

  def decode_uint256(_other), do: {:error, :invalid_abi}

  @doc false
  @spec decode_bool(String.t()) :: {:ok, boolean()} | {:error, :invalid_abi}
  def decode_bool(hex) do
    case decode_uint256(hex) do
      {:ok, 0} -> {:ok, false}
      {:ok, 1} -> {:ok, true}
      _other -> {:error, :invalid_abi}
    end
  end

  @doc false
  @spec decode_address(String.t()) :: {:ok, String.t()} | {:error, :invalid_abi}
  def decode_address("0x" <> hex) when byte_size(hex) >= 64 do
    addr = "0x" <> String.downcase(binary_part(hex, 24, 40))
    if Regex.match?(@address_regex, addr), do: {:ok, addr}, else: {:error, :invalid_abi}
  end

  def decode_address(_other), do: {:error, :invalid_abi}

  @doc false
  @spec decode_string(String.t()) :: {:ok, String.t()} | {:error, :invalid_abi}
  def decode_string("0x" <> hex) do
    with {:ok, bytes} <- Base.decode16(hex, case: :mixed),
         {:ok, offset} <- read_u256(bytes, 0),
         {:ok, str} <- read_dynamic_string(bytes, offset) do
      {:ok, str}
    else
      _other -> {:error, :invalid_abi}
    end
  end

  def decode_string(_other), do: {:error, :invalid_abi}

  @doc false
  @spec decode_profile(String.t()) ::
          {:ok, {String.t(), String.t(), String.t()}} | {:error, :invalid_abi}
  def decode_profile("0x" <> hex) do
    with {:ok, bytes} <- Base.decode16(hex, case: :mixed),
         {:ok, tuple_base} <- read_u256(bytes, 0),
         {:ok, name_rel} <- read_u256(bytes, tuple_base),
         {:ok, desc_rel} <- read_u256(bytes, tuple_base + 32),
         {:ok, img_rel} <- read_u256(bytes, tuple_base + 64),
         {:ok, name} <- read_dynamic_string(bytes, tuple_base + name_rel),
         {:ok, desc} <- read_dynamic_string(bytes, tuple_base + desc_rel),
         {:ok, img} <- read_dynamic_string(bytes, tuple_base + img_rel) do
      {:ok, {name, desc, img}}
    else
      _other -> {:error, :invalid_abi}
    end
  end

  def decode_profile(_other), do: {:error, :invalid_abi}

  defp verify_on_rpc(addr, rpc) do
    with {:ok, is_fleet_hex} <-
           rpc.(@base_influencer_factory, encode_address_call(@sel_is_influencer_fleet, addr)),
         {:ok, true} <- check_factory_membership(is_fleet_hex),
         {:ok, factory_hex} <- rpc.(addr, @sel_factory),
         {:ok, factory_addr} <- decode_address(factory_hex),
         :ok <- check_factory_match(factory_addr),
         {:ok, id_hex} <- rpc.(addr, @sel_influencer_id),
         {:ok, influencer_id} <- decode_uint256(id_hex),
         {:ok, creator_hex} <- rpc.(addr, @sel_creator),
         {:ok, creator_addr} <- decode_address(creator_hex),
         {:ok, base_hex} <- rpc.(addr, @sel_base_price),
         {:ok, base_price} <- decode_uint256(base_hex),
         {:ok, slope_hex} <- rpc.(addr, @sel_quad_slope),
         {:ok, quad_slope} <- decode_uint256(slope_hex),
         {:ok, supply_hex} <- rpc.(addr, @sel_paid_supply),
         {:ok, paid_supply} <- decode_uint256(supply_hex),
         {:ok, profile_hex} <- rpc.(addr, @sel_profile),
         {:ok, {name, description, image_link}} <- decode_profile(profile_hex),
         {:ok, slug_hex} <- rpc.(addr, @sel_personal_fleet_slug),
         {:ok, personal_fleet_slug} <- decode_string(slug_hex) do
      validate_verified_payload(
        {:ok,
         %{
           influencer_address: addr,
           influencer_factory_address: factory_addr,
           influencer_id: influencer_id,
           creator_address: creator_addr,
           base_price: base_price,
           quad_slope: quad_slope,
           paid_supply: paid_supply,
           name: name,
           description: description,
           image_link: image_link,
           personal_fleet_slug: personal_fleet_slug
         }},
        addr
      )
    end
  end

  defp check_factory_membership(hex) when hex in ["0x", "0X", ""],
    do: {:error, :factory_not_deployed}

  defp check_factory_membership(hex) do
    case decode_bool(hex) do
      {:ok, true} -> {:ok, true}
      {:ok, false} -> {:error, :not_factory_fleet}
      {:error, reason} -> {:error, reason}
    end
  end

  defp check_factory_match(@base_influencer_factory), do: :ok
  defp check_factory_match(_other), do: {:error, :factory_mismatch}

  defp validate_verified_payload({:ok, %{} = payload}, expected_addr) do
    with {:ok, creator} <- validate_creator(payload[:creator_address]),
         {:ok, factory} <-
           validate_factory(payload[:influencer_factory_address] || @base_influencer_factory),
         {:ok, influencer_id} <- validate_influencer_id(payload[:influencer_id]),
         {:ok, base_price, quad_slope} <-
           validate_curve_bounds(payload[:base_price], payload[:quad_slope]),
         {:ok, name} <- validate_non_empty_name(payload[:name]) do
      {:ok,
       %{
         influencer_address: expected_addr,
         influencer_factory_address: factory,
         influencer_id: influencer_id,
         creator_address: creator,
         base_price: base_price,
         quad_slope: quad_slope,
         paid_supply: max(payload[:paid_supply] || 0, 0),
         name: name,
         description: String.trim(payload[:description] || ""),
         image_link: String.trim(payload[:image_link] || ""),
         personal_fleet_slug: String.trim(payload[:personal_fleet_slug] || "")
       }}
    end
  end

  defp validate_verified_payload({:error, reason}, _expected_addr), do: {:error, reason}
  defp validate_verified_payload(_other, _expected_addr), do: {:error, :verification_failed}

  defp validate_creator(raw) do
    case normalize_address(raw) do
      {:ok, @zero_address} -> {:error, :invalid_creator}
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, :invalid_creator}
    end
  end

  defp validate_factory(raw) do
    with {:ok, addr} <- normalize_address(raw),
         :ok <- check_factory_match(addr) do
      {:ok, addr}
    else
      :error -> {:error, :factory_mismatch}
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_influencer_id(id) when is_integer(id) and id > 0, do: {:ok, id}
  defp validate_influencer_id(_id), do: {:error, :invalid_influencer_id}

  defp validate_curve_bounds(base, slope)
       when is_integer(base) and base >= 100_000 and base <= 1_000_000_000 and
              is_integer(slope) and slope >= 100 and slope <= 1_000_000,
       do: {:ok, base, slope}

  defp validate_curve_bounds(_base, _slope), do: {:error, :curve_out_of_bounds}

  defp validate_non_empty_name(name) when is_binary(name) do
    case String.trim(name) do
      "" -> {:error, :invalid_name}
      trimmed -> {:ok, trimmed}
    end
  end

  defp validate_non_empty_name(_name), do: {:error, :invalid_name}

  defp default_eth_call(to, data) do
    if rpc_configured?() do
      JsonRpc.request("eth_call", [%{to: to, data: data}, "latest"])
    else
      {:error, :rpc_unconfigured}
    end
  end

  defp default_eth_get_code(address) do
    if rpc_configured?() do
      JsonRpc.request("eth_getCode", [address, "latest"])
    else
      {:error, :rpc_unconfigured}
    end
  end

  defp read_and_cache_factory_deployed(code_reader) do
    case code_reader.(@base_influencer_factory) do
      {:ok, "0x" <> hex} ->
        deployed? = byte_size(hex) > 0
        put_cached_factory_deployed(deployed?)
        deployed?

      _error ->
        nil
    end
  end

  defp cached_factory_deployed do
    table = ensure_cache_table()
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(table, :factory_deployed) do
      [{:factory_deployed, deployed?, expires_at}] when expires_at > now -> deployed?
      _other -> :miss
    end
  end

  defp put_cached_factory_deployed(deployed?) when is_boolean(deployed?) do
    table = ensure_cache_table()
    expires_at = System.monotonic_time(:millisecond) + @factory_code_cache_ttl_ms
    :ets.insert(table, {:factory_deployed, deployed?, expires_at})
    :ok
  end

  defp rpc_configured? do
    case Application.get_env(:regents, :base_read_rpc_url) do
      url when is_binary(url) and url != "" -> true
      _other -> false
    end
  end

  defp fetch_and_cache_keys(contract, wallet, rpc) do
    data = encode_address_call(@sel_keys_of, wallet)

    with {:ok, hex} <- rpc.(contract, data),
         {:ok, count} <- decode_uint256(hex) do
      put_cached_keys(contract, wallet, count)
      {:ok, count}
    end
  end

  defp read_live_state_from_rpc(contract, wallet_address, fallback, rpc) do
    with {:ok, supply_hex} <- rpc.(contract, @sel_paid_supply),
         {:ok, paid_supply} <- decode_uint256(supply_hex),
         {:ok, spot_hex} <- rpc.(contract, @sel_spot_price),
         {:ok, spot_price} <- decode_uint256(spot_hex),
         {:ok, reserve_hex} <- rpc.(contract, @sel_curve_reserve),
         {:ok, curve_reserve} <- decode_uint256(reserve_hex),
         {:ok, stakers_hex} <- rpc.(contract, @sel_stakers_fee_owed),
         {:ok, stakers_fee_owed} <- decode_uint256(stakers_hex) do
      wallet_state = read_wallet_state(contract, wallet_address, rpc)

      Map.merge(fallback, %{
        live?: true,
        paid_supply: paid_supply,
        total_keys: 1 + paid_supply,
        spot_price: spot_price,
        curve_reserve: curve_reserve,
        stakers_fee_owed: stakers_fee_owed,
        keys_held: wallet_state.keys_held,
        paid_keys_held: wallet_state.paid_keys_held,
        pending_rewards: wallet_state.pending_rewards
      })
    else
      _error -> fallback
    end
  end

  defp read_wallet_state(contract, wallet_address, rpc) do
    case normalize_address(wallet_address) do
      {:ok, wallet} ->
        keys_held =
          with {:ok, hex} <- rpc.(contract, encode_address_call(@sel_keys_of, wallet)),
               {:ok, count} <- decode_uint256(hex) do
            count
          else
            _ -> 0
          end

        paid_keys_held =
          with {:ok, hex} <- rpc.(contract, encode_address_call(@sel_paid_keys_of, wallet)),
               {:ok, count} <- decode_uint256(hex) do
            count
          else
            _ -> 0
          end

        pending_rewards =
          with {:ok, hex} <- rpc.(contract, encode_address_call(@sel_pending_rewards, wallet)),
               {:ok, amount} <- decode_uint256(hex) do
            amount
          else
            _ -> 0
          end

        %{
          keys_held: keys_held,
          paid_keys_held: paid_keys_held,
          pending_rewards: pending_rewards
        }

      :error ->
        %{keys_held: 0, paid_keys_held: 0, pending_rewards: 0}
    end
  end

  defp fallback_live_state(base_price, quad_slope, creator, wallet_address) do
    creator? =
      case normalize_address(wallet_address) do
        {:ok, wallet} -> matches_creator?(wallet, creator)
        :error -> false
      end

    %{
      live?: false,
      paid_supply: 0,
      total_keys: 1,
      spot_price: InfluencerCurve.price_at(0, base_price, quad_slope),
      curve_reserve: 0,
      stakers_fee_owed: 0,
      keys_held: if(creator?, do: 1, else: 0),
      paid_keys_held: 0,
      pending_rewards: 0
    }
  end

  defp matches_creator?(wallet, creator) when is_binary(creator),
    do: String.downcase(String.trim(creator)) == wallet

  defp matches_creator?(_wallet, _creator), do: false

  defp ensure_cache_table do
    Regents.EtsOwner.ensure_table(@cache_table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true
    ])
  end

  defp cached_keys(contract, wallet) do
    table = ensure_cache_table()
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(table, {contract, wallet}) do
      [{{^contract, ^wallet}, count, expires_at}] when expires_at > now -> count
      _other -> :miss
    end
  end

  defp put_cached_keys(contract, wallet, count) do
    table = ensure_cache_table()
    expires_at = System.monotonic_time(:millisecond) + @keys_cache_ttl_ms
    :ets.insert(table, {{contract, wallet}, count, expires_at})
    :ok
  end

  defp read_u256(bytes, offset) when offset >= 0 and byte_size(bytes) >= offset + 32 do
    <<_::binary-size(^offset), value::unsigned-big-integer-size(256), _::binary>> = bytes
    {:ok, value}
  end

  defp read_u256(_bytes, _offset), do: {:error, :invalid_abi}

  defp read_dynamic_string(bytes, offset) when offset >= 0 do
    with {:ok, len} <- read_u256(bytes, offset),
         true <- len <= 4096 and byte_size(bytes) >= offset + 32 + len do
      value = binary_part(bytes, offset + 32, len)
      if String.valid?(value), do: {:ok, value}, else: {:error, :invalid_abi}
    else
      _other -> {:error, :invalid_abi}
    end
  end

  defp read_dynamic_string(_bytes, _offset), do: {:error, :invalid_abi}

  defp truncate_nil(nil, _max), do: nil

  defp truncate_nil(value, max) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> String.slice(trimmed, 0, max)
    end
  end

  defp default_tx_deadline, do: System.os_time(:second) + @default_tx_deadline_seconds

  defp fetch_param(params, key) when is_atom(key) do
    case Map.fetch(params, key) do
      {:ok, value} -> value
      :error -> Map.get(params, Atom.to_string(key))
    end
  end

  defp validate_bounded_text(value, min_len, max_len, error_tag) when is_binary(value) do
    trimmed = String.trim(value)
    len = String.length(trimmed)

    if len >= min_len and len <= max_len do
      {:ok, trimmed}
    else
      {:error, error_tag}
    end
  end

  defp validate_bounded_text(_value, _min_len, _max_len, error_tag), do: {:error, error_tag}

  defp validate_nonzero_address(value, error_tag) do
    case normalize_address(value) do
      {:ok, @zero_address} -> {:error, error_tag}
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, error_tag}
    end
  end

  defp validate_pos_uint256(value, _error_tag)
       when is_integer(value) and value > 0 and value <= @max_uint256,
       do: :ok

  defp validate_pos_uint256(_value, error_tag), do: {:error, error_tag}

  defp validate_uint256(value, _error_tag)
       when is_integer(value) and value >= 0 and value <= @max_uint256,
       do: :ok

  defp validate_uint256(_value, error_tag), do: {:error, error_tag}

  defp abi_uint256(value), do: <<value::unsigned-big-integer-size(256)>>

  defp abi_address("0x" <> hex) when byte_size(hex) == 40 do
    <<0::96, Base.decode16!(hex, case: :mixed)::binary-size(20)>>
  end

  defp abi_dynamic_string(value) when is_binary(value) do
    len = byte_size(value)
    pad = rem(32 - rem(len, 32), 32)
    <<len::unsigned-big-integer-size(256), value::binary, 0::size(pad * 8)>>
  end

  defp encode_create_influencer_fleet(
         base_price,
         quad_slope,
         name,
         description,
         image_link,
         personal_slug
       ) do
    p_name = abi_dynamic_string(name)
    p_desc = abi_dynamic_string(description)
    p_img = abi_dynamic_string(image_link)

    off_name = 96
    off_desc = off_name + byte_size(p_name)
    off_img = off_desc + byte_size(p_desc)

    encoded_profile =
      abi_uint256(off_name) <>
        abi_uint256(off_desc) <>
        abi_uint256(off_img) <>
        p_name <>
        p_desc <>
        p_img

    off_profile = 128
    off_slug = off_profile + byte_size(encoded_profile)
    p_slug = abi_dynamic_string(personal_slug)

    params_body =
      abi_uint256(base_price) <>
        abi_uint256(quad_slope) <>
        abi_uint256(off_profile) <>
        abi_uint256(off_slug) <>
        encoded_profile <>
        p_slug

    @sel_create_influencer_fleet <> Base.encode16(abi_uint256(32) <> params_body, case: :lower)
  end
end
