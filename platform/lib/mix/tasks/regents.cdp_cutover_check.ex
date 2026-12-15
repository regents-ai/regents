defmodule Mix.Tasks.Regents.CdpCutoverCheck do
  @moduledoc """
  Read-only Coinbase CDP Server Wallet v2 cutover readiness check.

  Verifies CDP API + Wallet Secret credential formatting and dry-run JWT
  generation, prints the public security posture for operational EVM roles,
  shows target contracts & required cutover env vars, and optionally performs
  read-only `--live` verification (`GET /platform/v2/evm/accounts/{address}` +
  Base `eth_getBalance`).

  Strictly read-only: never signs payloads, never broadcasts transactions, and
  never prints secrets, private keys, or generated JWTs.

  ## Usage

      mix regents.cdp_cutover_check
      mix regents.cdp_cutover_check --role patchbay_escrow
      mix regents.cdp_cutover_check --live
      mix regents.cdp_cutover_check --role autolaunch_finisher --live --rpc-url https://mainnet.base.org
  """

  use Boundary, top_level?: true, deps: [Regents.Chain]
  use Mix.Task

  alias Regents.Chain.{Address, Signer}
  alias Regents.Chain.Signer.CdpServerWallet

  @shortdoc "Read-only verification of Coinbase CDP Server Wallet cutover readiness"

  @default_base_rpc_url "https://base-rpc.publicnode.com"
  @min_recommended_gas_wei 1_000_000_000_000_000
  @rpc_timeout_ms 8_000

  @role_metadata %{
    autolaunch_finisher: %{
      env_prefix: "AUTOLAUNCH_FINISHER",
      needs_gas?: true,
      target_summary:
        "Autolaunch launchpad / Revstake strategy (migrate(address), migrate(uint256))",
      legacy_key_env: "AUTOLAUNCH_FINISHER_KEY"
    },
    keyfleet_presence_timer: %{
      env_prefix: "KEYFLEET_PRESENCE_TIMER",
      needs_gas?: true,
      target_summary: "Keyfleet fleet votes contracts (present(uint256[]))",
      legacy_key_env: "KEYFLEET_PRESENCE_TIMER_KEY"
    },
    patchbay_escrow: %{
      env_prefix: "PATCHBAY_ESCROW",
      needs_gas?: true,
      target_summary: "PatchbayEscrow (credit, release, refund, pushRevenue)",
      legacy_key_env: "OPERATOR_PRIVATE_KEY"
    },
    patchbay_fee_forward: %{
      env_prefix: "PATCHBAY_ESCROW",
      needs_gas?: true,
      target_summary:
        "Base USDC (approve) + RegentRevenueStaking (depositUSDC) [shares PATCHBAY_ESCROW wallet]",
      legacy_key_env: "OPERATOR_PRIVATE_KEY"
    },
    patchbay_offers_publisher: %{
      env_prefix: "PATCHBAY_OFFERS_PUBLISHER",
      needs_gas?: false,
      target_summary:
        "AgentOfferMarket EIP-712 EligibilityPermit (off-chain signature, no ETH gas required)",
      legacy_key_env: "PATCHBAY_OFFERS_PUBLISHER_KEY"
    }
  }

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")

    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [role: :string, live: :boolean, rpc_url: :string]
      )

    if invalid != [] or rest != [] do
      Mix.raise(
        "Unexpected arguments. Usage: mix regents.cdp_cutover_check [--role <role>] [--live] [--rpc-url <url>]"
      )
    end

    roles =
      case parse_role_filter(opts[:role]) do
        {:ok, list} -> list
        {:error, msg} -> Mix.raise(msg)
      end

    live? = Keyword.get(opts, :live, false)
    rpc_url = resolve_rpc_url(opts[:rpc_url])

    report = build_report(roles: roles, live?: live?, rpc_url: rpc_url)
    print_report(report)

    if live? and report.live_failures != [] do
      Mix.raise(
        "CDP cutover live check failed for #{length(report.live_failures)} role(s): " <>
          Enum.map_join(report.live_failures, ", ", fn {r, reason} ->
            "#{r} (#{inspect(reason)})"
          end)
      )
    end
  end

  @doc """
  Parses an optional `--role` CLI string into a validated list of operational EVM
  role atoms.
  """
  @spec parse_role_filter(String.t() | nil) :: {:ok, [atom()]} | {:error, String.t()}
  def parse_role_filter(nil), do: {:ok, Signer.operational_roles()}

  def parse_role_filter(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    case Enum.find(Signer.operational_roles(), &(Atom.to_string(&1) == trimmed)) do
      nil ->
        valid = Enum.map_join(Signer.operational_roles(), ", ", &Atom.to_string/1)
        {:error, "Unknown role #{inspect(raw)}. Expected one of: #{valid}"}

      role ->
        {:ok, [role]}
    end
  end

  @doc """
  Validates CDP credentials (`CDP_API_KEY_ID`, `CDP_API_KEY_SECRET`,
  `CDP_WALLET_SECRET`) and performs a dry-run JWT generation check for both
  `Authorization` and `X-Wallet-Auth`. Returns only non-secret metadata.
  """
  @spec check_cdp_credentials(keyword() | map()) ::
          {:ok, %{api_alg: String.t(), wallet_alg: String.t(), jwt_self_check: :passed}}
          | {:unconfigured, [atom()]}
          | {:error, atom()}
  def check_cdp_credentials(config) do
    missing =
      [
        {:api_key_id, get_opt(config, :api_key_id)},
        {:api_key_secret, get_opt(config, :api_key_secret)},
        {:wallet_secret, get_opt(config, :wallet_secret)}
      ]
      |> Enum.filter(fn {_k, v} -> not is_binary(v) or String.trim(v) == "" end)
      |> Enum.map(&elem(&1, 0))

    if missing == [:api_key_id, :api_key_secret, :wallet_secret] do
      {:unconfigured, missing}
    else
      with {:ok, creds} <- CdpServerWallet.validate_credentials(config),
           dry_path =
             "/platform/v2/evm/accounts/0x0000000000000000000000000000000000000001/sign/transaction",
           dry_body = CdpServerWallet.canonical_json(%{"dryRun" => true}),
           {:ok, headers} <-
             CdpServerWallet.build_auth_headers(
               creds,
               "POST",
               "api.cdp.coinbase.com",
               dry_path,
               dry_body
             ),
           :ok <- verify_dry_run_headers(headers) do
        {:ok,
         %{
           api_alg: alg_label(creds.api_key),
           wallet_alg: alg_label(creds.wallet_key),
           jwt_self_check: :passed
         }}
      end
    end
  end

  @doc """
  Builds a structured, strictly non-secret cutover readiness report for `opts`.

  Options:
    * `:roles` — list of role atoms (default: all `Signer.operational_roles/0`)
    * `:live?` — boolean; when `true`, performs read-only CDP `account_status/1`
      and Base `eth_getBalance` checks on any configured CDP address
    * `:rpc_url` — Base JSON-RPC URL for `--live` gas checks
    * `:cdp_config` — override global CDP credentials (useful in tests)
    * `:cdp_req_options` — Req options passed to `CdpServerWallet.account_status/1`
    * `:rpc_req_options` — Req options passed to `eth_getBalance`
  """
  @spec build_report(keyword()) :: map()
  def build_report(opts \\ []) do
    roles = Keyword.get(opts, :roles, Signer.operational_roles())
    live? = Keyword.get(opts, :live?, false)
    rpc_url = Keyword.get(opts, :rpc_url) || resolve_rpc_url(nil)

    cdp_config =
      Keyword.get_lazy(opts, :cdp_config, fn ->
        :regents
        |> Application.get_env(Regents.Chain.Signer, [])
        |> Keyword.get(:cdp, [])
      end)

    cdp_req_options = Keyword.get(opts, :cdp_req_options, [])
    rpc_req_options = Keyword.get(opts, :rpc_req_options, [])

    posture = Signer.posture()
    credentials = check_cdp_credentials(cdp_config)

    role_reports =
      Enum.map(roles, fn role ->
        meta = Map.fetch!(@role_metadata, role)
        role_posture = Map.fetch!(posture, role)
        cdp_address = resolve_role_cdp_address(role, meta.env_prefix)

        live_check =
          if live? and is_binary(cdp_address) do
            run_live_role_check(
              cdp_address,
              meta.needs_gas?,
              cdp_config,
              rpc_url,
              cdp_req_options,
              rpc_req_options
            )
          else
            :skipped
          end

        %{
          role: role,
          mode: role_posture.mode,
          configured?: role_posture.configured?,
          active_address: role_posture.address,
          cdp_address: cdp_address,
          policy_enforced?: role_posture.policy_enforced?,
          target_contract: configured_target_contract(role),
          target_summary: meta.target_summary,
          needs_gas?: meta.needs_gas?,
          cutover_env_vars: cutover_env_vars(meta.env_prefix),
          legacy_key_env: meta.legacy_key_env,
          live_check: live_check
        }
      end)

    live_failures =
      for %{role: role, live_check: {:error, reason}} <- role_reports do
        {role, reason}
      end

    %{
      credentials: credentials,
      live?: live?,
      rpc_host: safe_host(rpc_url),
      roles: role_reports,
      live_failures: live_failures
    }
  end

  @doc """
  Reads the wei balance of `address` on `rpc_url` via read-only `eth_getBalance`.
  """
  @spec fetch_eth_balance_wei(String.t(), String.t(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def fetch_eth_balance_wei(address, rpc_url, req_options \\ []) do
    case Address.normalize(address) do
      {:ok, normalized} -> request_balance(normalized, rpc_url, req_options)
      :error -> {:error, :invalid_address}
    end
  end

  defp request_balance(normalized, rpc_url, req_options) do
    payload = %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => "eth_getBalance",
      "params" => [normalized, "latest"]
    }

    req_opts =
      [
        json: payload,
        receive_timeout: @rpc_timeout_ms,
        connect_options: [timeout: 5_000],
        retry: false
      ]
      |> Keyword.merge(req_options)

    case RegentHttp.post(rpc_url, req_opts) do
      {:ok, %Req.Response{status: 200, body: %{"result" => "0x" <> hex}}} ->
        parse_balance(hex)

      {:ok, %Req.Response{status: 200, body: %{"error" => _}}} ->
        {:error, :rpc_error}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:rpc_http_error, status}}

      {:error, _reason} ->
        {:error, :rpc_unavailable}
    end
  end

  defp parse_balance(hex) do
    case Integer.parse(hex, 16) do
      {wei, ""} when wei >= 0 -> {:ok, wei}
      _invalid -> {:error, :invalid_balance_response}
    end
  end

  # --- Internal helpers ---

  defp run_live_role_check(
         cdp_address,
         needs_gas?,
         cdp_config,
         rpc_url,
         cdp_req_options,
         rpc_req_options
       ) do
    status_config =
      cdp_config
      |> Keyword.put(:cdp_address, cdp_address)
      |> Keyword.put(:req_options, cdp_req_options)

    with {:ok, account} <- CdpServerWallet.account_status(status_config) do
      balance =
        if needs_gas? do
          fetch_eth_balance_wei(cdp_address, rpc_url, rpc_req_options)
        else
          :not_required
        end

      gas_warning? =
        case balance do
          {:ok, wei} -> wei < @min_recommended_gas_wei
          _other -> false
        end

      {:ok,
       %{
         cdp_account: account,
         eth_balance: balance,
         gas_warning?: gas_warning?
       }}
    end
  end

  defp resolve_role_cdp_address(role, env_prefix) do
    from_config =
      role
      |> Signer.role_config()
      |> Keyword.get(:cdp_address)

    candidate = from_config || System.get_env("#{env_prefix}_CDP_ADDRESS")

    case Address.normalize(candidate) do
      {:ok, addr} -> addr
      :error -> nil
    end
  end

  defp configured_target_contract(:patchbay_escrow) do
    Application.get_env(:regents, :escrow, [])[:contract_address]
  end

  defp configured_target_contract(:patchbay_fee_forward) do
    Application.get_env(:regents, :assist, [])[:staking_contract_address]
  end

  defp configured_target_contract(:patchbay_offers_publisher) do
    Application.get_env(:regents, :"Elixir.Regents.Patchbay.Offers", [])[:market_address]
  end

  defp configured_target_contract(_dynamic), do: nil

  defp cutover_env_vars(env_prefix) do
    [
      "CDP_API_KEY_ID",
      "CDP_API_KEY_SECRET",
      "CDP_WALLET_SECRET",
      "#{env_prefix}_SIGNER_MODE=cdp",
      "#{env_prefix}_CDP_ADDRESS=0x..."
    ]
  end

  defp resolve_rpc_url(url) when is_binary(url) and url != "", do: String.trim(url)

  defp resolve_rpc_url(_) do
    Enum.find(
      [
        System.get_env("BASE_RPC_URL"),
        System.get_env("BASE_READ_RPC_URL"),
        Application.get_env(:regents, :base_read_rpc_url),
        @default_base_rpc_url
      ],
      &(is_binary(&1) and String.trim(&1) != "")
    )
    |> String.trim()
  end

  defp verify_dry_run_headers(headers) do
    header_map = Map.new(headers)

    with "Bearer " <> api_jwt <- header_map["authorization"],
         wallet_jwt when is_binary(wallet_jwt) <- header_map["x-wallet-auth"],
         3 <- length(String.split(api_jwt, ".")),
         3 <- length(String.split(wallet_jwt, ".")) do
      :ok
    else
      _invalid -> {:error, :jwt_generation_failed}
    end
  end

  defp alg_label({:ed25519, _}), do: "EdDSA"
  defp alg_label({:ecdsa_p256, _}), do: "ES256"

  defp safe_host(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) and host != "" -> host
      _ -> "unknown"
    end
  end

  defp get_opt(kw, key) when is_list(kw), do: Keyword.get(kw, key)
  defp get_opt(map, key) when is_map(map), do: Map.get(map, key)
  defp get_opt(_, _), do: nil

  defp print_report(report) do
    shell = Mix.shell()
    shell.info("=== Regents CDP Server Wallet Cutover Readiness (Read-Only) ===")

    case report.credentials do
      {:ok, %{api_alg: api_alg, wallet_alg: wallet_alg}} ->
        shell.info(
          "CDP credentials: OK (Authorization=#{api_alg}, X-Wallet-Auth=#{wallet_alg}, dry-run JWT self-check passed)"
        )

      {:unconfigured, _missing} ->
        shell.info(
          "CDP credentials: NOT SET (set CDP_API_KEY_ID, CDP_API_KEY_SECRET, CDP_WALLET_SECRET before cutover)"
        )

      {:error, reason} ->
        shell.info("CDP credentials: INVALID (#{inspect(reason)})")
    end

    if report.live? do
      shell.info("Live RPC host: #{report.rpc_host}")
    end

    Enum.each(report.roles, &print_role(shell, &1, report.live?))
  end

  defp print_role(shell, r, live?) do
    shell.info("")
    shell.info("[#{r.role}]")

    shell.info(
      "  mode:            #{r.mode} (configured: #{r.configured?}, policy_enforced: #{r.policy_enforced?})"
    )

    shell.info("  active_address:  #{r.active_address || "(none)"}")
    shell.info("  cdp_address:     #{r.cdp_address || "(unset)"}")
    shell.info("  target:          #{r.target_summary}")

    if r.target_contract do
      shell.info("  pinned_contract: #{r.target_contract}")
    end

    shell.info("  cutover_envs:    #{Enum.join(r.cutover_env_vars, ", ")}")
    shell.info("  retire_after:    #{r.legacy_key_env}")

    print_live_check(shell, r.live_check, live?)
  end

  defp print_live_check(shell, check, live?) do
    case check do
      :skipped ->
        if live? do
          shell.info("  live_check:      skipped (no CDP address configured for this role)")
        end

      {:ok, %{cdp_account: acct, eth_balance: bal, gas_warning?: warn?}} ->
        shell.info(
          "  cdp_account:     VERIFIED (name=#{acct.name || "unnamed"}, policies=#{length(acct.policies)})"
        )

        print_balance(shell, bal, warn?)

      {:error, reason} ->
        shell.info("  live_check:      FAILED (#{inspect(reason)})")
    end
  end

  defp print_balance(shell, bal, warn?) do
    case bal do
      :not_required ->
        shell.info("  base_eth_gas:    not required (off-chain EIP-712 signer)")

      {:ok, wei} ->
        eth = Float.round(wei / 1.0e18, 6)
        suffix = if warn?, do: " [LOW GAS: fund >= 0.001 ETH]", else: " [OK]"
        shell.info("  base_eth_gas:    #{eth} ETH (#{wei} wei)#{suffix}")

      {:error, reason} ->
        shell.info("  base_eth_gas:    unavailable (#{inspect(reason)})")
    end
  end
end
