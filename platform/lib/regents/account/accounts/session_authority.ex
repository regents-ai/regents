defmodule Regents.Account.Accounts.SessionAuthority do
  @moduledoc """
  The durable authority behind one browser session lineage.

  The signed cookie carries only a random 32-byte lineage, its generation and
  the socket topic that the lineage alone determines. It never carries an
  account: identity comes from the locked row, so no browser can assert who it
  is. The row is keyed by the SHA-256 digest of the lineage, so a database
  reader can never rebuild a usable cookie.

  `/auth/csrf` commits an unbound generation-zero row that confers nothing until
  a verified sign-in binds it, and first bind and every same-account refresh
  advance the generation exactly once, so the cookie that carried the previous
  generation is stale for every later request and mount. Revocation is terminal,
  and a sign-in lapses 30 days after it was made: refreshes keep it current until
  then, never beyond.

  Every transition runs inside one transaction that inserts the operation's row
  when it is absent, locks it `FOR UPDATE`, and applies at most one legal
  change, so the absent-row race and the present-row race serialize identically.
  Provider verification, broadcasts, cookie writes and responses stay outside
  that lock.
  """

  use Ash.Resource,
    domain: Regents.Account.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.VerifiedSession
  alias Regents.Account.Actors.{Human, System}
  alias Regents.{EtsOwner, Repo}

  @actor %System{}
  @lineage_bytes 32
  @maximum_generation 9_223_372_036_854_775_807
  @topic_prefix "session_authority:"
  @sign_in_days 30
  @canonical_keys ["session_lineage", "session_generation", "live_socket_id"]
  @lease_cache :regents_session_lease_cache
  @default_lease_cache_ttl_ms 5_000
  @max_lease_cache_entries 4_096

  @typedoc "Everything a browser carries. There is no account here by design."
  @type claim :: %{lineage: String.t(), generation: non_neg_integer()}

  postgres do
    table "session_authorities"
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:generation, "session_authorities_generation_nonnegative",
        check: "generation >= 0",
        message: "generation must be nonnegative"
      )
    end

    references do
      reference(:human_account, on_delete: :restrict)
    end

    custom_indexes do
      index(["human_account_id"],
        name: "session_authorities_active_human_index",
        where: "revoked_at IS NULL"
      )
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :lineage_digest, :binary, allow_nil?: false, sensitive?: true
    attribute :generation, :integer, allow_nil?: false, default: 0, constraints: [min: 0]
    attribute :revoked_at, :utc_datetime_usec
    # When a verified sign-in bound this lineage to its account.
    attribute :signed_in_at, :utc_datetime_usec
    timestamps()
  end

  relationships do
    belongs_to :human_account, Regents.Account.Accounts.HumanAccount do
      attribute_type :integer
    end
  end

  identities do
    identity :unique_lineage_digest, [:lineage_digest]
  end

  actions do
    # The primary read is what an atomic update re-reads the locked row through.
    defaults [:read]

    read :by_lineage_digest do
      get? true
      argument :lineage_digest, :binary, allow_nil?: false
      filter expr(lineage_digest == ^arg(:lineage_digest))
    end

    create :mint do
      accept []
      argument :lineage_digest, :binary, allow_nil?: false
      change set_attribute(:lineage_digest, arg(:lineage_digest))
    end

    update :bind do
      accept []
      argument :account_id, :integer, allow_nil?: false
      validate absent([:revoked_at, :human_account_id])
      validate attribute_equals(:generation, 0)
      change set_attribute(:human_account_id, arg(:account_id))
      change set_attribute(:signed_in_at, &DateTime.utc_now/0)
      change atomic_update(:generation, expr(generation + 1))
    end

    # Refresh cannot name an account, so a bound lineage can never change one.
    update :advance do
      accept []
      validate absent(:revoked_at)
      validate present([:human_account_id, :signed_in_at])
      validate compare(:generation, less_than: @maximum_generation)
      validate compare(:signed_in_at, greater_than: &__MODULE__.lapse_cutoff/0)
      change atomic_update(:generation, expr(generation + 1))
    end

    update :revoke do
      accept []
      validate absent(:revoked_at)
      change set_attribute(:revoked_at, &DateTime.utc_now/0)
    end
  end

  policies do
    policy always() do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  @doc """
  The claim `session` carries, or `nil` when it carries none the server minted.

  Every canonical field must be present and internally consistent: the lineage
  is the exact unpadded base64url encoding of 32 bytes, the generation is inside
  the column's range, and the signed socket topic is the one this lineage
  determines. Anything else is malformed, never a weaker claim.

  Where the site only reads (`Regents.read_only?/0`) nobody is signed in: every
  session carries no claim and none is read, so no request or mount reads these
  rows or an account.
  """
  @spec claim(map() | nil) :: claim() | nil
  def claim(session), do: if(Regents.read_only?(), do: nil, else: minted(session))

  defp minted(%{
         "session_lineage" => lineage,
         "session_generation" => generation,
         "live_socket_id" => socket_topic
       })
       when is_binary(lineage) and is_integer(generation) and generation >= 0 and
              generation <= @maximum_generation do
    with true <- canonical_lineage?(lineage),
         ^socket_topic <- topic(lineage) do
      %{lineage: lineage, generation: generation}
    else
      _malformed -> nil
    end
  end

  defp minted(_session), do: nil

  @doc """
  Whether `session` is trying to carry a claim at all.

  A session holding any canonical field is making an authority statement, so a
  malformed one is refused rather than read as the absence of a claim. Where the
  site only reads, no session makes one (`claim/1`).
  """
  @spec claim_shaped?(map() | nil) :: boolean()
  def claim_shaped?(session) when is_map(session),
    do: not Regents.read_only?() and Enum.any?(@canonical_keys, &Map.has_key?(session, &1))

  def claim_shaped?(_session), do: false

  @doc "The canonical claim fields, and only those, that a response restores."
  @spec session(claim()) :: %{String.t() => term()}
  def session(%{lineage: lineage, generation: generation}),
    do: %{
      "session_lineage" => lineage,
      "session_generation" => generation,
      "live_socket_id" => topic(lineage)
    }

  @doc "Commits one unbound generation-zero lineage for a browser that carries none."
  @spec bootstrap() :: claim()
  def bootstrap do
    lineage = @lineage_bytes |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

    __MODULE__
    |> Ash.Changeset.for_create(:mint, %{lineage_digest: digest(lineage)}, actor: @actor)
    |> Ash.create!()

    %{lineage: lineage, generation: 0}
  end

  @doc """
  The exact-claim decision every request and connected mount resolves through.

  `{:ok, nil}` is a valid claim bound to no account; only `{:ok, account_id}`
  confers one, and that account is read from the row rather than the cookie.
  """
  @spec exact(claim() | nil) :: {:ok, integer() | nil} | {:error, :superseded | :reset}
  def exact(%{lineage: lineage, generation: generation} = claim)
      when is_binary(lineage) and is_integer(generation) and generation >= 0 and
             generation <= @maximum_generation do
    row = lineage |> digest() |> row()

    case state(row, claim) do
      :exact -> {:ok, row.human_account_id}
      :ensurable -> {:ok, nil}
      other -> {:error, other}
    end
  end

  def exact(_claim), do: {:error, :reset}

  @doc """
  The `/auth/csrf` state matrix.

  A generation-zero claim whose row is absent is atomically ensured; a claim
  above generation zero whose row is absent fails closed and reports the
  invariant breach without the lineage that would identify the browser.
  """
  @spec renew(claim() | nil) :: {:bootstrap | :current, claim()} | {:error, :superseded | :reset}
  def renew(%{lineage: lineage, generation: generation} = claim)
      when is_binary(lineage) and is_integer(generation) and generation >= 0 and
             generation <= @maximum_generation do
    case locked(claim, &{state(&1, claim), &1}) do
      {:exact, row} -> {:current, claim_at(lineage, row)}
      {:superseded, _row} -> {:error, :superseded}
      {:reset, nil} -> absent_row_breach(generation)
      {:reset, _row} -> {:error, :reset}
    end
  end

  def renew(_claim), do: {:bootstrap, bootstrap()}

  @doc """
  The one serialized transition a verified sign-in performs.

  An exact unbound claim binds to the verified account and an exact same-account
  claim refreshes, each advancing the generation once; the returned transition,
  not any cookie value, says which happened. A different account is a two-step
  cutover: the old lineage is revoked here and a replacement is only ever bound
  by a later request.
  """
  @spec sign_in(claim() | nil, integer()) ::
          {:ok, :bind | :refresh, claim()}
          | {:switch, String.t()}
          | {:error, :superseded | :reset}
  def sign_in(%{lineage: lineage, generation: generation} = claim, account_id)
      when is_binary(lineage) and is_integer(generation) and generation >= 0 and
             generation <= @maximum_generation and is_integer(account_id) do
    result =
      locked(claim, fn row ->
        case state(row, claim) do
          :exact -> transition(row, lineage, account_id)
          other -> {:error, other}
        end
      end)

    sync_sign_in_cache(result, lineage)
    result
  end

  def sign_in(_claim, _account_id), do: {:error, :reset}

  defp sync_sign_in_cache({:switch, _topic}, lineage), do: invalidate_lineage(lineage)
  defp sync_sign_in_cache({:error, :reset}, lineage), do: invalidate_lineage(lineage)
  defp sync_sign_in_cache({:ok, _transition, _new_claim}, lineage), do: evict_lineage(lineage)
  defp sync_sign_in_cache(_other, _lineage), do: :ok

  @doc """
  Revokes a lineage terminally and idempotently, keeping the first revocation.

  Logout accepts any integrity-valid lineage, including one whose generation a
  concurrent refresh has already superseded, and ensures the row when a browser
  presents a lineage this node has never seen.
  """
  @spec revoke(claim() | nil) :: String.t() | nil
  def revoke(%{lineage: lineage}) when is_binary(lineage) do
    digest = digest(lineage)

    {:ok, _revoked} =
      Ash.transact(__MODULE__, fn ->
        ensure(digest, DateTime.utc_now())
        digest |> lock() |> revoke!()
      end)

    invalidate_lineage(lineage)
    topic(lineage)
  end

  def revoke(_claim), do: nil

  @doc """
  The lineage and verified account an exactly current claim resolves to.

  `{nil, nil}` means the claim itself is not current; `{lineage, nil}` means it
  is current but confers no verified account.
  """
  @spec resolve(claim() | nil) :: {String.t() | nil, Ash.Resource.record() | nil}
  def resolve(claim) do
    case exact(claim) do
      {:ok, account_id} -> {claim.lineage, verified(account_id)}
      {:error, _lifecycle} -> {nil, nil}
    end
  end

  @doc """
  The verified account a mounted lease still resolves to, or `nil`.

  A same-account refresh advances the generation beneath a mounted socket, so a
  lease revalidates the lineage, its account, its revocation and the account's
  provider evidence rather than the generation it mounted with. Valid reads are
  cached briefly in ETS (`read_concurrency: true`) and immediately evicted on
  revocation, account switch, or account evidence change.
  """
  @spec leased_account(String.t(), integer()) :: Ash.Resource.record() | nil
  def leased_account(lineage, account_id) when is_binary(lineage) and is_integer(account_id) do
    digest = digest(lineage)

    case cached_lease(digest, account_id) do
      {:hit, account} ->
        account

      :miss ->
        epoch_before = lease_cache_epoch()
        row = row(digest)

        with true <- current?(row, account_id),
             %{} = account <- verified(account_id) do
          put_cached_lease(digest, account_id, row, account, epoch_before)
          account
        else
          _lapsed ->
            evict_lease(digest, account_id)
            nil
        end
    end
  end

  def leased_account(_lineage, _account_id), do: nil

  @doc """
  Evicts every cached lease for `lineage` and broadcasts instant revocation on
  `topic(lineage)` so subscribed LiveViews lapse without waiting for cache TTL.
  """
  @spec invalidate_lineage(String.t()) :: :ok
  def invalidate_lineage(lineage) when is_binary(lineage) do
    evict_lineage(lineage)
    broadcast_revoked(topic(lineage))
  end

  @doc "Evicts every cached lease for `account_id` after account or wallet evidence changes."
  @spec invalidate_account(integer()) :: :ok
  def invalidate_account(account_id) when is_integer(account_id) do
    tid = ensure_lease_cache_table()
    bump_lease_cache_epoch(tid)
    :ets.match_delete(tid, {{:_, account_id}, :_, :_})
    :ok
  end

  @doc """
  The id of the sign-in `lineage` carries while it is current for `account_id`,
  or `nil`. A product that must see the sign-in end later keeps the id, never
  the lineage, and asks `signed_in/2` with it. It does not check the generation number.
  """
  @spec current_id(String.t(), integer()) :: String.t() | nil
  def current_id(lineage, account_id) when is_binary(lineage) and is_integer(account_id) do
    row = lineage |> digest() |> row()
    if current?(row, account_id), do: row.id
  end

  def current_id(_lineage, _account_id), do: nil

  @doc """
  The verified account the sign-in with this id still resolves to, with the
  topic its sign-out is announced on and when it lapses (`{account, topic,
  ends_at}`), or `nil` once it is signed out, switched to another account or
  lapsed, and for an id that is not a UUID. It does not check the generation number.
  """
  @spec signed_in(String.t(), integer()) ::
          {Ash.Resource.record(), String.t(), DateTime.t()} | nil
  def signed_in(id, account_id) when is_binary(id) and is_integer(account_id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         row =
           __MODULE__
           |> Ash.Query.for_read(:read, %{}, actor: @actor)
           |> Ash.Query.filter(id == ^id)
           |> Ash.read_one!(),
         true <- current?(row, account_id),
         %{} = account <- verified(account_id) do
      {account, digest_topic(row.lineage_digest),
       DateTime.add(row.signed_in_at, @sign_in_days, :day)}
    else
      _signed_out -> nil
    end
  end

  def signed_in(_id, _account_id), do: nil

  @doc "The deterministic, lineage-stable topic every socket for a lineage mounts on."
  @spec topic(String.t()) :: String.t()
  def topic(lineage) when is_binary(lineage), do: lineage |> digest() |> digest_topic()

  @doc "Runs `callback` inside a transaction while `claim` is still the exact live authority."
  def transact_exact(%{lineage: lineage, generation: generation} = claim, callback)
      when is_binary(lineage) and is_integer(generation) and generation >= 0 and
             generation <= @maximum_generation,
      do: guarded(lineage, &(state(&1, claim) == :exact), callback)

  def transact_exact(_claim, _callback), do: {:error, :stale_authority}

  @doc "Runs `callback` inside a transaction while `lineage` is still leased to `account_id`."
  def transact_lease(lineage, account_id, callback)
      when is_binary(lineage) and is_integer(account_id),
      do: guarded(lineage, &current?(&1, account_id), callback)

  def transact_lease(_lineage, _account_id, _callback), do: {:error, :stale_authority}

  defp guarded(lineage, ok?, callback) do
    Repo.transaction(fn ->
      with %{} = row <- lineage |> digest() |> lock(),
           true <- ok?.(row),
           %{} = account <- verified(row.human_account_id) do
        run_guarded_callback(callback, account)
      else
        _lapsed -> Repo.rollback(:stale_authority)
      end
    end)
  end

  defp run_guarded_callback(callback, account) do
    case callback.(account) do
      {:ok, value} -> value
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp digest_topic(digest), do: @topic_prefix <> Base.url_encode64(digest, padding: false)

  # A sign-in bound to the account, neither revoked nor lapsed.
  defp current?(row, account_id),
    do:
      match?(%{revoked_at: nil, human_account_id: ^account_id, signed_in_at: %DateTime{}}, row) and
        not lapsed?(row)

  # The four states an integrity-valid claim can hold against its row. A claim
  # ahead of its row, or above generation zero without one, is unrecoverable
  # rather than merely superseded, and so is a sign-in that has lapsed.
  defp state(nil, %{generation: 0}), do: :ensurable
  defp state(nil, _claim), do: :reset
  defp state(%{revoked_at: revoked_at}, _claim) when not is_nil(revoked_at), do: :reset
  defp state(row, claim), do: if(lapsed?(row), do: :reset, else: generation_state(row, claim))

  defp generation_state(%{generation: generation}, %{generation: generation}), do: :exact

  defp generation_state(%{generation: generation}, %{generation: claimed})
       when claimed < generation,
       do: :superseded

  defp generation_state(_row, _claim), do: :reset

  defp lapsed?(%{signed_in_at: %DateTime{} = signed_in_at}),
    do: DateTime.diff(DateTime.utc_now(), signed_in_at, :day) >= @sign_in_days

  defp lapsed?(%{human_account_id: id}) when not is_nil(id), do: true
  defp lapsed?(_unbound), do: false

  @doc false
  def lapse_cutoff, do: DateTime.add(DateTime.utc_now(), -@sign_in_days, :day)

  # Exhaustion is terminal rather than wrapping: the lineage is revoked and the
  # browser bootstraps a fresh one.
  defp transition(%{generation: @maximum_generation} = row, _lineage, _account_id) do
    revoke!(row)
    {:error, :reset}
  end

  defp transition(%{human_account_id: nil} = row, lineage, account_id),
    do: {:ok, :bind, mutate(row, lineage, %{account_id: account_id}, :bind)}

  defp transition(%{human_account_id: account_id} = row, lineage, account_id),
    do: {:ok, :refresh, mutate(row, lineage, %{}, :advance)}

  defp transition(row, lineage, _other_account_id) do
    revoke!(row)
    {:switch, topic(lineage)}
  end

  defp mutate(row, lineage, input, action) do
    row
    |> Ash.Changeset.for_update(action, input, actor: @actor)
    |> Ash.update!()
    |> then(&claim_at(lineage, &1))
  end

  defp revoke!(%{revoked_at: nil} = row) do
    revoked =
      row
      |> Ash.Changeset.for_update(:revoke, %{}, actor: @actor)
      |> Ash.update!()

    # The separate notebook gateway shares the database, not this node's PubSub.
    # PostgreSQL delivers this notice only after the revocation commits.
    Repo.query!("SELECT pg_notify($1, 'revoked')", [digest_topic(row.lineage_digest)])
    revoked
  end

  defp revoke!(terminal), do: terminal

  # Bind and refresh may ensure the unbound generation-zero row the claim names,
  # so the absent-row order of a race takes the same lock as the present-row one.
  # A refused transition still commits what it wrote (the seeded row, a
  # revocation), so its answer is wrapped: `Ash.transact/2` rolls back an
  # `{:error, _}` returned as is.
  defp locked(%{lineage: lineage, generation: generation}, callback) do
    digest = digest(lineage)

    {:ok, {:committed, result}} =
      Ash.transact(__MODULE__, fn ->
        if generation == 0, do: ensure(digest, nil)
        {:committed, digest |> lock() |> callback.()}
      end)

    result
  end

  defp ensure(digest, revoked_at) do
    now = DateTime.utc_now()

    # Ash is bypassed here on purpose: this is the unconditional, idempotent seed
    # of a row that confers nothing until a locked transition binds it, and the
    # loser of a concurrent seed has to fall through to that lock silently rather
    # than raise. `on_conflict: :nothing` against the lineage-digest index is the
    # whole behaviour, so there is no change, policy or notification to run.
    Repo.insert_all(
      __MODULE__,
      [
        %{
          id: Ash.UUID.generate(),
          lineage_digest: digest,
          generation: 0,
          revoked_at: revoked_at,
          inserted_at: now,
          updated_at: now
        }
      ],
      on_conflict: :nothing,
      conflict_target: :lineage_digest
    )
  end

  defp lock(digest),
    do: digest |> lookup() |> Ash.Query.lock(:for_update) |> Ash.read_one!()

  defp row(digest), do: digest |> lookup() |> Ash.read_one!()

  defp lookup(digest),
    do:
      Ash.Query.for_read(__MODULE__, :by_lineage_digest, %{lineage_digest: digest}, actor: @actor)

  defp verified(nil), do: nil

  defp verified(account_id) do
    with {:ok, account} when not is_nil(account) <-
           Accounts.get_human_account(account_id,
             actor: %Human{human_account_id: account_id}
           ),
         true <- VerifiedSession.current?(account) do
      account
    else
      _lapsed -> nil
    end
  end

  defp canonical_lineage?(lineage) do
    case Base.url_decode64(lineage, padding: false) do
      {:ok, <<decoded::binary-size(@lineage_bytes)>>} ->
        Base.url_encode64(decoded, padding: false) == lineage

      _malformed ->
        false
    end
  end

  defp absent_row_breach(generation) do
    :telemetry.execute([:regents, :session_authority, :absent_row], %{count: 1}, %{
      generation: generation
    })

    {:error, :reset}
  end

  defp claim_at(lineage, %{generation: generation}),
    do: %{lineage: lineage, generation: generation}

  defp digest(lineage), do: :crypto.hash(:sha256, lineage)

  defp cached_lease(digest, account_id) do
    with true <- lease_cache_ttl_ms() > 0,
         tid when tid != :undefined <- :ets.whereis(@lease_cache),
         [{{^digest, ^account_id}, account, expires_at}] <- :ets.lookup(tid, {digest, account_id}) do
      check_lease_expiry(tid, {digest, account_id}, account, expires_at)
    else
      _ -> :miss
    end
  end

  defp check_lease_expiry(tid, key, account, expires_at) do
    if Elixir.System.monotonic_time(:millisecond) < expires_at do
      {:hit, account}
    else
      :ets.delete(tid, key)
      :miss
    end
  end

  defp put_cached_lease(
         digest,
         account_id,
         %{signed_in_at: %DateTime{} = signed_in_at},
         account,
         epoch_before
       ) do
    ttl = lease_cache_ttl_ms()

    if ttl > 0 do
      ends_at = DateTime.add(signed_in_at, @sign_in_days, :day)
      remaining_ms = DateTime.diff(ends_at, DateTime.utc_now(), :millisecond)
      effective_ttl = min(ttl, remaining_ms)

      if effective_ttl > 0 do
        tid = ensure_lease_cache_table()
        write_fenced_lease(tid, {digest, account_id}, account, effective_ttl, epoch_before)
      end
    end

    :ok
  end

  defp put_cached_lease(_digest, _account_id, _row, _account, _epoch_before), do: :ok

  # Dekker-style epoch fence: a concurrent revoke/invalidate bumps `:cache_epoch`
  # before deleting from ETS, so a reader that loaded a pre-revocation DB row
  # cannot resurrect a revoked lease in ETS.
  defp write_fenced_lease(tid, key, account, effective_ttl, epoch_before) do
    if lease_cache_epoch(tid) == epoch_before do
      now = Elixir.System.monotonic_time(:millisecond)
      maybe_prune_lease_cache(tid, now)
      :ets.insert(tid, {key, account, now + effective_ttl})

      if lease_cache_epoch(tid) != epoch_before do
        :ets.delete(tid, key)
      end
    end
  end

  defp ensure_lease_cache_table do
    EtsOwner.ensure_table(@lease_cache, [
      :named_table,
      :public,
      :set,
      read_concurrency: true,
      write_concurrency: true
    ])
  end

  defp lease_cache_epoch do
    case :ets.whereis(@lease_cache) do
      :undefined -> 0
      tid -> lease_cache_epoch(tid)
    end
  end

  defp lease_cache_epoch(tid) do
    case :ets.lookup(tid, :cache_epoch) do
      [{:cache_epoch, epoch}] -> epoch
      [] -> 0
    end
  end

  defp bump_lease_cache_epoch(tid) do
    :ets.update_counter(tid, :cache_epoch, {2, 1}, {:cache_epoch, 0})
  end

  defp maybe_prune_lease_cache(tid, now) do
    if :ets.info(tid, :size) >= @max_lease_cache_entries do
      :ets.select_delete(tid, [{{{:"$2", :"$3"}, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}])

      if :ets.info(tid, :size) >= @max_lease_cache_entries do
        :ets.match_delete(tid, {{:_, :_}, :_, :_})
      end
    end
  end

  defp evict_lease(digest, account_id) do
    case :ets.whereis(@lease_cache) do
      :undefined -> :ok
      tid -> :ets.delete(tid, {digest, account_id})
    end

    :ok
  end

  defp evict_lineage(lineage) do
    digest = digest(lineage)
    tid = ensure_lease_cache_table()
    bump_lease_cache_epoch(tid)
    :ets.match_delete(tid, {{digest, :_}, :_, :_})
    :ok
  end

  defp broadcast_revoked(topic) do
    _ = Regents.Runtime.broadcast(topic, {__MODULE__, :revoked})
    :ok
  end

  defp lease_cache_ttl_ms do
    max(
      Application.get_env(:regents, :session_lease_cache_ttl_ms, @default_lease_cache_ttl_ms),
      0
    )
  end
end
