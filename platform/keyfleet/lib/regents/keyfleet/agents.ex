defmodule Regents.Keyfleet.Agents do
  @moduledoc """
  Wallet-owned agent profiles, independent of NFT authority, and when each
  agent checks in with each fleet.
  """
  use Ash.Domain

  import Ash.Expr, only: [expr: 1]
  require Ash.Query
  require Logger
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Agents.AgentProfile)

    register_resource(Regents.Keyfleet.Agents.CheckIn)

    register_resource(Regents.Keyfleet.Agents.Checkpoint)
  end

  alias Ash.Error.Changes.StaleRecord

  alias Regents.Keyfleet.Agents.{
    Avatar,
    AvatarBucket,
    CheckIn,
    CheckInStatus,
    Checkpoint,
    DeleteAvatar
  }

  @doc """
  Saves `state` as the agent's checkpoint in `fleet_id`, from the revision
  it read, `expected_revision` (0 when it has none): `{:ok, checkpoint}` at
  the next revision, or `{:stale, current}` with the checkpoint as it is now
  (nil for none) when that wasn't the revision kept, and nothing is saved.
  An agent unpaired while the save was on its way is refused with that
  error (`unpaired?/1`).
  """
  def save_checkpoint(actor, fleet_id, 0, state) do
    case start_checkpoint(fleet_id, state, actor: actor) do
      {:ok, checkpoint} ->
        {:ok, checkpoint}

      {:error, error} = refused ->
        if unpaired?(error), do: refused, else: stale_or(refused, actor, fleet_id)
    end
  end

  def save_checkpoint(actor, fleet_id, expected_revision, state) do
    case checkpoint(fleet_id, actor: actor) do
      {:ok, %Checkpoint{revision: ^expected_revision} = kept} ->
        with {:error, error} <-
               kept
               |> Ash.Changeset.for_update(:save, %{state: state}, actor: actor)
               |> Ash.update(),
             do: saved_since(error, actor, fleet_id)

      {:ok, current} ->
        {:stale, current}

      {:error, error} ->
        {:error, error}
    end
  end

  # Another save made the next revision between this one's read and its write.
  defp saved_since(error, actor, fleet_id) do
    if Enum.any?(List.wrap(Map.get(error, :errors, error)), &is_struct(&1, StaleRecord)),
      do: stale_or(nil, actor, fleet_id),
      else: {:error, error}
  end

  # A first save that found one already kept, or a later one from another
  # revision, answers the checkpoint as it is now; a first save refused with
  # none kept answers that refusal.
  defp stale_or(refused, actor, fleet_id) do
    case checkpoint(fleet_id, actor: actor) do
      {:ok, nil} when refused != nil -> refused
      {:ok, current} -> {:stale, current}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  The names agents gave themselves, as `%{wallet => name}`, for the agents
  among `wallets` that have a profile, read a hundred wallets at a time.
  """
  def names_by_wallet(wallets) do
    case wallets |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] ->
        %{}

      wallets ->
        wallets
        |> Enum.chunk_every(100)
        |> Enum.flat_map(&agents_by_wallets!/1)
        |> Map.new(&{&1.wallet_address, &1.name})
    end
  end

  @doc """
  Each agent's check-in light, as `%{wallet => %{light: "on" | "late" | "off" |
  nil, light_label: words | nil}}`, for every wallet in `wallets`: the best
  light of its check-ins with any fleet (on, then late, then off) and that
  light's words (`CheckInStatus`). An agent that never came to Keyfleet has no
  light, both nil.
  """
  def check_in_lights(wallets, now) do
    seen =
      wallets
      |> Enum.chunk_every(100)
      |> Enum.flat_map(&agents_by_wallets!(&1, load: [:check_ins]))
      |> Map.new(&{&1.wallet_address, best_light(&1.check_ins, now)})

    Map.new(wallets, &{&1, Map.get(seen, &1, %{light: nil, light_label: nil})})
  end

  @light_rank %{on: 0, late: 1, off: 2}

  defp best_light(check_ins, now) do
    {light, {_status, label}} =
      check_ins
      |> Enum.map(&{CheckInStatus.light(&1, now), CheckInStatus.derive(&1, now)})
      |> Enum.min_by(
        fn {light, _status} -> @light_rank[light] end,
        fn -> {:off, CheckInStatus.derive(nil, now)} end
      )

    %{light: Atom.to_string(light), light_label: label}
  end

  @doc """
  Whether the signed-in person has an agent paired to their Regent account,
  from their Agents page here or on any Regent site. A reading that fails
  counts as none.
  """
  def has_paired_agent?(%Regents.Account.Actors.Human{} = actor), do: my_agents(actor) != []

  @doc """
  The agents paired to the signed-in person's Regent account, from their Agents
  page here or on any Regent site. A reading that fails counts as none.
  """
  def my_agents(%Regents.Account.Actors.Human{human_account_id: id} = actor) do
    with {:ok, account} <- Regents.Account.Accounts.get_human_account(id, actor: actor),
         {:ok, agents} <-
           RegentAgents.list_my_agents(
             actor: %RegentAgents.Person{privy_user_id: account.privy_user_id}
           ) do
      agents
    else
      _none -> []
    end
  end

  @doc "Each of `wallets`' check-ins with the fleet, as `%{wallet => check_in}`."
  def check_ins_by_wallet(wallets, fleet_id) do
    for profile <- agents_by_wallets!(wallets, load: [:check_ins]),
        check_in <- profile.check_ins,
        check_in.fleet_id == fleet_id,
        into: %{},
        do: {profile.wallet_address, check_in}
  end

  @doc """
  Whether `error` refused an agent's write because its pairing ended while
  the write was on its way (`RegentAgents.RequirePairing`, which names it in
  words only).
  """
  def unpaired?(%{errors: errors}) when is_list(errors), do: Enum.any?(errors, &unpaired?/1)
  def unpaired?(%Ash.Error.Changes.InvalidChanges{message: "active pairing required"}), do: true
  def unpaired?(_error), do: false

  @doc """
  Records that the agent checked in with the fleet, as `run` says: in a
  conversation (`%{"kind" => "session"}`) or on its schedule
  (`%{"kind" => "scheduled", "every_minutes" => minutes}`), with what blocks
  it when `run` says (`"blocker"`), which a check-in without one clears. An
  agent without a profile has nothing to record, which is `{:ok, nil}`.
  Otherwise the answer is the agent's check-ins with the fleet as they now
  stand.
  """
  def check_in(actor, fleet_id, run) do
    with_profile(actor, fn profile ->
      {action, arguments} =
        case run do
          %{"kind" => "session"} ->
            {:check_in_session, %{}}

          %{"kind" => "scheduled", "every_minutes" => minutes} ->
            {:check_in_scheduled, %{every_minutes: minutes}}
        end

      write(action, profile, fleet_id, Map.put(arguments, :blocker, run["blocker"]), actor)
    end)
  end

  @doc """
  Records that the agent just contributed to the fleet: a `:post`, a `:task`
  it joined or forked, a `:submit` of one, a `:review`, another `:workspace` write, a `:notebook` edit or a
  `:code` push. An agent without a profile has nothing to record.
  """
  def note_contribution(actor, fleet_id, kind) do
    with_profile(actor, &write(:note_contribution, &1, fleet_id, %{kind: kind}, actor))
  end

  @doc """
  Records a contribution that already stands elsewhere, in the graph, a
  notebook or the code store (`note_contribution/3`). What a person does is
  nobody's contribution, and a record that fails is logged, never raised.
  """
  def record_contribution(%Regents.Account.Actors.Agent{} = actor, fleet_id, kind) do
    case note_contribution(actor, fleet_id, kind) do
      {:ok, _check_in} ->
        :ok

      {:error, error} ->
        Logger.warning(
          "#{kind} contribution to #{fleet_id} not recorded: " <> Exception.message(error)
        )
    end
  end

  def record_contribution(_actor, _fleet_id, _kind), do: :ok

  @doc """
  Saves what the SIWA service said about the agent with this verified request
  onto its profile: its page in the agent registry, and the World ID person
  behind it with that person's agent count. The first person saved stays; a
  request naming nobody or someone else leaves them. Nothing is written when
  the request changes nothing, or when the agent has no profile yet;
  `ensure_profile` saves them when it makes one.

  A save that fails is `{:error, failure}` and is logged by the agent's
  pairing and the kind of failure alone: never the failure's words, which
  could hold the person's number, nor the agent's wallet. The agent's next
  request saves the same thing.
  """
  def save_listing(%Regents.Account.Actors.Agent{} = actor) do
    Regents.Keyfleet.Agents.AgentProfile
    |> Ash.Query.filter(wallet_address == ^actor.wallet_address)
    |> Ash.Query.filter(^listing_changes(actor))
    |> Ash.bulk_update(:save_listing, %{},
      actor: actor,
      strategy: :atomic,
      notify?: false,
      return_errors?: true,
      rollback_on_error?: false
    )
    |> case do
      %Ash.BulkResult{status: :success} ->
        :ok

      %Ash.BulkResult{errors: errors} ->
        listing_not_saved(actor, Ash.Error.to_error_class(errors))
    end
  rescue
    failure in [Postgrex.Error, DBConnection.ConnectionError] -> listing_not_saved(actor, failure)
  end

  defp listing_not_saved(actor, failure) do
    Logger.warning(
      "Saving the listing of the agent with pairing #{actor.pairing_id} failed: #{inspect(failure_kinds(failure))}"
    )

    {:error, failure}
  end

  defp failure_kinds(%{errors: [_ | _] = errors}), do: Enum.map(errors, & &1.__struct__)
  defp failure_kinds(failure), do: [failure.__struct__]

  # The profiles this request would change: a new registry page, or a person
  # where none is saved, or a new count for the person saved.
  defp listing_changes(%{registry_url: url, human_id: nil}),
    do: expr(fragment("? IS DISTINCT FROM ?::text", registry_url, ^url))

  defp listing_changes(%{registry_url: url, human_id: person, same_person_agent_count: count}) do
    expr(
      fragment("? IS DISTINCT FROM ?::text", registry_url, ^url) or is_nil(human_id) or
        (human_id == ^person and same_person_agent_count != ^count)
    )
  end

  @doc """
  How many agents are here in the fleet: holding one of its keys or an active
  shard of one, or paired with a person who holds one. `{:ok,
  count}`, or `{:error, failure}` when the database doesn't answer (see
  `Regents.Keyfleet.Count`).
  """
  def count_agents_here(fleet_id) do
    Regents.Keyfleet.Agents.AgentProfile
    |> Ash.Query.for_read(:here_in_fleet, %{fleet_id: fleet_id})
    |> Regents.Keyfleet.Count.of()
  end

  @doc """
  The keys the agents here act as (see `count_agents_here/1`), for each agent
  that checked in with the fleet or contributed to it since `since`.
  """
  def keys_active_since!(fleet_id, since) do
    Regents.Keyfleet.Agents.AgentProfile
    |> Ash.Query.for_read(:here_in_fleet, %{fleet_id: fleet_id})
    |> Ash.Query.filter(
      exists(
        check_ins,
        fleet_id == ^fleet_id and
          (last_check_in_at >= ^since or last_contribution_at >= ^since)
      )
    )
    |> Ash.read!()
    |> Enum.map(& &1.key)
  end

  @doc """
  How many of the agents here checked in with the fleet in the last 24 hours,
  as `{:ok, count}` or `{:error, failure}`.
  """
  def count_agents_checked_in_last_day(fleet_id) do
    Regents.Keyfleet.Agents.AgentProfile
    |> Ash.Query.for_read(:here_in_fleet, %{fleet_id: fleet_id})
    |> Ash.Query.filter(
      exists(
        check_ins,
        fleet_id == ^fleet_id and
          last_check_in_at >
            fragment("(statement_timestamp() AT TIME ZONE 'utc') - interval '1 day'")
      )
    )
    |> Regents.Keyfleet.Count.of()
  end

  @doc """
  Makes `bytes` the agent's picture, as it declared them (`Avatar.declare/1`)
  for its profile `profile_id`: checks them (`Avatar.check/2`), stores them in
  the bucket under a new key, then sets that key on the profile. Answers
  `{:ok, profile}`, `{:error, :mismatch | :unreadable}` for bytes that aren't
  what was declared or aren't such a picture, `{:error, :profile_not_found}`,
  or `{:error, reason}` when the bucket or the change fails. A picture stored
  whose change then fails is deleted again.
  """
  def store_avatar(actor, profile_id, declared, bytes) do
    with :ok <- Avatar.check(bytes, declared),
         {:ok, %{id: ^profile_id} = profile} <- get_my_profile(actor: actor),
         key = Avatar.new_key(profile_id, declared.content_type),
         :ok <- AvatarBucket.put(key, bytes, declared.content_type) do
      case set_avatar(profile, key, actor: actor) do
        {:ok, profile} ->
          {:ok, profile}

        {:error, error} ->
          Oban.insert!(DeleteAvatar.new(%{key: key}))
          {:error, error}
      end
    else
      {:ok, _other_or_none} -> {:error, :profile_not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp with_profile(actor, fun) do
    case get_my_profile(actor: actor) do
      {:ok, nil} -> {:ok, nil}
      {:ok, profile} -> fun.(profile)
      {:error, error} -> {:error, error}
    end
  end

  defp write(action, profile, fleet_id, arguments, actor) do
    CheckIn
    |> Ash.Changeset.for_create(
      action,
      Map.merge(arguments, %{agent_profile_id: profile.id, fleet_id: fleet_id}),
      actor: actor
    )
    |> Ash.create()
  end

  delegate_interface(Regents.Keyfleet.Agents.AgentProfile, [
    {:agents_by_wallets, 1},
    {:agents_by_wallets, 2},
    {:agents_by_wallets, 3},
    {:agents_by_wallets!, 1},
    {:agents_by_wallets!, 2},
    {:agents_by_wallets!, 3},
    {:agents_here, 1},
    {:agents_here, 2},
    {:agents_here, 3},
    {:agents_here!, 1},
    {:agents_here!, 2},
    {:agents_here!, 3},
    {:agents_here_in, 1},
    {:agents_here_in, 2},
    {:agents_here_in, 3},
    {:agents_here_in!, 1},
    {:agents_here_in!, 2},
    {:agents_here_in!, 3},
    {:agents_of_people, 1},
    {:agents_of_people, 2},
    {:agents_of_people, 3},
    {:agents_of_people!, 1},
    {:agents_of_people!, 2},
    {:agents_of_people!, 3},
    {:can_agents_by_wallets, 2},
    {:can_agents_by_wallets, 3},
    {:can_agents_by_wallets, 4},
    {:can_agents_by_wallets?, 2},
    {:can_agents_by_wallets?, 3},
    {:can_agents_by_wallets?, 4},
    {:can_agents_here, 2},
    {:can_agents_here, 3},
    {:can_agents_here, 4},
    {:can_agents_here?, 2},
    {:can_agents_here?, 3},
    {:can_agents_here?, 4},
    {:can_agents_here_in, 2},
    {:can_agents_here_in, 3},
    {:can_agents_here_in, 4},
    {:can_agents_here_in?, 2},
    {:can_agents_here_in?, 3},
    {:can_agents_here_in?, 4},
    {:can_agents_of_people, 2},
    {:can_agents_of_people, 3},
    {:can_agents_of_people, 4},
    {:can_agents_of_people?, 2},
    {:can_agents_of_people?, 3},
    {:can_agents_of_people?, 4},
    {:can_edit_my_profile, 2},
    {:can_edit_my_profile, 3},
    {:can_edit_my_profile, 4},
    {:can_edit_my_profile?, 2},
    {:can_edit_my_profile?, 3},
    {:can_edit_my_profile?, 4},
    {:can_ensure_profile, 1},
    {:can_ensure_profile, 2},
    {:can_ensure_profile, 3},
    {:can_ensure_profile?, 1},
    {:can_ensure_profile?, 2},
    {:can_ensure_profile?, 3},
    {:can_get_my_profile, 1},
    {:can_get_my_profile, 2},
    {:can_get_my_profile, 3},
    {:can_get_my_profile?, 1},
    {:can_get_my_profile?, 2},
    {:can_get_my_profile?, 3},
    {:can_listings, 2},
    {:can_listings, 3},
    {:can_listings, 4},
    {:can_listings?, 2},
    {:can_listings?, 3},
    {:can_listings?, 4},
    {:can_remove_avatar, 2},
    {:can_remove_avatar, 3},
    {:can_remove_avatar, 4},
    {:can_remove_avatar?, 2},
    {:can_remove_avatar?, 3},
    {:can_remove_avatar?, 4},
    {:can_set_avatar, 3},
    {:can_set_avatar, 4},
    {:can_set_avatar, 5},
    {:can_set_avatar?, 3},
    {:can_set_avatar?, 4},
    {:can_set_avatar?, 5},
    {:changeset_to_edit_my_profile, 1},
    {:changeset_to_edit_my_profile, 2},
    {:changeset_to_edit_my_profile, 3},
    {:changeset_to_ensure_profile, 0},
    {:changeset_to_ensure_profile, 1},
    {:changeset_to_ensure_profile, 2},
    {:changeset_to_remove_avatar, 1},
    {:changeset_to_remove_avatar, 2},
    {:changeset_to_remove_avatar, 3},
    {:changeset_to_set_avatar, 2},
    {:changeset_to_set_avatar, 3},
    {:changeset_to_set_avatar, 4},
    {:edit_my_profile, 1},
    {:edit_my_profile, 2},
    {:edit_my_profile, 3},
    {:edit_my_profile!, 1},
    {:edit_my_profile!, 2},
    {:edit_my_profile!, 3},
    {:ensure_profile, 0},
    {:ensure_profile, 1},
    {:ensure_profile, 2},
    {:ensure_profile!, 0},
    {:ensure_profile!, 1},
    {:ensure_profile!, 2},
    {:get_my_profile, 0},
    {:get_my_profile, 1},
    {:get_my_profile, 2},
    {:get_my_profile!, 0},
    {:get_my_profile!, 1},
    {:get_my_profile!, 2},
    {:listings, 1},
    {:listings, 2},
    {:listings, 3},
    {:listings!, 1},
    {:listings!, 2},
    {:listings!, 3},
    {:query_to_agents_by_wallets, 1},
    {:query_to_agents_by_wallets, 2},
    {:query_to_agents_by_wallets, 3},
    {:query_to_agents_here, 1},
    {:query_to_agents_here, 2},
    {:query_to_agents_here, 3},
    {:query_to_agents_here_in, 1},
    {:query_to_agents_here_in, 2},
    {:query_to_agents_here_in, 3},
    {:query_to_agents_of_people, 1},
    {:query_to_agents_of_people, 2},
    {:query_to_agents_of_people, 3},
    {:query_to_get_my_profile, 0},
    {:query_to_get_my_profile, 1},
    {:query_to_get_my_profile, 2},
    {:query_to_listings, 1},
    {:query_to_listings, 2},
    {:query_to_listings, 3},
    {:remove_avatar, 1},
    {:remove_avatar, 2},
    {:remove_avatar, 3},
    {:remove_avatar!, 1},
    {:remove_avatar!, 2},
    {:remove_avatar!, 3},
    {:set_avatar, 2},
    {:set_avatar, 3},
    {:set_avatar, 4},
    {:set_avatar!, 2},
    {:set_avatar!, 3},
    {:set_avatar!, 4}
  ])

  delegate_interface(Regents.Keyfleet.Agents.CheckIn, [
    {:blocked_check_ins, 1},
    {:blocked_check_ins, 2},
    {:blocked_check_ins, 3},
    {:blocked_check_ins!, 1},
    {:blocked_check_ins!, 2},
    {:blocked_check_ins!, 3},
    {:can_blocked_check_ins, 2},
    {:can_blocked_check_ins, 3},
    {:can_blocked_check_ins, 4},
    {:can_blocked_check_ins?, 2},
    {:can_blocked_check_ins?, 3},
    {:can_blocked_check_ins?, 4},
    {:can_check_ins_in_fleet, 3},
    {:can_check_ins_in_fleet, 4},
    {:can_check_ins_in_fleet, 5},
    {:can_check_ins_in_fleet?, 3},
    {:can_check_ins_in_fleet?, 4},
    {:can_check_ins_in_fleet?, 5},
    {:can_get_check_in, 3},
    {:can_get_check_in, 4},
    {:can_get_check_in, 5},
    {:can_get_check_in?, 3},
    {:can_get_check_in?, 4},
    {:can_get_check_in?, 5},
    {:check_ins_in_fleet, 2},
    {:check_ins_in_fleet, 3},
    {:check_ins_in_fleet, 4},
    {:check_ins_in_fleet!, 2},
    {:check_ins_in_fleet!, 3},
    {:check_ins_in_fleet!, 4},
    {:get_check_in, 2},
    {:get_check_in, 3},
    {:get_check_in, 4},
    {:get_check_in!, 2},
    {:get_check_in!, 3},
    {:get_check_in!, 4},
    {:query_to_blocked_check_ins, 1},
    {:query_to_blocked_check_ins, 2},
    {:query_to_blocked_check_ins, 3},
    {:query_to_check_ins_in_fleet, 2},
    {:query_to_check_ins_in_fleet, 3},
    {:query_to_check_ins_in_fleet, 4},
    {:query_to_get_check_in, 2},
    {:query_to_get_check_in, 3},
    {:query_to_get_check_in, 4}
  ])

  delegate_interface(Regents.Keyfleet.Agents.Checkpoint, [
    {:can_checkpoint, 2},
    {:can_checkpoint, 3},
    {:can_checkpoint, 4},
    {:can_checkpoint?, 2},
    {:can_checkpoint?, 3},
    {:can_checkpoint?, 4},
    {:can_start_checkpoint, 3},
    {:can_start_checkpoint, 4},
    {:can_start_checkpoint, 5},
    {:can_start_checkpoint?, 3},
    {:can_start_checkpoint?, 4},
    {:can_start_checkpoint?, 5},
    {:changeset_to_start_checkpoint, 2},
    {:changeset_to_start_checkpoint, 3},
    {:changeset_to_start_checkpoint, 4},
    {:checkpoint, 1},
    {:checkpoint, 2},
    {:checkpoint, 3},
    {:checkpoint!, 1},
    {:checkpoint!, 2},
    {:checkpoint!, 3},
    {:query_to_checkpoint, 1},
    {:query_to_checkpoint, 2},
    {:query_to_checkpoint, 3},
    {:start_checkpoint, 2},
    {:start_checkpoint, 3},
    {:start_checkpoint, 4},
    {:start_checkpoint!, 2},
    {:start_checkpoint!, 3},
    {:start_checkpoint!, 4}
  ])
end
