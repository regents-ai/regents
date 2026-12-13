defmodule Regents.Siwa.LocalReadVerifier do
  @moduledoc """
  Cryptographically verified 60-second local read-lease verifier for SIWA `GET`
  and `HEAD` requests.

  Unlike an unverified receipt cache, every cached read STILL performs full
  per-request cryptographic verification locally:

    * **Classical (`ecc_only`)**: verifies the RFC 9421 signing base, covered
      components, timestamp window, receipt/authority binding, secp256k1
      `evm-eip191` signature recovery, and local single-use replay protection
      via `Siwa.RequestAuth.verify_leased_request/3`.
    * **SIWA v3 Post-Quantum (`hybrid_both` / `pq_only`)**: verifies exact
      receipt/header bindings, monotonic policy floor (never allowing downgrade
      below the enrolled policy), FIPS 204 `ML-DSA-65` (`sig2`) against the
      leased `pqPublicKey`, classical `evm-eip191` (`sig1`, for `hybrid_both`),
      and local single-use replay protection via `Siwa.HybridRequestAuth.verify_request/2`.
    * **Ash + AshOban policy/denylist enforcement**: checks the latest
      `Regents.Siwa.SiteLeasePolicy` snapshot synced from
      `GET /api/shared/siwa/lease-state`. Blocked subjects/humans are refused
      immediately with `403 agent_blocked`, and any `policy_version` drift
      evicts stale leases so the request falls back to remote `http-verify`.

  Writes (`POST`/`PUT`/`PATCH`/`DELETE`), smart-wallet signatures (`erc1271` /
  `erc6492`), expired leases, and misses ALWAYS return `:miss` so the caller
  falls through to remote `POST /api/shared/siwa/http-verify`.
  """

  use GenServer

  alias Elixir.Siwa.{Contract, ContractV3, HybridRequestAuth, PostQuantum, RequestAuth}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Siwa, as: SiwaDomain

  @leases_table :regents_siwa_read_leases
  @replays_table :regents_siwa_read_replays
  @policies_table :regents_siwa_policy_snapshots
  @policy_topic "siwa:lease_policy_snapshots"
  @max_lease_ms 60_000
  @max_leases 10_000
  @max_replays 50_000
  @negative_policy_ttl_ms 5_000
  @sweep_interval_ms 30_000

  @type refusal :: {pos_integer(), String.t(), String.t()}

  @doc "PubSub topic used to replicate SIWA site lease-policy snapshots across nodes."
  @spec policy_topic() :: String.t()
  def policy_topic, do: @policy_topic

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Stores a bounded (≤ 60s) read lease from a verified `http-verify` response
  for subsequent local cryptographic verification of `GET`/`HEAD` requests.

  Refuses to cache smart wallets or PQ policies missing a valid 1,952-byte
  `ML-DSA-65` public key bound to `pqKeyId`.
  """
  @spec cache_lease(map(), String.t(), String.t(), keyword()) :: :ok | :ignored
  def cache_lease(agent_data, receipt, authority, opts \\ [])
      when is_map(agent_data) and is_binary(receipt) and is_binary(authority) do
    now_ms = Keyword.get(opts, :now_ms, System.system_time(:millisecond))

    with true <- tables_ready?(),
         false <- agent_data["verificationMethod"] in ["erc1271", "erc6492"],
         {:ok, exp_ms} <- parse_lease_expiry(agent_data["leaseExpiresAt"], now_ms),
         {:ok, policy} <- parse_policy(agent_data["effectivePolicy"]),
         {:ok, pq_pub} <-
           decode_pq_public_key(policy, agent_data["pqPublicKey"], agent_data["pqKeyId"]),
         wallet when is_binary(wallet) and wallet != "" <- agent_data["walletAddress"],
         chain_id when is_integer(chain_id) and chain_id > 0 <- agent_data["chainId"],
         subject when is_binary(subject) and subject != "" <- agent_data["subject"],
         audience when is_binary(audience) and audience != "" <-
           get_in(agent_data, ["principal", "audience"]) || agent_data["audience"] do
      entry = %{
        receipt: receipt,
        authority: String.downcase(authority),
        audience: audience,
        subject: String.downcase(subject),
        wallet_address: wallet,
        key_id: agent_data["keyId"] || wallet,
        chain_id: chain_id,
        effective_policy: policy,
        pq_key_id: agent_data["pqKeyId"],
        pq_public_key: pq_pub,
        policy_version: agent_data["policyVersion"],
        until_ms: exp_ms,
        agent: agent_data
      }

      maybe_cap_leases(now_ms)
      :ets.insert(@leases_table, {{entry.audience, entry.authority, receipt}, entry})
      :ok
    else
      _ -> :ignored
    end
  end

  @doc """
  Updates the ETS policy/denylist snapshot from a `SiteLeasePolicy` Ash record
  and immediately evicts any cached lease for that audience whose
  `policy_version` is stale or whose subject/human is now blocked.
  """
  @spec put_policy_snapshot(map()) :: :ok
  def put_policy_snapshot(%{audience: audience} = record) when is_binary(audience) do
    if tables_ready?() do
      snapshot = %{
        audience: audience,
        policy_version: record.policy_version,
        require_pq_hybrid: record.require_pq_hybrid == true,
        require_agent_book: record.require_agent_book == true,
        require_erc8004: record.require_erc8004 == true,
        blocked_subjects:
          MapSet.new(
            record.blocked_subjects || [],
            &(to_string(&1) |> String.trim() |> String.downcase())
          ),
        blocked_humans:
          MapSet.new(
            record.blocked_humans || [],
            &(to_string(&1) |> String.trim() |> String.downcase())
          )
      }

      :ets.insert(@policies_table, {audience, snapshot})
      evict_stale_leases(audience, snapshot)
    end

    :ok
  end

  @doc "Clears all locally cached leases, replays, and policy snapshots (used in tests)."
  @spec clear!() :: :ok
  def clear! do
    if tables_ready?() do
      :ets.delete_all_objects(@leases_table)
      :ets.delete_all_objects(@replays_table)
      :ets.delete_all_objects(@policies_table)
    end

    :ok
  end

  @doc """
  Attempts full local cryptographic verification of a `GET`/`HEAD` request
  against a cached 60s lease and the Ash-synced `SiteLeasePolicy` snapshot.

  Returns:
    * `{:ok, agent_map}` (with `"verifiedLocally" => true`) on full cryptographic pass
    * `{:error, {status, code, message}}` when the request's signature, policy,
      replay state, or site denylist fails
    * `:miss` when the request is not a read, has a body, has no active lease,
      or the site's `policy_version` changed (caller must call remote `http-verify`)
  """
  @spec verify_leased_read(map(), String.t(), keyword()) ::
          {:ok, map()} | {:error, refusal()} | :miss
  def verify_leased_read(request, audience, opts \\ [])
      when is_map(request) and is_binary(audience) do
    method =
      request
      |> Map.get(:method, Map.get(request, "method", ""))
      |> to_string()
      |> String.upcase()

    body_digest = Map.get(request, :body_digest, Map.get(request, "body_digest"))

    if method not in ["GET", "HEAD"] or not is_nil(body_digest) or not tables_ready?() do
      :miss
    else
      do_verify_leased_read(request, method, audience, opts)
    end
  end

  defp do_verify_leased_read(request, method, audience, opts) do
    headers = normalize_headers(Map.get(request, :headers, Map.get(request, "headers", %{})))

    authority =
      request
      |> Map.get(:authority, Map.get(request, "authority", ""))
      |> to_string()
      |> String.downcase()

    path = request |> Map.get(:path, Map.get(request, "path", "/")) |> to_string()
    receipt = Map.get(headers, Contract.header_for("receipt"))
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    now_ms = DateTime.to_unix(now, :millisecond)
    tolerance = Keyword.get(opts, :signature_tolerance_seconds, 300)

    with true <- is_binary(receipt) and receipt != "",
         {:ok, entry} <- lookup_active_lease(audience, authority, receipt, now_ms),
         :ok <- maybe_evict_upgraded_pq(entry, headers),
         :ok <- enforce_policy_snapshot(entry, opts) do
      req = %{
        method: method,
        path: path,
        authority: authority,
        headers: headers,
        body_digest: nil
      }

      verify_cryptographically(entry, req, now, tolerance)
    else
      false -> :miss
      other -> other
    end
  end

  defp lookup_active_lease(audience, authority, receipt, now_ms) do
    key = {audience, authority, receipt}

    case :ets.lookup(@leases_table, key) do
      [{^key, %{audience: ^audience, until_ms: until_ms} = entry}] when now_ms < until_ms ->
        {:ok, entry}

      [{^key, %{until_ms: until_ms}}] when until_ms <= now_ms ->
        :ets.delete(@leases_table, key)
        :miss

      _other ->
        :miss
    end
  end

  defp maybe_evict_upgraded_pq(%{effective_policy: :ecc_only} = entry, headers) do
    if pq_headers_present?(headers) do
      :ets.delete(@leases_table, lease_key(entry))
      :miss
    else
      :ok
    end
  end

  defp maybe_evict_upgraded_pq(_entry, _headers), do: :ok

  defp lease_key(entry), do: {entry.audience, entry.authority, entry.receipt}

  defp enforce_policy_snapshot(entry, opts) do
    case load_policy_snapshot(entry.audience, opts) do
      nil -> :ok
      snapshot -> check_snapshot_rules(entry, snapshot)
    end
  end

  defp check_snapshot_rules(entry, snapshot) do
    with :ok <- check_denylist(entry, snapshot),
         :ok <- check_policy_version(entry, snapshot) do
      check_site_policy_gates(entry, snapshot)
    end
  end

  defp check_denylist(entry, snapshot) do
    human_id =
      case get_in(entry.agent, ["agentBook", "humanId"]) do
        id when is_binary(id) -> id |> String.trim() |> String.downcase()
        _ -> nil
      end

    blocked? =
      MapSet.member?(snapshot.blocked_subjects, entry.subject) or
        (is_binary(human_id) and MapSet.member?(snapshot.blocked_humans, human_id))

    if blocked? do
      :ets.delete(@leases_table, lease_key(entry))
      {:error, {403, "agent_blocked", "this agent is blocked by this site"}}
    else
      :ok
    end
  end

  defp check_policy_version(entry, snapshot) do
    drifted? =
      is_binary(snapshot.policy_version) and snapshot.policy_version != entry.policy_version

    if drifted? do
      :ets.delete(@leases_table, lease_key(entry))
      :miss
    else
      :ok
    end
  end

  defp check_site_policy_gates(entry, snapshot) do
    cond do
      snapshot.require_pq_hybrid and entry.effective_policy == :ecc_only ->
        {:error,
         {403, "site_policy_pq_required",
          "this site requires a SIWA v3 ML-DSA-65 post-quantum hybrid signature"}}

      snapshot.require_agent_book and is_nil(entry.agent["agentBook"]) ->
        {:error,
         {403, "site_policy_agent_book_required",
          "this site requires World AgentBook human backing"}}

      snapshot.require_erc8004 and is_nil(entry.agent["agentRegistration"]) ->
        {:error,
         {403, "site_policy_erc8004_required",
          "this site requires an active ERC-8004 agent registration"}}

      true ->
        :ok
    end
  end

  defp load_policy_snapshot(audience, opts) do
    now_ms = System.monotonic_time(:millisecond)

    case :ets.lookup(@policies_table, audience) do
      [{^audience, {:missing, cached_at}}] when now_ms - cached_at < @negative_policy_ttl_ms ->
        nil

      [{^audience, {:missing, _expired}}] ->
        maybe_load_policy_from_db(
          audience,
          Keyword.get(opts, :load_from_db?, auto_load_from_db?()),
          now_ms
        )

      [{^audience, snapshot}] ->
        snapshot

      [] ->
        maybe_load_policy_from_db(
          audience,
          Keyword.get(opts, :load_from_db?, auto_load_from_db?()),
          now_ms
        )
    end
  end

  defp auto_load_from_db? do
    not is_nil(Process.whereis(Regents.Repo)) and
      Regents.Repo.config()[:pool] != Ecto.Adapters.SQL.Sandbox
  rescue
    _ -> false
  end

  defp maybe_load_policy_from_db(_audience, false, _now_ms), do: nil

  defp maybe_load_policy_from_db(audience, true, now_ms) do
    with {:ok, record} <- SiwaDomain.get_site_lease_policy(audience, actor: %SystemActor{}),
         :ok <- put_policy_snapshot(record),
         [{^audience, snap}] when is_map(snap) <- :ets.lookup(@policies_table, audience) do
      snap
    else
      _ ->
        :ets.insert(@policies_table, {audience, {:missing, now_ms}})
        nil
    end
  rescue
    _ -> nil
  catch
    :exit, _ -> nil
  end

  defp verify_cryptographically(%{effective_policy: :ecc_only} = entry, req, now, tolerance) do
    lease = %{
      receipt: entry.receipt,
      claims: %{
        "sub" => entry.wallet_address,
        "key_id" => entry.key_id,
        "chain_id" => entry.chain_id,
        "aud" => entry.audience
      },
      authority: entry.authority,
      until_ms: entry.until_ms
    }

    case RequestAuth.verify_leased_request(req, lease,
           audience: entry.audience,
           now: now,
           signature_tolerance_seconds: tolerance,
           replay_store: &consume_local_replay/2
         ) do
      {:ok, _verified} ->
        {:ok, Map.put(entry.agent, "verifiedLocally", true)}

      {:error, :replay_store_full} ->
        :miss

      {:error, reason} ->
        {:error, map_error(reason)}
    end
  end

  defp verify_cryptographically(entry, req, now, tolerance) do
    with :ok <- verify_v3_header_bindings(req.headers, entry),
         {:ok, _verified} <-
           HybridRequestAuth.verify_request(
             Map.take(req, [:method, :path, :authority, :headers]),
             agent_policy: entry.effective_policy,
             high_water_policy: entry.effective_policy,
             pq_public_key: entry.pq_public_key,
             expected_pq_key_id: entry.pq_key_id,
             expected_wallet: entry.wallet_address,
             expected_chain_id: entry.chain_id,
             authorities: [entry.authority],
             now: now,
             signature_tolerance_seconds: tolerance,
             replay_store: &consume_local_replay/2
           ) do
      {:ok, Map.put(entry.agent, "verifiedLocally", true)}
    else
      {:error, :replay_store_full} ->
        :miss

      {:error, reason} ->
        {:error, map_error(reason)}
    end
  end

  defp verify_v3_header_bindings(headers, entry) do
    wallet = Map.get(headers, Contract.header_for("wallet_address"))
    key_id = Map.get(headers, Contract.header_for("key_id"))
    chain = Map.get(headers, Contract.header_for("chain_id"))

    cond do
      not same_ci?(wallet, entry.wallet_address) ->
        {:error, :receipt_binding_mismatch}

      not same_ci?(key_id, entry.key_id) ->
        {:error, :receipt_binding_mismatch}

      Integer.to_string(entry.chain_id) != to_string(chain) ->
        {:error, :chain_binding_mismatch}

      true ->
        :ok
    end
  end

  # Never wipe unexpired replay markers: sweep expired entries first, and if the
  # local replay store is still saturated, fail closed to remote `http-verify`
  # (`:replay_store_full` -> `:miss`) rather than allowing signature replay.
  defp consume_local_replay(replay_key, expires_unix_seconds) do
    now_s = System.system_time(:second)

    case :ets.lookup(@replays_table, replay_key) do
      [{^replay_key, exp}] when exp > now_s ->
        {:error, :replayed_request}

      [{^replay_key, exp}] ->
        :ets.match_delete(@replays_table, {replay_key, exp})
        insert_fresh_replay(replay_key, expires_unix_seconds, now_s)

      [] ->
        insert_fresh_replay(replay_key, expires_unix_seconds, now_s)
    end
  end

  defp insert_fresh_replay(replay_key, expires_unix_seconds, now_s) do
    with :ok <- ensure_replay_capacity(now_s) do
      case :ets.insert_new(@replays_table, {replay_key, expires_unix_seconds}) do
        true -> :ok
        false -> {:error, :replayed_request}
      end
    end
  end

  defp ensure_replay_capacity(now_s) do
    if :ets.info(@replays_table, :size) < @max_replays do
      :ok
    else
      :ets.select_delete(@replays_table, [{{:_, :"$1"}, [{:"=<", :"$1", now_s}], [true]}])

      if :ets.info(@replays_table, :size) < @max_replays,
        do: :ok,
        else: {:error, :replay_store_full}
    end
  end

  defp map_error(reason) do
    case ContractV3.refusal(reason) do
      nil -> {401, "signature_invalid", "signature does not match wallet"}
      refusal -> refusal
    end
  end

  defp pq_headers_present?(headers) do
    Map.has_key?(headers, ContractV3.pq_key_id_header()) or
      String.contains?(Map.get(headers, Contract.signature_input_header(), ""), "sig2=") or
      String.contains?(Map.get(headers, Contract.signature_header(), ""), "sig2=")
  end

  defp parse_lease_expiry(iso, now_ms) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, _offset} ->
        exp_ms = min(DateTime.to_unix(dt, :millisecond), now_ms + @max_lease_ms)
        if exp_ms > now_ms, do: {:ok, exp_ms}, else: :error

      _ ->
        :error
    end
  end

  defp parse_lease_expiry(_, _), do: :error

  defp parse_policy("ecc_only"), do: {:ok, :ecc_only}
  defp parse_policy(nil), do: {:ok, :ecc_only}
  defp parse_policy("hybrid_both"), do: {:ok, :hybrid_both}
  defp parse_policy("pq_only"), do: {:ok, :pq_only}
  defp parse_policy(_), do: :error

  defp decode_pq_public_key(:ecc_only, _pub_b64, _pq_key_id), do: {:ok, nil}

  defp decode_pq_public_key(_pq_policy, pub_b64, pq_key_id)
       when is_binary(pub_b64) and is_binary(pq_key_id) do
    with {:ok, raw_pub} <- Base.url_decode64(pub_b64, padding: false),
         :ok <- PostQuantum.validate_public_key(raw_pub),
         true <- PostQuantum.key_id(raw_pub) == pq_key_id do
      {:ok, raw_pub}
    else
      _ -> :error
    end
  end

  defp decode_pq_public_key(_, _, _), do: :error

  defp normalize_headers(headers) when is_map(headers) do
    Map.new(headers, fn {k, v} -> {String.downcase(to_string(k)), String.trim(to_string(v))} end)
  end

  defp same_ci?(a, b) when is_binary(a) and is_binary(b),
    do: String.downcase(a) == String.downcase(b)

  defp same_ci?(_, _), do: false

  defp tables_ready? do
    :ets.whereis(@leases_table) != :undefined and
      :ets.whereis(@replays_table) != :undefined and
      :ets.whereis(@policies_table) != :undefined
  end

  defp maybe_cap_leases(now_ms) do
    if :ets.info(@leases_table, :size) >= @max_leases do
      :ets.select_delete(@leases_table, [
        {{:_, %{until_ms: :"$1"}}, [{:"=<", :"$1", now_ms}], [true]}
      ])

      if :ets.info(@leases_table, :size) >= @max_leases do
        :ets.delete_all_objects(@leases_table)
      end
    end
  end

  defp evict_stale_leases(audience, snapshot) do
    stale_keys =
      :ets.foldl(
        fn {key, entry}, acc ->
          stale? =
            entry.audience == audience and
              (MapSet.member?(snapshot.blocked_subjects, entry.subject) or
                 (is_binary(snapshot.policy_version) and
                    snapshot.policy_version != entry.policy_version))

          if stale?, do: [key | acc], else: acc
        end,
        [],
        @leases_table
      )

    Enum.each(stale_keys, &:ets.delete(@leases_table, &1))
  end

  # --- GenServer lifecycle ---

  @impl true
  def init(_opts) do
    :ets.new(@leases_table, [:named_table, :public, :set, read_concurrency: true])
    :ets.new(@replays_table, [:named_table, :public, :set, write_concurrency: true])
    :ets.new(@policies_table, [:named_table, :public, :set, read_concurrency: true])

    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.subscribe(Regents.PubSub, @policy_topic)
    end

    schedule_sweep()
    {:ok, %{}}
  end

  @impl true
  def handle_info({:siwa_policy_snapshot, record}, state) when is_map(record) do
    put_policy_snapshot(record)
    {:noreply, state}
  end

  @impl true
  def handle_info(:sweep, state) do
    now_ms = System.system_time(:millisecond)
    now_s = div(now_ms, 1_000)

    :ets.select_delete(@leases_table, [
      {{:_, %{until_ms: :"$1"}}, [{:"=<", :"$1", now_ms}], [true]}
    ])

    :ets.select_delete(@replays_table, [{{:_, :"$1"}, [{:"=<", :"$1", now_s}], [true]}])

    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_interval_ms)
end
