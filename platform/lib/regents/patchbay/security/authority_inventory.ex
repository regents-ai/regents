defmodule Regents.Patchbay.Security.AuthorityInventory do
  @moduledoc """
  Read-only On-Chain Authority Exposure Inventory ("Embedded Firmware" check)
  for Safe treasuries, Autolaunch tokens, and Keyfleet fleets.

  Supports both offline configuration analysis (`analyze/1`) and live
  block-pinned EVM RPC inspection (`probe_onchain/2`, or `analyze_or_probe/1`
  with `live: true`) across allowlisted Base, Ethereum, Optimism, and Arbitrum
  endpoints.

  Separates mutable contract authority (Safe owners, threshold, modules, guards,
  fallback handlers, and off-chain SIWA pairing) from immutable L1 execution
  boundaries (`secp256k1` transaction verification and `ecrecover`), evaluates
  exposed-key blast radius against the signing quorum, and emits a deterministic
  `verification_digest` plus a concrete rotation rehearsal checklist.
  """

  alias Regents.Chain.Rpc

  @classifications ~w(supported_safe safe_1_of_1 eoa delegated_eoa unknown_contract split unsupported)
  @recovery_modes ~w(human_multisig timelock_guardian none)
  @zero_address "0x0000000000000000000000000000000000000000"
  @sentinel_address "0x0000000000000000000000000000000000000001"

  # Safe & EIP-1967 ABI selectors and storage slots.
  @safe_version_selector "0xffa1ad74"
  @safe_owners_selector "0xa0e67e2b"
  @safe_threshold_selector "0xe75235b8"
  @safe_modules_selector "0xcc2f8452"
  @ownable_owner_selector "0x8da5cb5b"
  @safe_guard_slot "0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8"
  @safe_fallback_slot "0x6c9a6c4a39284e37ed1cf53d337577d14212a4870fb976a4366c693b939918d5"
  @eip1967_admin_slot "0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103"
  @eip1967_impl_slot "0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc"

  @max_owners_probed 16

  @chain_names %{
    1 => "Ethereum",
    10 => "Optimism",
    8453 => "Base",
    42_161 => "Arbitrum One"
  }

  @public_rpcs %{
    1 => "https://ethereum-rpc.publicnode.com",
    10 => "https://optimism-rpc.publicnode.com",
    42_161 => "https://arbitrum-one-rpc.publicnode.com"
  }

  @presets %{
    "autolaunch_safe" => %{
      label: "Autolaunch Treasury Safe (3-of-5 Base)",
      address: "0x1111111111111111111111111111111111111111",
      chain_id: 8453,
      classification: "supported_safe",
      owner_addresses: [
        "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        "0xcccccccccccccccccccccccccccccccccccccccc",
        "0xdddddddddddddddddddddddddddddddddddddddd",
        "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
      ],
      threshold: 3,
      modules: [],
      guard: nil,
      fallback_handler: nil,
      exposed_owners: [
        "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      ],
      upgrade_admin: nil,
      recovery_mode: "human_multisig",
      app_auth_coupled?: false
    },
    "keyfleet_treasury" => %{
      label: "Keyfleet Classic Fleet Treasury (Key & Shard Governance)",
      address: "0x2222222222222222222222222222222222222222",
      chain_id: 8453,
      classification: "supported_safe",
      owner_addresses: [
        "0x1010101010101010101010101010101010101010",
        "0x2020202020202020202020202020202020202020",
        "0x3030303030303030303030303030303030303030"
      ],
      threshold: 2,
      modules: ["0x9999999999999999999999999999999999999999"],
      guard: "0x8888888888888888888888888888888888888888",
      fallback_handler: nil,
      exposed_owners: [
        "0x1010101010101010101010101010101010101010"
      ],
      upgrade_admin: "0x4040404040404040404040404040404040404040",
      recovery_mode: "timelock_guardian",
      app_auth_coupled?: false
    },
    "single_eoa_admin" => %{
      label: "Single Hot EOA Upgrade & Treasury Key",
      address: "0x3333333333333333333333333333333333333333",
      chain_id: 8453,
      classification: "eoa",
      owner_addresses: ["0x3333333333333333333333333333333333333333"],
      threshold: 1,
      modules: [],
      guard: nil,
      fallback_handler: nil,
      exposed_owners: ["0x3333333333333333333333333333333333333333"],
      upgrade_admin: "0x3333333333333333333333333333333333333333",
      recovery_mode: "none",
      app_auth_coupled?: true
    }
  }

  @doc "Return all built-in authority exposure presets."
  @spec presets() :: map()
  def presets, do: @presets

  @doc "Fetch a built-in authority exposure preset by name."
  @spec preset(String.t()) :: map() | nil
  def preset(name) when is_binary(name), do: Map.get(@presets, String.trim(name))
  def preset(_other), do: nil

  @doc "Return the supported EVM chain IDs and names for live RPC inspection."
  @spec supported_chains() :: %{pos_integer() => String.t()}
  def supported_chains, do: @chain_names

  @doc """
  Analyze an offline configuration OR perform a live block-pinned RPC inspection
  when `live: true` (`"live" => true`) is supplied alongside an `address`.
  """
  @spec analyze_or_probe(map()) :: {:ok, map()} | {:error, String.t()}
  def analyze_or_probe(input) when is_map(input) do
    if truthy?(fetch_raw(input, :live)) do
      address = fetch_raw(input, :address)
      chain_id = normalize_int(fetch_raw(input, :chain_id), 8453)
      probe_onchain(address, chain_id: chain_id, overrides: input)
    else
      analyze(input)
    end
  end

  def analyze_or_probe(_other),
    do: {:error, "Provide an authority configuration map or preset name."}

  @doc """
  Read-only block-pinned EVM RPC probe of `address` on an allowlisted chain
  (default Base `8453`).

  Reads `eth_getCode`, Safe owners/threshold/modules/guard/fallback handler (or
  EIP-1967 proxy admin / `owner()` for non-Safe contracts), and each owner's
  `eth_getTransactionCount` and bytecode so keys with `nonce > 0` or EIP-7702
  delegations are flagged automatically as having permanently exposed `secp256k1`
  public keys on-chain.
  """
  @spec probe_onchain(String.t() | nil, keyword()) :: {:ok, map()} | {:error, String.t()}
  def probe_onchain(address, opts \\ []) do
    chain_id = Keyword.get(opts, :chain_id, 8453)
    overrides = Keyword.get(opts, :overrides, %{})

    with {:ok, normalized} <- require_address(address),
         {:ok, rpc_url} <- rpc_url_for(chain_id, opts),
         rpc_opts <- [chain_id: chain_id, url: rpc_url, log_scope: "patchbay authority"],
         {:ok, block} <- fetch_pinned_block(rpc_opts),
         {:ok, code_hex} <- fetch_code(normalized, block, rpc_opts),
         {:ok, observed} <- inspect_target(normalized, code_hex, block, chain_id, rpc_opts),
         {:ok, report} <-
           observed |> merge_live_overrides(overrides, normalized, chain_id) |> analyze() do
      {:ok, attach_observation(report, observed, block, chain_id)}
    end
  end

  @doc """
  Analyze an on-chain treasury or governance authority configuration (or a
  named preset via `%{"preset" => "autolaunch_safe"}`) and return a
  deterministic exposure inventory, blast-radius check, and rehearsal steps.
  """
  @spec analyze(map()) :: {:ok, map()} | {:error, String.t()}
  def analyze(input) when is_map(input) do
    with {:ok, cfg} <- normalize_input(input) do
      owners = cfg.owner_addresses
      exposed = Enum.filter(cfg.exposed_owners, &(&1 in owners))
      unexposed_count = max(0, length(owners) - length(exposed))
      threshold = cfg.threshold
      compromise_reached? = threshold > 0 and length(exposed) >= threshold
      migration_quorum? = threshold > 0 and unexposed_count >= threshold

      quorum = %{
        owner_count: length(owners),
        threshold: threshold,
        exposed_owner_count: length(exposed),
        unexposed_owner_count: unexposed_count,
        compromise_quorum_reached?: compromise_reached?,
        migration_quorum_available?: migration_quorum?
      }

      checks = build_checks(cfg, quorum)
      verdict = compute_verdict(checks)
      surfaces = build_surfaces(cfg)
      steps = build_rehearsal_steps(cfg, quorum)

      canonical = %{
        address: cfg.address,
        chain_id: cfg.chain_id,
        classification: cfg.classification,
        owner_count: quorum.owner_count,
        threshold: quorum.threshold,
        exposed_owner_count: quorum.exposed_owner_count,
        module_count: length(cfg.modules),
        has_guard: not is_nil(cfg.guard),
        has_fallback_handler: not is_nil(cfg.fallback_handler),
        has_upgrade_admin: not is_nil(cfg.upgrade_admin),
        recovery_mode: cfg.recovery_mode,
        app_auth_coupled: cfg.app_auth_coupled?,
        verdict: Atom.to_string(verdict)
      }

      digest =
        "sha256:" <>
          (:crypto.hash(:sha256, Jason.encode!(canonical)) |> Base.encode16(case: :lower))

      {:ok,
       %{
         label: cfg.label,
         address: cfg.address,
         chain_id: cfg.chain_id,
         classification: cfg.classification,
         verdict: verdict,
         quorum_posture: quorum,
         surfaces: surfaces,
         checks: checks,
         rehearsal_steps: steps,
         playbook_slug: "ecc-pqc-migration-audit",
         verification_digest: digest,
         analyzed_at: DateTime.utc_now() |> DateTime.to_iso8601()
       }}
    end
  end

  def analyze(_other), do: {:error, "Provide an authority configuration map or preset name."}

  # --- Live RPC inspection ---

  defp require_address(addr) do
    case normalize_optional_address(addr) do
      valid when is_binary(valid) ->
        {:ok, valid}

      _ ->
        {:error, "Live on-chain probe requires a valid 0x address (40 hex characters)."}
    end
  end

  defp rpc_url_for(chain_id, opts) do
    case Keyword.get(opts, :rpc_url) do
      url when is_binary(url) and url != "" ->
        {:ok, url}

      _ ->
        allowlisted_rpc_url(chain_id)
    end
  end

  defp allowlisted_rpc_url(8453) do
    {:ok, Application.get_env(:regents, :base_read_rpc_url, "https://base-rpc.publicnode.com")}
  end

  defp allowlisted_rpc_url(chain_id) do
    case Map.fetch(@public_rpcs, chain_id) do
      {:ok, url} ->
        {:ok, url}

      :error ->
        {:error,
         "Live RPC inspection supports chain IDs 8453 (Base), 1 (Ethereum), 10 (Optimism), and 42161 (Arbitrum One)."}
    end
  end

  defp fetch_pinned_block(rpc_opts) do
    case Rpc.latest_block(rpc_opts) do
      {:ok, block} ->
        {:ok, block}

      {:error, :wrong_chain} ->
        {:error, "RPC endpoint reported a different chain ID than requested."}

      {:error, _reason} ->
        {:error, "Could not reach the read-only EVM RPC endpoint for this chain."}
    end
  end

  defp fetch_code(address, %{hash: hash}, rpc_opts) do
    case Rpc.request(
           "eth_getCode",
           [address, %{blockHash: hash, requireCanonical: true}],
           rpc_opts
         ) do
      {:ok, "0x" <> _ = hex} -> {:ok, String.downcase(hex)}
      _ -> {:error, "Could not read runtime bytecode for #{address}."}
    end
  end

  defp inspect_target(address, "0x", block, chain_id, rpc_opts) do
    exposure = probe_owner_exposure(address, block, chain_id, rpc_opts)
    exposed = if exposure.public_key_exposed_onchain?, do: [address], else: []

    {:ok,
     %{
       classification: "eoa",
       owner_addresses: [address],
       threshold: 1,
       exposed_owners: exposed,
       modules: [],
       guard: nil,
       fallback_handler: nil,
       upgrade_admin: nil,
       bytecode_bytes: 0,
       safe_version: nil,
       safe_singleton: nil,
       eip7702_delegate: nil,
       eip1967_implementation: nil,
       owner_exposure: [exposure],
       owners_truncated?: false
     }}
  end

  defp inspect_target(address, "0xef0100" <> delegate, block, chain_id, rpc_opts)
       when byte_size(delegate) == 40 do
    exposure = probe_owner_exposure(address, block, chain_id, rpc_opts)

    {:ok,
     %{
       classification: "delegated_eoa",
       owner_addresses: [address],
       threshold: 1,
       exposed_owners: [address],
       modules: [],
       guard: nil,
       fallback_handler: nil,
       upgrade_admin: nil,
       bytecode_bytes: 23,
       safe_version: nil,
       safe_singleton: nil,
       eip7702_delegate: "0x" <> delegate,
       eip1967_implementation: nil,
       owner_exposure: [exposure],
       owners_truncated?: false
     }}
  end

  defp inspect_target(address, "0x" <> code_body, block, chain_id, rpc_opts) do
    bytes = div(byte_size(code_body), 2)

    case probe_safe_contract(address, block, chain_id, rpc_opts) do
      {:ok, safe} ->
        {:ok, Map.put(safe, :bytecode_bytes, bytes)}

      :not_safe ->
        {:ok, probe_generic_contract(address, bytes, block, chain_id, rpc_opts)}
    end
  end

  defp probe_safe_contract(address, block, chain_id, rpc_opts) do
    with {:ok, owners_raw} <- Rpc.call_raw(address, @safe_owners_selector, block, rpc_opts),
         {:ok, owners} <- decode_address_array(owners_raw),
         true <- owners != [],
         {:ok, threshold} <- Rpc.call_uint(address, @safe_threshold_selector, block, rpc_opts),
         true <- threshold > 0 and threshold <= length(owners) do
      classification =
        if match?([_], owners) and threshold == 1, do: "safe_1_of_1", else: "supported_safe"

      safe_version =
        case Rpc.call_string(address, @safe_version_selector, block, rpc_opts) do
          {:ok, ver} -> ver
          _ -> nil
        end

      singleton = read_storage_address(address, "0x0", block, rpc_opts)
      guard = read_storage_address(address, @safe_guard_slot, block, rpc_opts)
      fallback = read_storage_address(address, @safe_fallback_slot, block, rpc_opts)
      modules = read_safe_modules(address, block, rpc_opts)

      {probed_owners, truncated?} =
        if length(owners) > @max_owners_probed,
          do: {Enum.take(owners, @max_owners_probed), true},
          else: {owners, false}

      exposures = probe_owner_exposures(probed_owners, block, chain_id, rpc_opts)

      exposed =
        exposures
        |> Enum.filter(& &1.public_key_exposed_onchain?)
        |> Enum.map(& &1.address)

      {:ok,
       %{
         classification: classification,
         owner_addresses: owners,
         threshold: threshold,
         exposed_owners: exposed,
         modules: modules,
         guard: guard,
         fallback_handler: fallback,
         upgrade_admin: nil,
         safe_version: safe_version,
         safe_singleton: singleton,
         eip7702_delegate: nil,
         eip1967_implementation: nil,
         owner_exposure: exposures,
         owners_truncated?: truncated?
       }}
    else
      _ -> :not_safe
    end
  end

  defp probe_generic_contract(address, bytes, block, chain_id, rpc_opts) do
    admin = read_storage_address(address, @eip1967_admin_slot, block, rpc_opts)
    impl = read_storage_address(address, @eip1967_impl_slot, block, rpc_opts)

    owner =
      case Rpc.call_address(address, @ownable_owner_selector, block, rpc_opts) do
        {:ok, addr} -> addr
        _ -> nil
      end

    owners = Enum.reject([owner], &is_nil/1)
    exposures = probe_owner_exposures(owners, block, chain_id, rpc_opts)

    exposed =
      exposures
      |> Enum.filter(& &1.public_key_exposed_onchain?)
      |> Enum.map(& &1.address)

    %{
      classification: "unknown_contract",
      owner_addresses: owners,
      threshold: if(owners == [], do: 0, else: 1),
      exposed_owners: exposed,
      modules: [],
      guard: nil,
      fallback_handler: nil,
      upgrade_admin: admin,
      bytecode_bytes: bytes,
      safe_version: nil,
      safe_singleton: nil,
      eip7702_delegate: nil,
      eip1967_implementation: impl,
      owner_exposure: exposures,
      owners_truncated?: false
    }
  end

  defp probe_owner_exposures([], _block, _chain_id, _rpc_opts), do: []

  defp probe_owner_exposures(owners, block, chain_id, rpc_opts) do
    owners
    |> Task.async_stream(
      &probe_owner_exposure(&1, block, chain_id, rpc_opts),
      max_concurrency: 4,
      timeout: 8_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(owners)
    |> Enum.map(fn
      {{:ok, exposure}, _addr} ->
        exposure

      {_failed, addr} ->
        %{
          address: addr,
          signer_kind: "unknown",
          nonce: nil,
          public_key_exposed_onchain?: false,
          note: "RPC timeout while inspecting owner nonce/code; verify manually."
        }
    end)
  end

  defp probe_owner_exposure(address, block, chain_id, rpc_opts) do
    block_hex = "0x" <> Integer.to_string(block.number, 16)
    nonce = read_tx_count(address, block_hex, rpc_opts)
    code = read_optional_code(address, block, rpc_opts)
    classify_owner_exposure(address, code, nonce, chain_id)
  end

  defp classify_owner_exposure(address, "0xef0100" <> delegate, nonce, _chain_id)
       when byte_size(delegate) == 40 do
    %{
      address: address,
      signer_kind: "delegated_eoa",
      nonce: nonce,
      public_key_exposed_onchain?: true,
      note:
        "EIP-7702 delegated EOA (delegate 0x#{delegate}); root secp256k1 key exposed on-chain."
    }
  end

  defp classify_owner_exposure(address, "0x" <> body, nonce, _chain_id)
       when byte_size(body) > 0 do
    %{
      address: address,
      signer_kind: "contract",
      nonce: nonce,
      public_key_exposed_onchain?: false,
      note:
        "Smart-contract owner (nested Safe or ERC-1271); inspect separately for signer exposure."
    }
  end

  defp classify_owner_exposure(address, _code, nonce, chain_id)
       when is_integer(nonce) and nonce > 0 do
    %{
      address: address,
      signer_kind: "eoa",
      nonce: nonce,
      public_key_exposed_onchain?: true,
      note:
        "Nonce #{nonce} on chain #{chain_id}: secp256k1 public key permanently recoverable on-chain via ecrecover."
    }
  end

  defp classify_owner_exposure(address, _code, 0, chain_id) do
    %{
      address: address,
      signer_kind: "eoa",
      nonce: 0,
      public_key_exposed_onchain?: false,
      note:
        "Nonce 0 on chain #{chain_id}: public key hidden behind Keccak-256 on this chain (still verify no tx on other EVM chains or off-chain EIP-712 Safe approvals)."
    }
  end

  defp classify_owner_exposure(address, _code, _nonce, _chain_id) do
    %{
      address: address,
      signer_kind: "eoa",
      nonce: nil,
      public_key_exposed_onchain?: false,
      note: "Could not read outbound transaction count from RPC."
    }
  end

  defp read_tx_count(address, block_hex, rpc_opts) do
    case Rpc.request("eth_getTransactionCount", [address, block_hex], rpc_opts) do
      {:ok, "0x" <> hex} ->
        case Integer.parse(hex, 16) do
          {n, ""} -> n
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp read_optional_code(address, %{hash: hash}, rpc_opts) do
    case Rpc.request(
           "eth_getCode",
           [address, %{blockHash: hash, requireCanonical: true}],
           rpc_opts
         ) do
      {:ok, "0x" <> _ = code} -> String.downcase(code)
      _ -> "0x"
    end
  end

  defp read_storage_address(address, slot, %{hash: hash}, rpc_opts) do
    case Rpc.request(
           "eth_getStorageAt",
           [address, slot, %{blockHash: hash, requireCanonical: true}],
           rpc_opts
         ) do
      {:ok, "0x" <> hex} -> decode_slot_address(hex)
      _ -> nil
    end
  end

  defp decode_slot_address(hex) when byte_size(hex) >= 40 do
    addr = "0x" <> (hex |> String.slice(-40, 40) |> String.downcase())
    if addr == @zero_address, do: nil, else: addr
  end

  defp decode_slot_address(_hex), do: nil

  defp read_safe_modules(address, block, rpc_opts) do
    sentinel_word = String.pad_leading(String.trim_leading(@sentinel_address, "0x"), 64, "0")
    page_word = String.pad_leading(Integer.to_string(20, 16), 64, "0")
    calldata = @safe_modules_selector <> sentinel_word <> page_word

    case Rpc.call_raw(address, calldata, block, rpc_opts) do
      {:ok, bytes} ->
        case decode_modules_array(bytes) do
          {:ok, list} -> list
          :error -> []
        end

      _ ->
        []
    end
  end

  defp decode_address_array(<<offset::unsigned-big-256, _rest::binary>> = bytes)
       when offset == 32 and byte_size(bytes) >= 64 do
    <<_::binary-size(32), count::unsigned-big-256, tail::binary>> = bytes
    decode_n_addresses(tail, count)
  end

  defp decode_address_array(_bytes), do: :error

  defp decode_modules_array(
         <<offset::unsigned-big-256, _next::binary-size(32), _::binary>> = bytes
       )
       when offset == 64 and byte_size(bytes) >= 96 do
    <<_::binary-size(64), count::unsigned-big-256, tail::binary>> = bytes
    decode_n_addresses(tail, count)
  end

  defp decode_modules_array(_bytes), do: :error

  defp decode_n_addresses(_tail, 0), do: {:ok, []}

  defp decode_n_addresses(tail, count)
       when count > 0 and count <= 128 and byte_size(tail) >= count * 32 do
    addresses =
      for i <- 0..(count - 1)//1 do
        raw = :binary.part(tail, i * 32 + 12, 20)
        "0x" <> Base.encode16(raw, case: :lower)
      end
      |> Enum.reject(&(&1 == @zero_address))
      |> Enum.uniq()

    {:ok, addresses}
  end

  defp decode_n_addresses(_tail, _count), do: :error

  defp merge_live_overrides(observed, overrides, address, chain_id) do
    chain_name = Map.get(@chain_names, chain_id, "Chain #{chain_id}")
    manual_exposed = normalize_address_list(fetch_raw(overrides, :exposed_owners))
    merged_exposed = Enum.uniq(observed.exposed_owners ++ manual_exposed)

    default_label =
      case observed.safe_version do
        nil -> "Live #{chain_name} #{observed.classification} (#{short_addr(address)})"
        ver -> "Live #{chain_name} Safe v#{ver} (#{short_addr(address)})"
      end

    %{
      label: fetch_str(overrides, :label, default_label),
      address: address,
      chain_id: chain_id,
      classification: observed.classification,
      owner_addresses: observed.owner_addresses,
      threshold: observed.threshold,
      modules: observed.modules,
      guard: observed.guard,
      fallback_handler: observed.fallback_handler,
      exposed_owners: merged_exposed,
      upgrade_admin:
        observed.upgrade_admin || normalize_optional_address(fetch_raw(overrides, :upgrade_admin)),
      recovery_mode: fetch_str(overrides, :recovery_mode, "none"),
      app_auth_coupled?: truthy?(fetch_raw(overrides, :app_auth_coupled))
    }
  end

  defp attach_observation(report, observed, block, chain_id) do
    caveats = [
      "Nonce == 0 proves no outbound L1/L2 transaction on chain #{chain_id}; off-chain EIP-712 Safe approvals or transactions on other EVM chains can still expose the secp256k1 public key.",
      "Safe module and fallback-handler inner signers require inspecting each module contract address separately."
    ]

    caveats =
      if observed.owners_truncated?,
        do:
          caveats ++
            ["Only the first #{@max_owners_probed} owners were probed for transaction nonces."],
        else: caveats

    Map.put(report, :onchain_observation, %{
      live: true,
      chain_id: chain_id,
      chain_name: Map.get(@chain_names, chain_id, "Chain #{chain_id}"),
      block_number: block.number,
      block_hash: block.hash,
      block_timestamp: block.timestamp,
      bytecode_bytes: observed.bytecode_bytes,
      safe_version: observed.safe_version,
      safe_singleton: observed.safe_singleton,
      eip7702_delegate: observed.eip7702_delegate,
      eip1967_implementation: observed.eip1967_implementation,
      owner_exposure: observed.owner_exposure,
      caveats: caveats
    })
  end

  # --- Normalization ---

  defp normalize_input(input) do
    merged = merge_preset(input)
    classification = merged |> fetch_str(:classification, "supported_safe") |> String.downcase()
    recovery_mode = merged |> fetch_str(:recovery_mode, "human_multisig") |> String.downcase()
    address = normalize_optional_address(fetch_raw(merged, :address))
    owners = normalize_address_list(fetch_raw(merged, :owner_addresses))
    exposed = normalize_address_list(fetch_raw(merged, :exposed_owners))
    modules = normalize_address_list(fetch_raw(merged, :modules))
    threshold = normalize_int(fetch_raw(merged, :threshold), max(1, min(length(owners), 1)))
    chain_id = normalize_int(fetch_raw(merged, :chain_id), 8453)

    cond do
      classification not in @classifications ->
        {:error,
         "Unknown classification #{inspect(classification)}. Expected one of: #{Enum.join(@classifications, ", ")}."}

      recovery_mode not in @recovery_modes ->
        {:error,
         "Unknown recovery_mode #{inspect(recovery_mode)}. Expected one of: #{Enum.join(@recovery_modes, ", ")}."}

      address == :invalid ->
        {:error, "Invalid address format; expected 0x followed by 40 hex characters."}

      threshold < 0 or (owners != [] and threshold > length(owners)) ->
        {:error, "Threshold must be between 0 and the number of owners (#{length(owners)})."}

      true ->
        {:ok,
         %{
           label: fetch_str(merged, :label, "Custom Treasury Authority"),
           address: address,
           chain_id: chain_id,
           classification: classification,
           owner_addresses: owners,
           threshold: threshold,
           modules: modules,
           guard: normalize_optional_address(fetch_raw(merged, :guard)),
           fallback_handler: normalize_optional_address(fetch_raw(merged, :fallback_handler)),
           exposed_owners: exposed,
           upgrade_admin: normalize_optional_address(fetch_raw(merged, :upgrade_admin)),
           recovery_mode: recovery_mode,
           app_auth_coupled?: truthy?(fetch_raw(merged, :app_auth_coupled?))
         }}
    end
  end

  defp merge_preset(input) do
    case fetch_raw(input, :preset) do
      name when is_binary(name) and name != "" ->
        case preset(name) do
          nil -> input
          base -> Map.merge(base, stringify_drop_blank(input))
        end

      _ ->
        input
    end
  end

  defp stringify_drop_blank(input) do
    input
    |> Enum.reject(fn {_k, v} -> is_nil(v) or v == "" end)
    |> Map.new(fn {k, v} -> {to_atom_or_key(k), v} end)
  end

  @known_keys %{
    "label" => :label,
    "address" => :address,
    "chain_id" => :chain_id,
    "classification" => :classification,
    "owner_addresses" => :owner_addresses,
    "threshold" => :threshold,
    "modules" => :modules,
    "guard" => :guard,
    "fallback_handler" => :fallback_handler,
    "exposed_owners" => :exposed_owners,
    "upgrade_admin" => :upgrade_admin,
    "recovery_mode" => :recovery_mode,
    "app_auth_coupled" => :app_auth_coupled?,
    "app_auth_coupled?" => :app_auth_coupled?,
    "live" => :live
  }

  defp to_atom_or_key(key) when is_atom(key), do: key
  defp to_atom_or_key(key) when is_binary(key), do: Map.get(@known_keys, key, key)

  # --- Checks & Surfaces ---

  defp build_checks(cfg, quorum) do
    [
      classification_check(cfg.classification, quorum),
      exposed_quorum_check(quorum),
      modules_check(cfg.modules, cfg.guard),
      fallback_check(cfg.fallback_handler),
      upgrade_admin_check(cfg.upgrade_admin),
      app_auth_check(cfg.app_auth_coupled?),
      recovery_check(cfg.recovery_mode),
      l1_boundary_check(cfg.chain_id)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp classification_check("eoa", _q) do
    %{
      level: :fail,
      code: "single_eoa_authority",
      message:
        "Authority is a single EOA: one compromised secp256k1 key yields immediate total control with no multisig threshold or on-chain key rotation."
    }
  end

  defp classification_check("delegated_eoa", _q) do
    %{
      level: :fail,
      code: "delegated_eoa_authority",
      message:
        "Authority is an EIP-7702 delegated EOA: the underlying secp256k1 root key can still re-delegate or override contract logic."
    }
  end

  defp classification_check("safe_1_of_1", _q) do
    %{
      level: :warn,
      code: "safe_1_of_1_no_quorum",
      message:
        "1-of-1 Safe allows swapping the owner, but a single exposed secp256k1 key still grants immediate execution without co-signers."
    }
  end

  defp classification_check("supported_safe", %{owner_count: n, threshold: t}) when t >= 2 do
    %{
      level: :pass,
      code: "multisig_safe_quorum",
      message:
        "Safe multisig enforces a #{t}-of-#{n} quorum, enabling owner rotation and guard policies without migrating funds to a new address."
    }
  end

  defp classification_check(other, _q) do
    %{
      level: :warn,
      code: "non_standard_treasury_type",
      message:
        "Treasury classification is `#{other}`; verify owner rotation and emergency pause authority manually."
    }
  end

  defp exposed_quorum_check(%{
         compromise_quorum_reached?: true,
         exposed_owner_count: exp,
         threshold: t
       }) do
    %{
      level: :fail,
      code: "exposed_owners_meet_threshold",
      message:
        "#{exp} owner key(s) have exposed public keys (signed on-chain or hot), meeting or exceeding the #{t}-signature threshold. Rotate cold unexposed signers before any ECC break."
    }
  end

  defp exposed_quorum_check(%{migration_quorum_available?: true, unexposed_owner_count: unexp}) do
    %{
      level: :pass,
      code: "unexposed_rotation_quorum_ready",
      message:
        "#{unexp} unexposed owner key(s) remain available—enough to reach quorum and rotate compromised signers cleanly."
    }
  end

  defp exposed_quorum_check(%{owner_count: 0, threshold: 0}) do
    %{
      level: :warn,
      code: "no_enumerated_owners",
      message:
        "No Safe or Ownable signer list could be enumerated automatically; inspect custom contract admin roles manually."
    }
  end

  defp exposed_quorum_check(%{owner_count: n, exposed_owner_count: exp, threshold: t}) do
    %{
      level: :warn,
      code: "exposed_owners_below_rotation_margin",
      message:
        "#{exp} of #{n} owners are exposed against a #{t}-of-#{n} threshold: exposed keys do not meet quorum alone, but unexposed keys alone cannot rotate them without coordination."
    }
  end

  defp modules_check([], _guard), do: nil

  defp modules_check(modules, guard) do
    guard_note =
      if guard,
        do: "Guard #{short_addr(guard)} is set, but Safe modules bypass transaction guards.",
        else: "No Safe guard is configured."

    %{
      level: :warn,
      code: "safe_modules_enabled",
      message:
        "#{length(modules)} Safe module(s) enabled. Modules execute outside normal owner threshold checks; audit every module's signer authority. #{guard_note}"
    }
  end

  defp fallback_check(nil), do: nil

  defp fallback_check(handler) do
    %{
      level: :warn,
      code: "safe_fallback_handler_set",
      message:
        "Fallback handler #{short_addr(handler)} is configured; verify ERC-1271 signature validation does not accept retired keys."
    }
  end

  defp upgrade_admin_check(nil), do: nil

  defp upgrade_admin_check(admin) do
    %{
      level: :warn,
      code: "upgrade_admin_present",
      message:
        "Separate proxy/upgrade admin #{short_addr(admin)} exists. Ensure it sits behind a timelocked multisig, never a single hot EOA."
    }
  end

  defp app_auth_check(true) do
    %{
      level: :fail,
      code: "app_auth_coupled_to_wallet",
      message:
        "Off-chain agent authentication (SIWA / API signing) shares keys with on-chain treasury authority. Separate off-chain ML-DSA-65 identity from L1 wallet keys."
    }
  end

  defp app_auth_check(false) do
    %{
      level: :pass,
      code: "app_auth_decoupled",
      message: "Off-chain agent identity is decoupled from on-chain treasury signing keys."
    }
  end

  defp recovery_check("none") do
    %{
      level: :warn,
      code: "no_recovery_mode",
      message: "No out-of-band human multisig or timelock guardian recovery path is documented."
    }
  end

  defp recovery_check(mode) do
    %{
      level: :pass,
      code: "recovery_mode_configured",
      message: "Out-of-band recovery mode documented: `#{mode}`."
    }
  end

  defp l1_boundary_check(chain_id) do
    %{
      level: :pass,
      code: "l1_secp256k1_boundary_documented",
      message:
        "Embedded-firmware boundary recorded: chain #{chain_id} transaction settlement remains bound to secp256k1/ecrecover until protocol-level AA/PQC upgrades ship."
    }
  end

  defp build_surfaces(cfg) do
    [
      %{
        surface: "Owner & Threshold Policy",
        boundary: "mutable_in_contract",
        algorithm: "secp256k1 / ERC-1271",
        owner_controlled?: cfg.classification in ["supported_safe", "safe_1_of_1"],
        note: "Can rotate owners, raise threshold, or adopt ERC-4337/PQC validator modules."
      },
      %{
        surface: "Safe Modules & Guard",
        boundary: "mutable_in_contract",
        algorithm: "contract_logic",
        owner_controlled?: cfg.classification in ["supported_safe", "safe_1_of_1"],
        note:
          "#{length(cfg.modules)} module(s), guard #{if cfg.guard, do: "active", else: "none"}."
      },
      %{
        surface: "Off-Chain Agent Auth (SIWA / API)",
        boundary: "mutable_in_contract",
        algorithm: if(cfg.app_auth_coupled?, do: "coupled_secp256k1", else: "decoupled_siwa_v3"),
        owner_controlled?: true,
        note: "Upgradeable today to SIWA v3 hybrid ECC + ML-DSA-65 with human recovery."
      },
      %{
        surface: "Base / EVM L1 Transaction Execution",
        boundary: "embedded_firmware_l1_bound",
        algorithm: "secp256k1 (ecrecover)",
        owner_controlled?: false,
        note:
          "Immutable at the application layer on chain #{cfg.chain_id}; mitigate via cold unexposed signers, working-balance caps, and AA PQC verifiers as L1/L2 support matures."
      }
    ]
  end

  defp build_rehearsal_steps(cfg, quorum) do
    steps = []

    steps =
      if cfg.classification in ["eoa", "delegated_eoa", "safe_1_of_1"],
        do: steps ++ ["Migrate treasury & admin control to a >= 2-of-3 Safe multisig."],
        else: steps

    steps =
      if quorum.compromise_quorum_reached? or not quorum.migration_quorum_available?,
        do:
          steps ++
            [
              "Pre-provision cold, never-signed-on-chain owner keys so unexposed signers strictly outnumber threshold."
            ],
        else: steps

    steps =
      if cfg.app_auth_coupled?,
        do:
          steps ++
            [
              "Decouple off-chain agent auth (SIWA) from treasury keys and prepare ML-DSA-65 co-signing enrollment."
            ],
        else: steps

    steps =
      if cfg.modules != [],
        do:
          steps ++
            [
              "Audit every enabled Safe module and remove unused modules that bypass threshold and guard checks."
            ],
        else: steps

    steps ++
      [
        "Keep working balances small in hot execution contracts and rehearse an owner-rotation transaction on testnet/fork.",
        "Record this inventory's verification_digest alongside Patchbay's TLS & CBOM digests in your migration log."
      ]
  end

  defp compute_verdict(checks) do
    cond do
      Enum.any?(checks, &(&1.level == :fail)) -> :fail
      Enum.any?(checks, &(&1.level == :warn)) -> :warn
      true -> :pass
    end
  end

  # --- Input helpers ---

  defp fetch_raw(map, key) do
    case Map.fetch(map, key) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  defp fetch_str(map, key, default) do
    case fetch_raw(map, key) do
      val when is_binary(val) ->
        trimmed = String.trim(val)
        if trimmed == "", do: default, else: trimmed

      _ ->
        default
    end
  end

  defp normalize_int(val, _default) when is_integer(val), do: val

  defp normalize_int(val, default) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {int, ""} -> int
      _ -> default
    end
  end

  defp normalize_int(_val, default), do: default

  defp normalize_optional_address(nil), do: nil
  defp normalize_optional_address(""), do: nil

  defp normalize_optional_address(addr) when is_binary(addr) do
    down = addr |> String.trim() |> String.downcase()

    cond do
      down == "" or down == @zero_address -> nil
      Regex.match?(~r/\A0x[0-9a-f]{40}\z/, down) -> down
      true -> :invalid
    end
  end

  defp normalize_optional_address(_), do: :invalid

  defp normalize_address_list(list) when is_list(list) do
    list
    |> Enum.flat_map(fn item ->
      case normalize_optional_address(item) do
        addr when is_binary(addr) -> [addr]
        _ -> []
      end
    end)
    |> Enum.uniq()
  end

  defp normalize_address_list(text) when is_binary(text) do
    text
    |> String.split(~r/[\s,;]+/, trim: true)
    |> normalize_address_list()
  end

  defp normalize_address_list(_), do: []

  defp short_addr(<<"0x", a::binary-size(4), _rest::binary-size(32), b::binary-size(4)>>),
    do: "0x#{a}…#{b}"

  defp short_addr(other), do: other

  defp truthy?(true), do: true
  defp truthy?("true"), do: true
  defp truthy?("1"), do: true
  defp truthy?(_), do: false
end
