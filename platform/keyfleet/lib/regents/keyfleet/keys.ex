defmodule Regents.Keyfleet.Keys do
  @moduledoc """
  Key ownership, reveals and ended draw waits, shards, agent voting, presence
  and edit restrictions projected from contract events, and which Keys have
  their card picture.
  """
  use Ash.Domain

  require Ash.Query
  require Logger

  alias Regents.Account.Actors.Agent
  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.Decks
  alias Regents.Keyfleet.Fleets.Fleet
  alias Regents.Keyfleet.Keys.AgentKey
  alias Regents.Keyfleet.Keys.InfluencerSubscriberKey
  alias Regents.Keyfleet.Keys.ReadModel
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Keys.KeyAttachment)

    register_resource(Regents.Keyfleet.Keys.KeyReveal)

    register_resource(Regents.Keyfleet.Keys.KeyRevealExpiry)

    register_resource(Regents.Keyfleet.Keys.KeyPicture)

    register_resource(Regents.Keyfleet.Keys.ShardEvent)

    register_resource(Regents.Keyfleet.Keys.AgentVoting)

    register_resource(Regents.Keyfleet.Keys.Presence)

    register_resource(Regents.Keyfleet.Keys.PostingKey)

    register_resource(Regents.Keyfleet.Keys.AgentKey)

    register_resource(Regents.Keyfleet.Keys.EditsRestriction)

    register_resource(Regents.Keyfleet.Keys.InfluencerSubscriberKey)
  end

  @doc """
  The seed Key `token_id` of `fleet` draws its card's traits from, or `nil`
  while it has none. A Key within the deck is dealt the deck's card by number,
  Key N card N − 1 (`Regents.Keyfleet.Fleets.Fleet.dealt?/2`); a Key past it shows its
  recorded reveal's seed, once the reveal is read. Ask only for a Key that has
  been minted: a dealt card is never shown before its Key exists.
  """
  def card_seed(%{id: fleet_id, deck_hash: deck_hash} = fleet, token_id) do
    if Fleet.dealt?(fleet, token_id) do
      elem(Decks.deck!(deck_hash).cards, token_id - 1)
    else
      case get_reveal!(fleet_id, token_id) do
        nil -> nil
        reveal -> reveal.seed
      end
    end
  end

  @doc """
  The seed of each of the minted Keys `token_ids` of `fleet` that has one, by
  Key number (`card_seed/2`), in one read however many Keys are asked for, a
  hundred at most.
  """
  def card_seeds(%{id: fleet_id, deck_hash: deck_hash} = fleet, token_ids) do
    {dealt, drawn} = Enum.split_with(token_ids, &Fleet.dealt?(fleet, &1))

    dealt =
      case dealt do
        [] -> %{}
        dealt -> Map.new(dealt, &{&1, elem(Decks.deck!(deck_hash).cards, &1 - 1)})
      end

    for reveal <- reveals_of_keys!(fleet_id, drawn),
        into: dealt,
        do: {reveal.token_id, reveal.seed}
  end

  @doc "Whether the key's workspace edits are restricted by a vote of the fleet right now."
  def edits_restricted?(fleet_id, token_id, opts \\ []) do
    with {:ok, latest} <- latest_edits_restrictions(fleet_id, [token_id], opts) do
      {:ok, match?([%{restricted: true}], latest)}
    end
  end

  @doc """
  Whether `wallet` governs the fleet's key `token_id` now, as the shards
  contract's `mayGovern` answers it on the chain, read from Keyfleet's record
  of it: the wallet holding the key does; another wallet does while it holds
  an active shard of the key and the key's agent voting is on. A new owner
  starts with agent voting on, and only the owner turns it off for the
  ownership it is in (`Regents.Keyfleet.Keys.AgentVoting`).
  """
  def governs?(fleet_id, token_id, wallet) do
    case current_key!(fleet_id, token_id) do
      %{owner_wallet: ^wallet} ->
        true

      %{ownership_epoch: epoch} ->
        active_shard!(fleet_id, token_id, wallet) != nil and
          agent_voting?(fleet_id, token_id, epoch)

      nil ->
        false
    end
  end

  defp agent_voting?(fleet_id, token_id, epoch) do
    not match?(
      %{allowed: false, ownership_epoch: ^epoch},
      latest_agent_voting!(fleet_id, token_id)
    )
  end

  @doc """
  Where a fleet's pages hear which of its keys have just changed: sold, changed
  hands, revealed, a shard issued or ended, agent voting turned on or off,
  edits restricted or allowed, an agent put on a Key, or a person's posting
  Key chosen, as
  `{:keys_changed, fleet_id, token_ids}`; and which were just marked present,
  as `{:keys_present, fleet_id, token_ids}`.
  """
  def topic(fleet_id), do: "keyfleet:fleet:#{fleet_id}:keys"

  @doc """
  The key `actor` is in a fleet today, as `%{token_id: token_id, wallet: wallet}`,
  or `nil` when it neither holds one of the fleet's keys nor has a shard of one.

  Keys rank by the order they were sold, the first key sold ranking highest. A
  person is the key they chose to write as on the Account page while their
  wallets hold it (`Regents.Keyfleet.Keys.PostingKey`), else the highest-ranked key
  their wallets hold, and `wallet` is the one holding it. An agent is the
  highest-ranked key its wallet holds, with its own wallet; else the key its
  person put it on (`Regents.Keyfleet.Keys.AgentKey`), while it stands there
  (`placed_on?/3`) and this pairing lasts, with `for_person: true` and the person's wallet holding
  it; else the highest-ranked key it holds an active shard of, with its own
  wallet. Everything either writes in the fleet is written as that key.

  An agent with none of these, paired with a person whose account is here
  (`Regents.Account.Actors.Agent`'s `pairing`), is that person's key, with
  `for_person: true`. Whatever an agent writes with `for_person: true` is the
  person's, marked as the agent's.
  """
  def identity(%Human{} = actor, fleet_id) do
    case personal_identity(actor, fleet_id) do
      {:personal, result} ->
        result

      :not_personal ->
        case influencer_identity(actor, fleet_id) do
          {:influencer, result} -> result
          :not_influencer -> human_onchain_identity(actor, fleet_id)
        end
    end
  end

  def identity(%Agent{} = actor, fleet_id) do
    case Agent.refresh(actor) do
      {:ok, refreshed} -> refreshed_agent_identity(refreshed, fleet_id)
      _ -> nil
    end
  end

  def identity(_actor, _fleet_id), do: nil

  defp refreshed_agent_identity(refreshed, fleet_id) do
    with :not_personal <- personal_identity(refreshed, fleet_id),
         :not_influencer <- influencer_identity(refreshed, fleet_id) do
      agent_identity(refreshed, fleet_id)
    else
      {:personal, result} -> result
      {:influencer, result} -> result
    end
  end

  defp human_onchain_identity(%Human{wallet_addresses: [_ | _] = wallets} = actor, fleet_id) do
    case chosen_key(actor, fleet_id) || held_identity_key!(fleet_id, wallets, actor: actor) do
      nil -> nil
      key -> %{token_id: key.token_id, wallet: key.owner_wallet}
    end
  end

  defp human_onchain_identity(_actor, _fleet_id), do: nil

  # Private single-owner personal fleets grant synthetic Key #1 standing solely
  # to the owning human account and agents actively paired with that account.
  defp personal_identity(actor, fleet_id) do
    case Regents.Keyfleet.Fleets.owner_account_id(fleet_id) do
      nil ->
        if Regents.Keyfleet.Fleets.private?(fleet_id), do: {:personal, nil}, else: :not_personal

      owner_id ->
        {:personal, match_personal_owner(actor, owner_id)}
    end
  end

  defp match_personal_owner(
         %Human{human_account_id: owner_id, wallet_addresses: wallets},
         owner_id
       ) do
    %{token_id: 1, wallet: List.first(wallets) || synthetic_personal_wallet(owner_id)}
  end

  defp match_personal_owner(
         %Agent{pairing: %Human{human_account_id: owner_id, wallet_addresses: wallets}},
         owner_id
       ) do
    %{
      token_id: 1,
      wallet: List.first(wallets) || synthetic_personal_wallet(owner_id),
      for_person: true
    }
  end

  defp match_personal_owner(_other, _owner_id), do: nil

  @doc false
  def synthetic_personal_wallet(account_id) do
    "0x" <>
      (account_id
       |> Integer.to_string(16)
       |> String.downcase()
       |> String.pad_leading(40, "0"))
  end

  # Public v2 Influencer Fleets grant Genesis Key #1 standing to the creator
  # wallet and unique persisted subscriber Key standing (>= 2) to any wallet
  # with `keysOf(wallet) > 0` (and to agents paired with those holders).
  defp influencer_identity(actor, fleet_id) do
    case Regents.Keyfleet.Fleets.get_fleet_record(fleet_id) do
      %{kind: :influencer, influencer_address: contract, creator_address: creator}
      when is_binary(contract) and is_binary(creator) ->
        {:influencer, match_influencer_actor(actor, fleet_id, contract, creator)}

      _other ->
        :not_influencer
    end
  end

  defp match_influencer_actor(%Human{wallet_addresses: wallets}, fleet_id, contract, creator)
       when is_list(wallets) and wallets != [] do
    influencer_wallet_identity(wallets, fleet_id, contract, creator)
  end

  defp match_influencer_actor(
         %Agent{wallet_address: agent_wallet, pairing: pairing},
         fleet_id,
         contract,
         creator
       ) do
    influencer_wallet_identity([agent_wallet], fleet_id, contract, creator) ||
      paired_influencer_identity(pairing, fleet_id, contract, creator)
  end

  defp match_influencer_actor(_actor, _fleet_id, _contract, _creator), do: nil

  defp paired_influencer_identity(
         %Human{wallet_addresses: [_ | _] = wallets},
         fleet_id,
         contract,
         creator
       ) do
    case influencer_wallet_identity(wallets, fleet_id, contract, creator) do
      %{} = holder -> Map.put(holder, :for_person, true)
      nil -> nil
    end
  end

  defp paired_influencer_identity(_unpaired, _fleet_id, _contract, _creator), do: nil

  defp influencer_wallet_identity(wallets, fleet_id, contract, creator) do
    normalized_creator = String.downcase(creator)

    normalized_wallets =
      wallets
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.downcase/1)
      |> Enum.uniq()

    # The recorded creator keeps Genesis Key #1 standing only while the chain
    # still credits that wallet (creatorship can be handed off on-chain).
    if normalized_creator in normalized_wallets and
         influencer_keys?(contract, normalized_creator, normalized_creator) do
      %{token_id: 1, wallet: normalized_creator}
    else
      Enum.find_value(
        normalized_wallets,
        &influencer_holder_identity(&1, fleet_id, contract, normalized_creator)
      )
    end
  end

  defp influencer_keys?(contract, wallet, normalized_creator) do
    match?(
      {:ok, count} when count > 0,
      Regents.Keyfleet.Influencer.onchain_keys_of(contract, wallet,
        creator_address: normalized_creator
      )
    )
  end

  defp influencer_holder_identity(wallet, fleet_id, contract, normalized_creator) do
    if influencer_keys?(contract, wallet, normalized_creator) do
      case influencer_subscriber_token_id(fleet_id, wallet) do
        token_id when is_integer(token_id) and token_id >= 2 ->
          %{token_id: token_id, wallet: wallet}

        _ ->
          nil
      end
    end
  end

  @doc """
  Whether `token_id` is an issued Key number in Influencer (Leader) fleet
  `fleet_id`: Genesis Key #1 or a persisted subscriber Key (`>= 2`).
  """
  @spec influencer_token_issued?(String.t(), integer()) :: boolean()
  def influencer_token_issued?("inf_" <> _, 1), do: true

  def influencer_token_issued?("inf_" <> _ = fleet_id, token_id)
      when is_integer(token_id) and token_id >= 2 do
    case InfluencerSubscriberKey.influencer_subscriber_key_by_token(
           fleet_id,
           token_id,
           actor: %SystemActor{}
         ) do
      {:ok, %InfluencerSubscriberKey{}} -> true
      _ -> false
    end
  end

  def influencer_token_issued?(_fleet_id, _token_id), do: false

  defp influencer_subscriber_token_id(fleet_id, wallet) do
    case InfluencerSubscriberKey.influencer_subscriber_key_by_wallet(
           fleet_id,
           wallet,
           actor: %SystemActor{}
         ) do
      {:ok, %InfluencerSubscriberKey{token_id: token_id}} ->
        token_id

      {:ok, nil} ->
        if Regents.read_only?() do
          nil
        else
          allocate_influencer_subscriber_token_id(fleet_id, wallet)
        end

      _ ->
        nil
    end
  end

  defp allocate_influencer_subscriber_token_id(fleet_id, wallet) do
    if read_only_transaction?() do
      # Inside a READ ONLY snapshot transaction (e.g. Graph.in_snapshot/1),
      # perform the one-time immutable assignment on a separate pooled connection
      # so the caller's read-only transaction is never aborted.
      Task.async(fn -> do_allocate_influencer_subscriber_token_id(fleet_id, wallet) end)
      |> Task.await(5_000)
      |> unwrap_allocated_token_id()
    else
      do_allocate_influencer_subscriber_token_id(fleet_id, wallet)
      |> unwrap_allocated_token_id()
    end
  end

  defp unwrap_allocated_token_id({:ok, token_id}) when is_integer(token_id) and token_id >= 2,
    do: token_id

  defp unwrap_allocated_token_id(_), do: nil

  defp read_only_transaction? do
    if Regents.Repo.in_transaction?() do
      case Regents.Repo.query("SELECT current_setting('transaction_read_only')", []) do
        {:ok, %{rows: [["on"]]}} -> true
        _ -> false
      end
    else
      false
    end
  end

  defp do_allocate_influencer_subscriber_token_id(fleet_id, wallet) do
    Regents.Repo.transaction(fn ->
      <<lock_key::signed-64, _::binary>> =
        :crypto.hash(:sha256, "keyfleet:inf_sub_key:" <> fleet_id)

      Regents.Repo.query!("SELECT pg_advisory_xact_lock($1::bigint)", [lock_key])

      case InfluencerSubscriberKey.influencer_subscriber_key_by_wallet(
             fleet_id,
             wallet,
             actor: %SystemActor{}
           ) do
        {:ok, %InfluencerSubscriberKey{token_id: existing}} ->
          existing

        {:ok, nil} ->
          assign_next_influencer_subscriber_key(fleet_id, wallet)

        {:error, reason} ->
          Regents.Repo.rollback(reason)
      end
    end)
  end

  defp assign_next_influencer_subscriber_key(fleet_id, wallet) do
    %{rows: [[max_id]]} =
      Regents.Repo.query!(
        "SELECT COALESCE(MAX(token_id), 1)::bigint FROM keyfleet_app.influencer_subscriber_keys WHERE fleet_id = $1",
        [fleet_id]
      )

    next_id = Kernel.max(max_id + 1, 2)

    case InfluencerSubscriberKey.assign_influencer_subscriber_key(
           %{fleet_id: fleet_id, wallet: wallet, token_id: next_id},
           actor: %SystemActor{}
         ) do
      {:ok, %InfluencerSubscriberKey{token_id: assigned}} -> assigned
      {:error, reason} -> Regents.Repo.rollback(reason)
    end
  end

  # Its own Key, then the Key its person put it on, then a shard, then its
  # person's Key.
  defp agent_identity(%Agent{wallet_address: wallet} = actor, fleet_id) do
    case held_identity_key!(fleet_id, [wallet], actor: actor) do
      %{token_id: token_id} -> %{token_id: token_id, wallet: wallet}
      nil -> assigned_identity(actor, fleet_id)
    end
  end

  defp assigned_identity(actor, fleet_id) do
    case assigned_key!(actor, fleet_id) do
      %{token_id: token_id, owner_wallet: owner} ->
        %{token_id: token_id, wallet: owner, for_person: true}

      nil ->
        shard_identity(actor, fleet_id)
    end
  end

  defp shard_identity(%Agent{wallet_address: wallet} = actor, fleet_id) do
    case active_shard_in(fleet_id, wallet, actor) do
      %{token_id: token_id} -> %{token_id: token_id, wallet: wallet}
      nil -> for_person(actor.pairing, fleet_id)
    end
  end

  @doc """
  The Key each agent with one of `wallets` (lowercase) is on in the fleet:
  the Key its person put it on (`Regents.Keyfleet.Keys.AgentKey`), by the wallet's
  current pairing, while it stands there (`placed_on?/3`), as the Key's
  current ownership record. `{:ok, %{wallet => key}}`, an agent on no Key
  left out, or `{:error, error}`. However many agents, it is three reads, and
  one more for each hundred people beyond the first.

  This is the one rule for it: an agent acting (`assigned_key/3`) and the
  agents a fleet lists (`Regents.Keyfleet.Agents.AgentProfile`'s `:key`) both read
  it here. `opts` go with each read, such as a check's time limit.
  """
  def assigned_keys(fleet_id, wallets, opts \\ [])

  def assigned_keys(_fleet_id, [], _opts), do: {:ok, %{}}

  def assigned_keys(fleet_id, wallets, opts) do
    system = [actor: %Regents.Account.Actors.System{}] ++ opts

    case agent_keys_of_agents(fleet_id, wallets, system) do
      {:ok, []} -> {:ok, %{}}
      {:ok, placed} -> held_by_their_people(fleet_id, placed, system)
      {:error, error} -> {:error, error}
    end
  end

  defp held_by_their_people(fleet_id, placed, system) do
    token_ids = Enum.map(placed, & &1.token_id)

    with {:ok, accounts} <- accounts_of(placed, system),
         wallets_of = Map.new(accounts, &{&1.id, Human.for_account(&1).wallet_addresses}),
         {:ok, held} <-
           keys_held_in_fleet(
             fleet_id,
             wallets_of |> Map.values() |> Enum.concat(),
             system ++
               [
                 query:
                   Ash.Query.filter(Regents.Keyfleet.Keys.KeyAttachment, token_id in ^token_ids)
               ]
           ) do
      held = Map.new(held, &{&1.token_id, &1})

      on_keys =
        for %{agent_wallet: wallet, human_account_id: account} = row <- placed,
            key = held[row.token_id],
            placed_on?(row, key, Map.get(wallets_of, account, [])),
            into: %{},
            do: {wallet, key}

      {:ok, on_keys}
    end
  end

  # The wallets of the people who put those agents on their Keys, a hundred
  # accounts to a read.
  defp accounts_of(placed, system) do
    placed
    |> Enum.map(& &1.human_account_id)
    |> Enum.uniq()
    |> Enum.chunk_every(100)
    |> Enum.reduce_while({:ok, []}, fn ids, {:ok, read} ->
      case Regents.Account.Accounts.accounts_by_ids(
             ids,
             system ++ [query: [select: [:wallet_address, :wallet_addresses]]]
           ) do
        {:ok, accounts} -> {:cont, {:ok, accounts ++ read}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  @doc """
  Whether the agent `row` (`Regents.Keyfleet.Keys.AgentKey`) puts on its Key still
  stands, given `key`, that Key's current ownership record (or nil), and the
  person's `wallets`: one of them holds the Key, and it has not changed hands
  since the row was saved. A Key that changes hands, even between the
  person's own wallets or back to them, has no agent on it. This is the one
  rule; every reader of who is on which Key asks it.
  """
  def placed_on?(
        %{token_id: token_id, ownership_epoch: epoch},
        %{token_id: token_id, ownership_epoch: epoch, owner_wallet: owner},
        wallets
      ),
      do: owner in wallets

  def placed_on?(_row, _key, _wallets), do: false

  @doc """
  The Key `agent`'s person put it on in the fleet, by `assigned_keys/3`:
  `{:ok, key}`, `{:ok, nil}` when there is none, or `{:error, error}`.
  """
  def assigned_key(agent, fleet_id, opts \\ [])

  def assigned_key(%Agent{pairing: %Human{}, wallet_address: wallet}, fleet_id, opts) do
    with {:ok, keys} <- assigned_keys(fleet_id, [wallet], opts), do: {:ok, keys[wallet]}
  end

  def assigned_key(_agent, _fleet_id, _opts), do: {:ok, nil}

  @doc "`assigned_key/3`, raising when the read fails."
  def assigned_key!(agent, fleet_id) do
    case assigned_key(agent, fleet_id) do
      {:ok, key} -> key
      {:error, error} -> raise Ash.Error.to_error_class(error)
    end
  end

  @doc """
  The Privy user of the person `actor` speaks for: a signed-in person's own,
  or the person a paired agent is paired with. `{:ok, privy_user_id}`, or
  `:error` for anyone else.
  """
  def person_privy_id(%Agent{pairing: %Human{}, privy_user_id: person}) when is_binary(person),
    do: {:ok, person}

  def person_privy_id(%Human{human_account_id: account_id}) do
    case Regents.Account.Accounts.accounts_by_ids!([account_id],
           actor: %Regents.Account.Actors.System{}
         ) do
      [%{privy_user_id: person}] -> {:ok, person}
      _no_account -> :error
    end
  end

  def person_privy_id(_actor), do: :error

  @doc """
  The agents paired with the person `actor` speaks for now, oldest pairing
  first, each `%{id: pairing_id, name: name, wallet: wallet}`
  (`RegentAgents.pairing_histories/1`); none for anyone else.
  """
  def person_agents(actor) do
    with {:ok, person} <- person_privy_id(actor),
         {:ok, pairings} <- RegentAgents.pairing_histories(person) do
      for %{revoked_at: nil} = pairing <- pairings, do: Map.take(pairing, [:id, :name, :wallet])
    else
      :error -> []
    end
  end

  @doc """
  Which of the person's `agents` (each with its pairing `id`, as
  `person_agents/1` gives them) are on each of the Keys their wallets hold now
  (`Regents.Keyfleet.Keys.AgentKey`), as `%{{fleet_id, token_id} => agents}`, in the
  order of `agents`, read in one go for every fleet, for the person or an
  agent paired with them. An agent that no longer stands on its Key
  (`placed_on?/3`), or has since been unpaired, is left out, and so is a Key
  with none.
  """
  def agents_on_keys(actor, agents) do
    case {person_wallets(actor), agents} do
      {[], _agents} -> %{}
      {_wallets, []} -> %{}
      {wallets, agents} -> agents_on_held_keys(actor, wallets, agents)
    end
  end

  defp agents_on_held_keys(actor, wallets, agents) do
    by_id = Map.new(agents, &{&1.id, &1})

    held =
      Map.new(keys_held_everywhere!(wallets, actor: actor), &{{&1.fleet_id, &1.token_id}, &1})

    order = agents |> Enum.with_index() |> Map.new(fn {agent, index} -> {agent.id, index} end)

    on_keys =
      for assigned <- agent_keys_of_person!(actor: actor),
          key = {assigned.fleet_id, assigned.token_id},
          placed_on?(assigned, held[key], wallets),
          agent = by_id[assigned.paired_agent_id],
          do: {key, agent}

    on_keys
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {key, on_key} -> {key, Enum.sort_by(on_key, &order[&1.id])} end)
  end

  @doc """
  The person `actor` takes the agent with pairing `pairing_id` off the Key it
  is on in the fleet (`Regents.Keyfleet.Keys.AgentKey`'s `:release`). `:ok`, also when
  it is on none, or `{:error, error}`; only the person may.
  """
  def release_agent(fleet_id, pairing_id, opts) do
    query = Ash.Query.filter(AgentKey, fleet_id == ^fleet_id and paired_agent_id == ^pairing_id)

    case agent_keys_of_person(Keyword.put(opts, :query, query)) do
      {:ok, []} -> :ok
      {:ok, [row]} -> release_agent_key(row, opts)
      {:error, error} -> {:error, error}
    end
  end

  @doc "The wallets of the person `actor` speaks for: their own, or a paired agent's person's."
  def person_wallets(%Human{wallet_addresses: wallets}), do: wallets
  def person_wallets(%Agent{pairing: %Human{wallet_addresses: wallets}}), do: wallets
  def person_wallets(_actor), do: []

  # The key the person chose to write as, while one of their wallets holds it.
  defp chosen_key(%Human{wallet_addresses: wallets} = actor, fleet_id) do
    with %{token_id: token_id} <- posting_key!(fleet_id, actor: actor),
         %{owner_wallet: owner} = key <- current_key!(fleet_id, token_id, actor: actor),
         true <- owner in wallets do
      key
    else
      _not_held -> nil
    end
  end

  defp for_person(%Human{} = person, fleet_id) do
    case identity(person, fleet_id) do
      nil -> nil
      identity -> Map.put(identity, :for_person, true)
    end
  end

  defp for_person(_missing, _fleet_id), do: nil

  @doc """
  Every key `actor` may act as in a fleet today, lowest first, each as
  `%{token_id: token_id, ownership_epoch: epoch, wallet: wallet, for_person: boolean}`,
  the epoch being the key's current one, by the same rule
  as `identity/2`: a person is every key their wallets hold, with the wallet
  holding it. An agent is every key its wallet holds, with its own wallet,
  and then no other; an agent whose wallet holds none is every key it holds
  an active shard of, with its own wallet, and the key its person put it on
  while it stands there (`placed_on?/3`), `for_person: true` with the wallet
  holding it; an agent with none of these, paired with a person here, is
  that person's keys, `for_person: true` (`agent_keys/3`). So an agent on a
  key acts as that key alone, and agents on different keys stay apart.
  Nobody else is any key. Direct messages read and send as these keys
  (`Regents.Keyfleet.Dms`): a key's new holder sees only messages from when they got it.
  """
  def held_keys(actor, "pf_" <> _id = fleet_id) do
    case identity(actor, fleet_id) do
      nil -> []
      identity -> [identity |> Map.put(:ownership_epoch, 1) |> Map.put_new(:for_person, false)]
    end
  end

  def held_keys(actor, "inf_" <> _id = fleet_id) do
    case identity(actor, fleet_id) do
      nil -> []
      identity -> [identity |> Map.put(:ownership_epoch, 1) |> Map.put_new(:for_person, false)]
    end
  end

  def held_keys(%Human{wallet_addresses: [_ | _] = wallets} = actor, fleet_id) do
    for key <- keys_held_in_fleet!(fleet_id, wallets, actor: actor),
        do: %{
          token_id: key.token_id,
          ownership_epoch: key.ownership_epoch,
          wallet: key.owner_wallet,
          for_person: false
        }
  end

  def held_keys(%Agent{} = actor, fleet_id) do
    case Agent.refresh(actor) do
      {:ok, actor} -> agent_keys!(actor, fleet_id)
      _ -> []
    end
  end

  def held_keys(_actor, _fleet_id), do: []

  @doc """
  Every key the agent `actor` acts as in the fleet today, lowest first, as
  `held_keys/2` gives them. A wallet that holds one of the fleet's keys acts
  as its own keys alone, never as a shard's key or as its person. An agent
  whose wallet holds none acts as the key its person put it on and every
  key it holds an active shard of; an agent with neither, paired with a
  person here, as its person's keys.

  This is the one rule for it: the workspace asks it for the key a write
  names (`Regents.Keyfleet.Graph.Checks.KeyActor`) and direct messages list it
  (`held_keys/2`). `opts` go with each read, such as a check's time limit.
  `{:ok, keys}` or `{:error, error}`.
  """
  def agent_keys(actor, fleet_id, opts \\ [])

  def agent_keys(%Agent{} = actor, "pf_" <> _ = fleet_id, _opts),
    do: {:ok, held_keys(actor, fleet_id)}

  def agent_keys(%Agent{} = actor, "inf_" <> _ = fleet_id, _opts),
    do: {:ok, held_keys(actor, fleet_id)}

  def agent_keys(%Agent{wallet_address: wallet} = actor, fleet_id, opts) do
    case keys_held_in_fleet(fleet_id, [wallet], [actor: actor] ++ opts) do
      {:ok, []} -> delegated_keys(actor, fleet_id, opts)
      {:ok, own} -> {:ok, Enum.map(own, &agent_key(&1, wallet, false))}
      {:error, error} -> {:error, error}
    end
  end

  defp agent_keys!(actor, fleet_id) do
    case agent_keys(actor, fleet_id) do
      {:ok, keys} -> keys
      {:error, error} -> raise Ash.Error.to_error_class(error)
    end
  end

  # The Key its person put it on and its shards' Keys, each once, with the
  # wallet holding it; else its person's Keys.
  defp delegated_keys(%Agent{wallet_address: wallet} = actor, fleet_id, opts) do
    with {:ok, assigned} <- assigned_key(actor, fleet_id, opts),
         {:ok, shards} <- active_shards_held_by(wallet, [actor: actor] ++ opts) do
      assigned = for key <- List.wrap(assigned), do: agent_key(key, key.owner_wallet, true)
      sharded = for %{fleet_id: ^fleet_id} = shard <- shards, do: agent_key(shard, wallet, false)

      (assigned ++ sharded)
      |> Enum.sort_by(& &1.token_id)
      |> Enum.uniq_by(& &1.token_id)
      |> case do
        [] -> person_keys(actor.pairing, fleet_id, opts)
        keys -> {:ok, keys}
      end
    end
  end

  @doc """
  Each of `token_ids`' last presence record in the fleet, as `%{token_id =>
  record}`, or its last one before `{block_number, log_index}`. A Key with none
  isn't in the map.
  """
  def last_presence(fleet_id, token_ids, before \\ nil) do
    Regents.Keyfleet.Keys.Presence
    |> Ash.Query.filter(fleet_id == ^fleet_id and token_id in ^token_ids)
    |> presence_before(before)
    |> Ash.Query.distinct(:token_id)
    |> Ash.Query.distinct_sort(block_number: :desc, log_index: :desc)
    |> Ash.read!()
    |> Map.new(&{&1.token_id, &1})
  end

  defp presence_before(query, nil), do: query

  defp presence_before(query, {block, log}) do
    Ash.Query.filter(
      query,
      block_number < ^block or (block_number == ^block and log_index < ^log)
    )
  end

  @doc """
  How many of the fleet's Keys a proposal opening now would count, and how many
  of those have a day or less left (see the `present` and `expiring`
  calculations of `Regents.Keyfleet.Keys.KeyAttachment`), as `{:ok, %{present, expiring}}`,
  or `{:error, failure}` when the database doesn't answer (see `Regents.Keyfleet.Count`).
  """
  def presence_counts(fleet_id), do: ReadModel.presence_counts(fleet_id)

  @doc """
  How many addresses hold at least one of the fleet's keys today
  (`holders`), and how many of them hold a key that did something since
  `since` (`online`): a post in a room or on a key's wall, a direct message,
  a poll started or voted in, or a check-in or contribution from an agent
  acting as the key. `{:ok, %{holders: n, online: n}}`, or `{:error, failure}`
  when the database doesn't answer.
  """
  def count_holders(fleet_id, since) do
    acted =
      Enum.uniq(
        ReadModel.acted_keys(fleet_id, since) ++
          Regents.Keyfleet.Agents.keys_active_since!(fleet_id, since)
      )

    with {:ok, holders} <- count_owners(fleet_id, nil),
         {:ok, online} <- count_owners(fleet_id, acted),
         do: {:ok, %{holders: holders, online: online}}
  rescue
    failure in [Ash.Error.Unknown, Postgrex.Error, DBConnection.ConnectionError] ->
      Logger.warning("Counting the holders of #{fleet_id} failed: " <> Exception.message(failure))
      {:error, failure}
  end

  @doc """
  The people holding the fleet's keys today, most keys first, leaving out the
  addresses in `left_out`: `limit` of them from `offset`. A person is a Regent
  account with every address it links counted together; an address no account
  links is a holder of its own. Each is `%{account_id: id_or_nil, wallets:
  wallets, count: count}`, its wallets lowest first; holders with as many keys
  are ordered by their lowest wallet.
  """
  def holders(fleet_id, left_out, offset, limit),
    do: ReadModel.holders(fleet_id, left_out, offset, limit)

  @doc "The id of the Regent account linking `wallet`, as `holders/4` counts it, or nil."
  def holder_account_id(wallet), do: ReadModel.holder_account_id(wallet)

  @doc """
  The lowest `shown` key numbers each of `wallets` holds in the fleet today,
  as `%{wallet => token_ids}`, lowest first.
  """
  def lowest_held(fleet_id, wallets, shown), do: ReadModel.lowest_held(fleet_id, wallets, shown)

  @doc """
  Which of `wallets` hold a key of the fleet with a vote now (see the
  `present` calculation of `Regents.Keyfleet.Keys.KeyAttachment`).
  """
  def present_holders(fleet_id, wallets) do
    Regents.Keyfleet.Keys.KeyAttachment
    |> Ash.Query.for_read(:present_in_fleet, %{fleet_id: fleet_id})
    |> Ash.Query.filter(owner_wallet in ^wallets)
    |> Ash.Query.select([:owner_wallet])
    |> Ash.read!()
    |> MapSet.new(& &1.owner_wallet)
  end

  @doc """
  Which of `wallets` hold a key of the fleet that has no vote now (see the
  `idle` calculation of `Regents.Keyfleet.Keys.KeyAttachment`). A newly sold key
  waiting for its automatic start is not idle.
  """
  def idle_holders(fleet_id, wallets) do
    Regents.Keyfleet.Keys.KeyAttachment
    |> Ash.Query.for_read(:held_in_fleet, %{fleet_id: fleet_id, owner_wallets: wallets})
    |> Ash.Query.filter(idle)
    |> Ash.read!()
    |> MapSet.new(& &1.owner_wallet)
  end

  @doc """
  When each of `wallets` last did something in the fleet with a key it holds
  today, since it came to hold it: a check-in, a post, a direct message, or a
  poll started or voted in. `%{wallet => at}`, leaving out the wallets that
  have done none of these.
  """
  def last_active(fleet_id, wallets), do: ReadModel.last_active(fleet_id, wallets)

  @doc """
  The holder of each of `token_ids` today and the Key they write as, as
  `%{token_id => %{holder: holder, face: token_id, owner: wallet, owned:
  count}}`; a key nobody holds yet is left out. A holder is a Regent account
  with every address it links, or an address no account links, as `holders/4`
  counts them. `face` is the key they chose to write as while their wallets
  hold it (`Regents.Keyfleet.Keys.PostingKey`), else the highest-ranked key their
  wallets hold, as `identity/2` picks it; `owner` is their main address and
  `owned` how many of the fleet's keys their addresses hold together. It is
  the holder's: an agent they put on another of their keys
  (`Regents.Keyfleet.Keys.AgentKey`) writes as that key, and the holder's face stays.
  """
  def faces(_fleet_id, []), do: %{}

  def faces(fleet_id, token_ids) do
    owners =
      Regents.Keyfleet.Keys.KeyAttachment
      |> Ash.Query.for_read(:owned_in_fleet, %{fleet_id: fleet_id, token_ids: token_ids})
      |> Ash.Query.select([:token_id, :owner_wallet])
      |> Ash.read!()
      |> Map.new(&{&1.token_id, &1.owner_wallet})

    linked = ReadModel.linked_to(owners |> Map.values() |> Enum.uniq())
    account_ids = linked |> Map.values() |> Enum.uniq()
    wallets = ReadModel.account_wallets(account_ids)
    # Every address of those accounts, not only the ones holding `token_ids`.
    holders =
      for {account_id, own} <- wallets, wallet <- own, into: linked, do: {wallet, account_id}

    holder = fn wallet -> holders[wallet] || wallet end
    addresses = fn holder -> Map.get(wallets, holder, [holder]) end

    held =
      fleet_id
      |> keys_held_in_fleet!(
        owners
        |> Map.values()
        |> Enum.map(holder)
        |> Enum.uniq()
        |> Enum.flat_map(addresses)
      )
      |> Enum.group_by(&holder.(&1.owner_wallet), & &1.token_id)

    chosen = chosen_keys(fleet_id, account_ids)
    main = main_addresses(account_ids)

    Map.new(owners, fn {token_id, wallet} ->
      holder = holder.(wallet)
      keys = Map.get(held, holder, [token_id])

      {token_id,
       %{
         holder: holder,
         face: if(chosen[holder] in keys, do: chosen[holder], else: Enum.min(keys)),
         owner: main[holder] || wallet,
         owned: length(keys)
       }}
    end)
  end

  # The key each of `account_ids` chose to write as in the fleet. What a
  # person writes shows it beside their words, so it is no secret.
  defp chosen_keys(_fleet_id, []), do: %{}

  defp chosen_keys(fleet_id, account_ids) do
    fleet_id
    |> posting_keys_of_accounts!(account_ids, actor: %Regents.Account.Actors.System{})
    |> Map.new(&{&1.human_account_id, &1.token_id})
  end

  # The main address of each of `account_ids`, as the Member List names them.
  defp main_addresses([]), do: %{}

  defp main_addresses(account_ids) do
    account_ids
    |> Regents.Account.Accounts.accounts_by_ids!(
      actor: %Regents.Account.Actors.System{},
      query: [select: [:wallet_address]]
    )
    |> Map.new(&{&1.id, &1.wallet_address && String.downcase(&1.wallet_address)})
  end

  defp count_owners(_fleet_id, []), do: {:ok, 0}

  defp count_owners(fleet_id, token_ids) do
    Regents.Keyfleet.Keys.KeyAttachment
    |> Ash.Query.for_read(:owned_in_fleet, %{fleet_id: fleet_id, token_ids: token_ids})
    |> Ash.aggregate({:owners, :count, field: :owner_wallet, uniq?: true})
    |> case do
      {:ok, %{owners: owners}} -> {:ok, owners}
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  The fleet's keys a person's wallets hold: the lowest `shown` of them by
  number, the lowest of all (who the person is in the fleet unless they chose
  another Key to write as, `identity/2`) and how many they hold, as `%{first: token_id, token_ids: token_ids, count: count}`,
  or `nil` for someone holding none. Reads `shown` keys and a count, however
  many the person holds.
  """
  def held_summary(%Human{} = actor, fleet_id, shown) do
    if Regents.Keyfleet.Fleets.personal?(fleet_id) or
         Regents.Keyfleet.Fleets.influencer?(fleet_id) do
      case identity(actor, fleet_id) do
        %{token_id: token_id} -> %{first: token_id, token_ids: [token_id], count: 1}
        _ -> nil
      end
    else
      held_summary_v1(actor, fleet_id, shown)
    end
  end

  def held_summary(_actor, _fleet_id, _shown), do: nil

  defp held_summary_v1(%Human{wallet_addresses: [_ | _] = wallets} = actor, fleet_id, shown) do
    held =
      Ash.Query.for_read(
        Regents.Keyfleet.Keys.KeyAttachment,
        :held_in_fleet,
        %{fleet_id: fleet_id, owner_wallets: wallets},
        actor: actor
      )

    case held |> Ash.Query.limit(shown) |> Ash.read!() |> Enum.map(& &1.token_id) do
      [] -> nil
      [first | _] = token_ids -> %{first: first, token_ids: token_ids, count: Ash.count!(held)}
    end
  end

  defp held_summary_v1(_actor, _fleet_id, _shown), do: nil

  defp agent_key(key, wallet, for_person?),
    do: %{
      token_id: key.token_id,
      ownership_epoch: key.ownership_epoch,
      wallet: wallet,
      for_person: for_person?
    }

  defp person_keys(%Human{wallet_addresses: [_ | _] = wallets} = person, fleet_id, opts) do
    with {:ok, keys} <- keys_held_in_fleet(fleet_id, wallets, [actor: person] ++ opts),
         do: {:ok, Enum.map(keys, &agent_key(&1, &1.owner_wallet, true))}
  end

  defp person_keys(_missing, _fleet_id, _opts), do: {:ok, []}

  defp active_shard_in(fleet_id, wallet, actor),
    do: Enum.find(active_shards_held_by!(wallet, actor: actor), &(&1.fleet_id == fleet_id))

  delegate_interface(Regents.Keyfleet.Keys.KeyAttachment, [
    {:can_current_key, 3},
    {:can_current_key, 4},
    {:can_current_key, 5},
    {:can_current_key?, 3},
    {:can_current_key?, 4},
    {:can_current_key?, 5},
    {:can_epochs_by_record_seq, 3},
    {:can_epochs_by_record_seq, 4},
    {:can_epochs_by_record_seq, 5},
    {:can_epochs_by_record_seq?, 3},
    {:can_epochs_by_record_seq?, 4},
    {:can_epochs_by_record_seq?, 5},
    {:can_epochs_recorded_before, 4},
    {:can_epochs_recorded_before, 5},
    {:can_epochs_recorded_before, 6},
    {:can_epochs_recorded_before?, 4},
    {:can_epochs_recorded_before?, 5},
    {:can_epochs_recorded_before?, 6},
    {:can_epochs_recorded_since, 3},
    {:can_epochs_recorded_since, 4},
    {:can_epochs_recorded_since, 5},
    {:can_epochs_recorded_since?, 3},
    {:can_epochs_recorded_since?, 4},
    {:can_epochs_recorded_since?, 5},
    {:can_held_identity_key, 3},
    {:can_held_identity_key, 4},
    {:can_held_identity_key, 5},
    {:can_held_identity_key?, 3},
    {:can_held_identity_key?, 4},
    {:can_held_identity_key?, 5},
    {:can_key_history, 3},
    {:can_key_history, 4},
    {:can_key_history, 5},
    {:can_key_history?, 3},
    {:can_key_history?, 4},
    {:can_key_history?, 5},
    {:can_keys_held_everywhere, 2},
    {:can_keys_held_everywhere, 3},
    {:can_keys_held_everywhere, 4},
    {:can_keys_held_everywhere?, 2},
    {:can_keys_held_everywhere?, 3},
    {:can_keys_held_everywhere?, 4},
    {:can_keys_held_in_fleet, 3},
    {:can_keys_held_in_fleet, 4},
    {:can_keys_held_in_fleet, 5},
    {:can_keys_held_in_fleet?, 3},
    {:can_keys_held_in_fleet?, 4},
    {:can_keys_held_in_fleet?, 5},
    {:can_keys_in_fleet, 2},
    {:can_keys_in_fleet, 3},
    {:can_keys_in_fleet, 4},
    {:can_keys_in_fleet?, 2},
    {:can_keys_in_fleet?, 3},
    {:can_keys_in_fleet?, 4},
    {:can_lowest_keys_held, 3},
    {:can_lowest_keys_held, 4},
    {:can_lowest_keys_held, 5},
    {:can_lowest_keys_held?, 3},
    {:can_lowest_keys_held?, 4},
    {:can_lowest_keys_held?, 5},
    {:can_newest_key_change, 2},
    {:can_newest_key_change, 3},
    {:can_newest_key_change, 4},
    {:can_newest_key_change?, 2},
    {:can_newest_key_change?, 3},
    {:can_newest_key_change?, 4},
    {:can_record_epoch, 1},
    {:can_record_epoch, 2},
    {:can_record_epoch, 3},
    {:can_record_epoch?, 1},
    {:can_record_epoch?, 2},
    {:can_record_epoch?, 3},
    {:can_recorded_in_blocks, 4},
    {:can_recorded_in_blocks, 5},
    {:can_recorded_in_blocks, 6},
    {:can_recorded_in_blocks?, 4},
    {:can_recorded_in_blocks?, 5},
    {:can_recorded_in_blocks?, 6},
    {:changeset_to_record_epoch, 0},
    {:changeset_to_record_epoch, 1},
    {:changeset_to_record_epoch, 2},
    {:current_key, 2},
    {:current_key, 3},
    {:current_key, 4},
    {:current_key!, 2},
    {:current_key!, 3},
    {:current_key!, 4},
    {:epochs_by_record_seq, 2},
    {:epochs_by_record_seq, 3},
    {:epochs_by_record_seq, 4},
    {:epochs_by_record_seq!, 2},
    {:epochs_by_record_seq!, 3},
    {:epochs_by_record_seq!, 4},
    {:epochs_recorded_before, 3},
    {:epochs_recorded_before, 4},
    {:epochs_recorded_before, 5},
    {:epochs_recorded_before!, 3},
    {:epochs_recorded_before!, 4},
    {:epochs_recorded_before!, 5},
    {:epochs_recorded_since, 2},
    {:epochs_recorded_since, 3},
    {:epochs_recorded_since, 4},
    {:epochs_recorded_since!, 2},
    {:epochs_recorded_since!, 3},
    {:epochs_recorded_since!, 4},
    {:held_identity_key, 2},
    {:held_identity_key, 3},
    {:held_identity_key, 4},
    {:held_identity_key!, 2},
    {:held_identity_key!, 3},
    {:held_identity_key!, 4},
    {:key_history, 2},
    {:key_history, 3},
    {:key_history, 4},
    {:key_history!, 2},
    {:key_history!, 3},
    {:key_history!, 4},
    {:keys_held_everywhere, 1},
    {:keys_held_everywhere, 2},
    {:keys_held_everywhere, 3},
    {:keys_held_everywhere!, 1},
    {:keys_held_everywhere!, 2},
    {:keys_held_everywhere!, 3},
    {:keys_held_in_fleet, 2},
    {:keys_held_in_fleet, 3},
    {:keys_held_in_fleet, 4},
    {:keys_held_in_fleet!, 2},
    {:keys_held_in_fleet!, 3},
    {:keys_held_in_fleet!, 4},
    {:keys_in_fleet, 1},
    {:keys_in_fleet, 2},
    {:keys_in_fleet, 3},
    {:keys_in_fleet!, 1},
    {:keys_in_fleet!, 2},
    {:keys_in_fleet!, 3},
    {:lowest_keys_held, 2},
    {:lowest_keys_held, 3},
    {:lowest_keys_held, 4},
    {:lowest_keys_held!, 2},
    {:lowest_keys_held!, 3},
    {:lowest_keys_held!, 4},
    {:newest_key_change, 1},
    {:newest_key_change, 2},
    {:newest_key_change, 3},
    {:newest_key_change!, 1},
    {:newest_key_change!, 2},
    {:newest_key_change!, 3},
    {:query_to_current_key, 2},
    {:query_to_current_key, 3},
    {:query_to_current_key, 4},
    {:query_to_epochs_by_record_seq, 2},
    {:query_to_epochs_by_record_seq, 3},
    {:query_to_epochs_by_record_seq, 4},
    {:query_to_epochs_recorded_before, 3},
    {:query_to_epochs_recorded_before, 4},
    {:query_to_epochs_recorded_before, 5},
    {:query_to_epochs_recorded_since, 2},
    {:query_to_epochs_recorded_since, 3},
    {:query_to_epochs_recorded_since, 4},
    {:query_to_held_identity_key, 2},
    {:query_to_held_identity_key, 3},
    {:query_to_held_identity_key, 4},
    {:query_to_key_history, 2},
    {:query_to_key_history, 3},
    {:query_to_key_history, 4},
    {:query_to_keys_held_everywhere, 1},
    {:query_to_keys_held_everywhere, 2},
    {:query_to_keys_held_everywhere, 3},
    {:query_to_keys_held_in_fleet, 2},
    {:query_to_keys_held_in_fleet, 3},
    {:query_to_keys_held_in_fleet, 4},
    {:query_to_keys_in_fleet, 1},
    {:query_to_keys_in_fleet, 2},
    {:query_to_keys_in_fleet, 3},
    {:query_to_lowest_keys_held, 2},
    {:query_to_lowest_keys_held, 3},
    {:query_to_lowest_keys_held, 4},
    {:query_to_newest_key_change, 1},
    {:query_to_newest_key_change, 2},
    {:query_to_newest_key_change, 3},
    {:query_to_recorded_in_blocks, 3},
    {:query_to_recorded_in_blocks, 4},
    {:query_to_recorded_in_blocks, 5},
    {:record_epoch, 0},
    {:record_epoch, 1},
    {:record_epoch, 2},
    {:record_epoch!, 0},
    {:record_epoch!, 1},
    {:record_epoch!, 2},
    {:recorded_in_blocks, 3},
    {:recorded_in_blocks, 4},
    {:recorded_in_blocks, 5},
    {:recorded_in_blocks!, 3},
    {:recorded_in_blocks!, 4},
    {:recorded_in_blocks!, 5}
  ])

  delegate_interface(Regents.Keyfleet.Keys.KeyReveal, [
    {:can_get_reveal, 3},
    {:can_get_reveal, 4},
    {:can_get_reveal, 5},
    {:can_get_reveal?, 3},
    {:can_get_reveal?, 4},
    {:can_get_reveal?, 5},
    {:can_record_reveal, 1},
    {:can_record_reveal, 2},
    {:can_record_reveal, 3},
    {:can_record_reveal?, 1},
    {:can_record_reveal?, 2},
    {:can_record_reveal?, 3},
    {:can_reveals_in_blocks, 4},
    {:can_reveals_in_blocks, 5},
    {:can_reveals_in_blocks, 6},
    {:can_reveals_in_blocks?, 4},
    {:can_reveals_in_blocks?, 5},
    {:can_reveals_in_blocks?, 6},
    {:can_reveals_of_keys, 3},
    {:can_reveals_of_keys, 4},
    {:can_reveals_of_keys, 5},
    {:can_reveals_of_keys?, 3},
    {:can_reveals_of_keys?, 4},
    {:can_reveals_of_keys?, 5},
    {:can_reveals_recorded_since, 3},
    {:can_reveals_recorded_since, 4},
    {:can_reveals_recorded_since, 5},
    {:can_reveals_recorded_since?, 3},
    {:can_reveals_recorded_since?, 4},
    {:can_reveals_recorded_since?, 5},
    {:changeset_to_record_reveal, 0},
    {:changeset_to_record_reveal, 1},
    {:changeset_to_record_reveal, 2},
    {:get_reveal, 2},
    {:get_reveal, 3},
    {:get_reveal, 4},
    {:get_reveal!, 2},
    {:get_reveal!, 3},
    {:get_reveal!, 4},
    {:query_to_get_reveal, 2},
    {:query_to_get_reveal, 3},
    {:query_to_get_reveal, 4},
    {:query_to_reveals_in_blocks, 3},
    {:query_to_reveals_in_blocks, 4},
    {:query_to_reveals_in_blocks, 5},
    {:query_to_reveals_of_keys, 2},
    {:query_to_reveals_of_keys, 3},
    {:query_to_reveals_of_keys, 4},
    {:query_to_reveals_recorded_since, 2},
    {:query_to_reveals_recorded_since, 3},
    {:query_to_reveals_recorded_since, 4},
    {:record_reveal, 0},
    {:record_reveal, 1},
    {:record_reveal, 2},
    {:record_reveal!, 0},
    {:record_reveal!, 1},
    {:record_reveal!, 2},
    {:reveals_in_blocks, 3},
    {:reveals_in_blocks, 4},
    {:reveals_in_blocks, 5},
    {:reveals_in_blocks!, 3},
    {:reveals_in_blocks!, 4},
    {:reveals_in_blocks!, 5},
    {:reveals_of_keys, 2},
    {:reveals_of_keys, 3},
    {:reveals_of_keys, 4},
    {:reveals_of_keys!, 2},
    {:reveals_of_keys!, 3},
    {:reveals_of_keys!, 4},
    {:reveals_recorded_since, 2},
    {:reveals_recorded_since, 3},
    {:reveals_recorded_since, 4},
    {:reveals_recorded_since!, 2},
    {:reveals_recorded_since!, 3},
    {:reveals_recorded_since!, 4}
  ])

  delegate_interface(Regents.Keyfleet.Keys.KeyRevealExpiry, [
    {:can_get_reveal_expiry, 3},
    {:can_get_reveal_expiry, 4},
    {:can_get_reveal_expiry, 5},
    {:can_get_reveal_expiry?, 3},
    {:can_get_reveal_expiry?, 4},
    {:can_get_reveal_expiry?, 5},
    {:can_record_reveal_expiry, 1},
    {:can_record_reveal_expiry, 2},
    {:can_record_reveal_expiry, 3},
    {:can_record_reveal_expiry?, 1},
    {:can_record_reveal_expiry?, 2},
    {:can_record_reveal_expiry?, 3},
    {:can_reveal_expiries_in_blocks, 4},
    {:can_reveal_expiries_in_blocks, 5},
    {:can_reveal_expiries_in_blocks, 6},
    {:can_reveal_expiries_in_blocks?, 4},
    {:can_reveal_expiries_in_blocks?, 5},
    {:can_reveal_expiries_in_blocks?, 6},
    {:can_reveal_expiries_recorded_since, 3},
    {:can_reveal_expiries_recorded_since, 4},
    {:can_reveal_expiries_recorded_since, 5},
    {:can_reveal_expiries_recorded_since?, 3},
    {:can_reveal_expiries_recorded_since?, 4},
    {:can_reveal_expiries_recorded_since?, 5},
    {:changeset_to_record_reveal_expiry, 0},
    {:changeset_to_record_reveal_expiry, 1},
    {:changeset_to_record_reveal_expiry, 2},
    {:get_reveal_expiry, 2},
    {:get_reveal_expiry, 3},
    {:get_reveal_expiry, 4},
    {:get_reveal_expiry!, 2},
    {:get_reveal_expiry!, 3},
    {:get_reveal_expiry!, 4},
    {:query_to_get_reveal_expiry, 2},
    {:query_to_get_reveal_expiry, 3},
    {:query_to_get_reveal_expiry, 4},
    {:query_to_reveal_expiries_in_blocks, 3},
    {:query_to_reveal_expiries_in_blocks, 4},
    {:query_to_reveal_expiries_in_blocks, 5},
    {:query_to_reveal_expiries_recorded_since, 2},
    {:query_to_reveal_expiries_recorded_since, 3},
    {:query_to_reveal_expiries_recorded_since, 4},
    {:record_reveal_expiry, 0},
    {:record_reveal_expiry, 1},
    {:record_reveal_expiry, 2},
    {:record_reveal_expiry!, 0},
    {:record_reveal_expiry!, 1},
    {:record_reveal_expiry!, 2},
    {:reveal_expiries_in_blocks, 3},
    {:reveal_expiries_in_blocks, 4},
    {:reveal_expiries_in_blocks, 5},
    {:reveal_expiries_in_blocks!, 3},
    {:reveal_expiries_in_blocks!, 4},
    {:reveal_expiries_in_blocks!, 5},
    {:reveal_expiries_recorded_since, 2},
    {:reveal_expiries_recorded_since, 3},
    {:reveal_expiries_recorded_since, 4},
    {:reveal_expiries_recorded_since!, 2},
    {:reveal_expiries_recorded_since!, 3},
    {:reveal_expiries_recorded_since!, 4}
  ])

  delegate_interface(Regents.Keyfleet.Keys.KeyPicture, [
    {:can_get_picture, 4},
    {:can_get_picture, 5},
    {:can_get_picture, 6},
    {:can_get_picture?, 4},
    {:can_get_picture?, 5},
    {:can_get_picture?, 6},
    {:can_pictures_of_keys, 3},
    {:can_pictures_of_keys, 4},
    {:can_pictures_of_keys, 5},
    {:can_pictures_of_keys?, 3},
    {:can_pictures_of_keys?, 4},
    {:can_pictures_of_keys?, 5},
    {:can_record_picture, 1},
    {:can_record_picture, 2},
    {:can_record_picture, 3},
    {:can_record_picture?, 1},
    {:can_record_picture?, 2},
    {:can_record_picture?, 3},
    {:changeset_to_record_picture, 0},
    {:changeset_to_record_picture, 1},
    {:changeset_to_record_picture, 2},
    {:get_picture, 3},
    {:get_picture, 4},
    {:get_picture, 5},
    {:get_picture!, 3},
    {:get_picture!, 4},
    {:get_picture!, 5},
    {:pictures_of_keys, 2},
    {:pictures_of_keys, 3},
    {:pictures_of_keys, 4},
    {:pictures_of_keys!, 2},
    {:pictures_of_keys!, 3},
    {:pictures_of_keys!, 4},
    {:query_to_get_picture, 3},
    {:query_to_get_picture, 4},
    {:query_to_get_picture, 5},
    {:query_to_pictures_of_keys, 2},
    {:query_to_pictures_of_keys, 3},
    {:query_to_pictures_of_keys, 4},
    {:record_picture, 0},
    {:record_picture, 1},
    {:record_picture, 2},
    {:record_picture!, 0},
    {:record_picture!, 1},
    {:record_picture!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Keys.ShardEvent, [
    {:active_shard, 3},
    {:active_shard, 4},
    {:active_shard, 5},
    {:active_shard!, 3},
    {:active_shard!, 4},
    {:active_shard!, 5},
    {:active_shards_held_by, 1},
    {:active_shards_held_by, 2},
    {:active_shards_held_by, 3},
    {:active_shards_held_by!, 1},
    {:active_shards_held_by!, 2},
    {:active_shards_held_by!, 3},
    {:active_shards_in_fleet, 1},
    {:active_shards_in_fleet, 2},
    {:active_shards_in_fleet, 3},
    {:active_shards_in_fleet!, 1},
    {:active_shards_in_fleet!, 2},
    {:active_shards_in_fleet!, 3},
    {:active_shards_of_keys, 2},
    {:active_shards_of_keys, 3},
    {:active_shards_of_keys, 4},
    {:active_shards_of_keys!, 2},
    {:active_shards_of_keys!, 3},
    {:active_shards_of_keys!, 4},
    {:can_active_shard, 4},
    {:can_active_shard, 5},
    {:can_active_shard, 6},
    {:can_active_shard?, 4},
    {:can_active_shard?, 5},
    {:can_active_shard?, 6},
    {:can_active_shards_held_by, 2},
    {:can_active_shards_held_by, 3},
    {:can_active_shards_held_by, 4},
    {:can_active_shards_held_by?, 2},
    {:can_active_shards_held_by?, 3},
    {:can_active_shards_held_by?, 4},
    {:can_active_shards_in_fleet, 2},
    {:can_active_shards_in_fleet, 3},
    {:can_active_shards_in_fleet, 4},
    {:can_active_shards_in_fleet?, 2},
    {:can_active_shards_in_fleet?, 3},
    {:can_active_shards_in_fleet?, 4},
    {:can_active_shards_of_keys, 3},
    {:can_active_shards_of_keys, 4},
    {:can_active_shards_of_keys, 5},
    {:can_active_shards_of_keys?, 3},
    {:can_active_shards_of_keys?, 4},
    {:can_active_shards_of_keys?, 5},
    {:can_keys_with_shards, 2},
    {:can_keys_with_shards, 3},
    {:can_keys_with_shards, 4},
    {:can_keys_with_shards?, 2},
    {:can_keys_with_shards?, 3},
    {:can_keys_with_shards?, 4},
    {:can_record_shard_event, 1},
    {:can_record_shard_event, 2},
    {:can_record_shard_event, 3},
    {:can_record_shard_event?, 1},
    {:can_record_shard_event?, 2},
    {:can_record_shard_event?, 3},
    {:can_shard_events_in_blocks, 4},
    {:can_shard_events_in_blocks, 5},
    {:can_shard_events_in_blocks, 6},
    {:can_shard_events_in_blocks?, 4},
    {:can_shard_events_in_blocks?, 5},
    {:can_shard_events_in_blocks?, 6},
    {:can_shard_events_recorded_before, 4},
    {:can_shard_events_recorded_before, 5},
    {:can_shard_events_recorded_before, 6},
    {:can_shard_events_recorded_before?, 4},
    {:can_shard_events_recorded_before?, 5},
    {:can_shard_events_recorded_before?, 6},
    {:can_shard_events_recorded_since, 3},
    {:can_shard_events_recorded_since, 4},
    {:can_shard_events_recorded_since, 5},
    {:can_shard_events_recorded_since?, 3},
    {:can_shard_events_recorded_since?, 4},
    {:can_shard_events_recorded_since?, 5},
    {:can_shards_issued_by_owner, 4},
    {:can_shards_issued_by_owner, 5},
    {:can_shards_issued_by_owner, 6},
    {:can_shards_issued_by_owner?, 4},
    {:can_shards_issued_by_owner?, 5},
    {:can_shards_issued_by_owner?, 6},
    {:changeset_to_record_shard_event, 0},
    {:changeset_to_record_shard_event, 1},
    {:changeset_to_record_shard_event, 2},
    {:keys_with_shards, 1},
    {:keys_with_shards, 2},
    {:keys_with_shards, 3},
    {:keys_with_shards!, 1},
    {:keys_with_shards!, 2},
    {:keys_with_shards!, 3},
    {:query_to_active_shard, 3},
    {:query_to_active_shard, 4},
    {:query_to_active_shard, 5},
    {:query_to_active_shards_held_by, 1},
    {:query_to_active_shards_held_by, 2},
    {:query_to_active_shards_held_by, 3},
    {:query_to_active_shards_in_fleet, 1},
    {:query_to_active_shards_in_fleet, 2},
    {:query_to_active_shards_in_fleet, 3},
    {:query_to_active_shards_of_keys, 2},
    {:query_to_active_shards_of_keys, 3},
    {:query_to_active_shards_of_keys, 4},
    {:query_to_keys_with_shards, 1},
    {:query_to_keys_with_shards, 2},
    {:query_to_keys_with_shards, 3},
    {:query_to_shard_events_in_blocks, 3},
    {:query_to_shard_events_in_blocks, 4},
    {:query_to_shard_events_in_blocks, 5},
    {:query_to_shard_events_recorded_before, 3},
    {:query_to_shard_events_recorded_before, 4},
    {:query_to_shard_events_recorded_before, 5},
    {:query_to_shard_events_recorded_since, 2},
    {:query_to_shard_events_recorded_since, 3},
    {:query_to_shard_events_recorded_since, 4},
    {:query_to_shards_issued_by_owner, 3},
    {:query_to_shards_issued_by_owner, 4},
    {:query_to_shards_issued_by_owner, 5},
    {:record_shard_event, 0},
    {:record_shard_event, 1},
    {:record_shard_event, 2},
    {:record_shard_event!, 0},
    {:record_shard_event!, 1},
    {:record_shard_event!, 2},
    {:shard_events_in_blocks, 3},
    {:shard_events_in_blocks, 4},
    {:shard_events_in_blocks, 5},
    {:shard_events_in_blocks!, 3},
    {:shard_events_in_blocks!, 4},
    {:shard_events_in_blocks!, 5},
    {:shard_events_recorded_before, 3},
    {:shard_events_recorded_before, 4},
    {:shard_events_recorded_before, 5},
    {:shard_events_recorded_before!, 3},
    {:shard_events_recorded_before!, 4},
    {:shard_events_recorded_before!, 5},
    {:shard_events_recorded_since, 2},
    {:shard_events_recorded_since, 3},
    {:shard_events_recorded_since, 4},
    {:shard_events_recorded_since!, 2},
    {:shard_events_recorded_since!, 3},
    {:shard_events_recorded_since!, 4},
    {:shards_issued_by_owner, 3},
    {:shards_issued_by_owner, 4},
    {:shards_issued_by_owner, 5},
    {:shards_issued_by_owner!, 3},
    {:shards_issued_by_owner!, 4},
    {:shards_issued_by_owner!, 5}
  ])

  delegate_interface(Regents.Keyfleet.Keys.AgentVoting, [
    {:agent_voting_in_blocks, 3},
    {:agent_voting_in_blocks, 4},
    {:agent_voting_in_blocks, 5},
    {:agent_voting_in_blocks!, 3},
    {:agent_voting_in_blocks!, 4},
    {:agent_voting_in_blocks!, 5},
    {:agent_voting_recorded_since, 2},
    {:agent_voting_recorded_since, 3},
    {:agent_voting_recorded_since, 4},
    {:agent_voting_recorded_since!, 2},
    {:agent_voting_recorded_since!, 3},
    {:agent_voting_recorded_since!, 4},
    {:can_agent_voting_in_blocks, 4},
    {:can_agent_voting_in_blocks, 5},
    {:can_agent_voting_in_blocks, 6},
    {:can_agent_voting_in_blocks?, 4},
    {:can_agent_voting_in_blocks?, 5},
    {:can_agent_voting_in_blocks?, 6},
    {:can_agent_voting_recorded_since, 3},
    {:can_agent_voting_recorded_since, 4},
    {:can_agent_voting_recorded_since, 5},
    {:can_agent_voting_recorded_since?, 3},
    {:can_agent_voting_recorded_since?, 4},
    {:can_agent_voting_recorded_since?, 5},
    {:can_latest_agent_voting, 3},
    {:can_latest_agent_voting, 4},
    {:can_latest_agent_voting, 5},
    {:can_latest_agent_voting?, 3},
    {:can_latest_agent_voting?, 4},
    {:can_latest_agent_voting?, 5},
    {:can_record_agent_voting, 1},
    {:can_record_agent_voting, 2},
    {:can_record_agent_voting, 3},
    {:can_record_agent_voting?, 1},
    {:can_record_agent_voting?, 2},
    {:can_record_agent_voting?, 3},
    {:changeset_to_record_agent_voting, 0},
    {:changeset_to_record_agent_voting, 1},
    {:changeset_to_record_agent_voting, 2},
    {:latest_agent_voting, 2},
    {:latest_agent_voting, 3},
    {:latest_agent_voting, 4},
    {:latest_agent_voting!, 2},
    {:latest_agent_voting!, 3},
    {:latest_agent_voting!, 4},
    {:query_to_agent_voting_in_blocks, 3},
    {:query_to_agent_voting_in_blocks, 4},
    {:query_to_agent_voting_in_blocks, 5},
    {:query_to_agent_voting_recorded_since, 2},
    {:query_to_agent_voting_recorded_since, 3},
    {:query_to_agent_voting_recorded_since, 4},
    {:query_to_latest_agent_voting, 2},
    {:query_to_latest_agent_voting, 3},
    {:query_to_latest_agent_voting, 4},
    {:record_agent_voting, 0},
    {:record_agent_voting, 1},
    {:record_agent_voting, 2},
    {:record_agent_voting!, 0},
    {:record_agent_voting!, 1},
    {:record_agent_voting!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Keys.Presence, [
    {:can_presences_in_blocks, 4},
    {:can_presences_in_blocks, 5},
    {:can_presences_in_blocks, 6},
    {:can_presences_in_blocks?, 4},
    {:can_presences_in_blocks?, 5},
    {:can_presences_in_blocks?, 6},
    {:can_presences_marked_before, 5},
    {:can_presences_marked_before, 6},
    {:can_presences_marked_before, 7},
    {:can_presences_marked_before?, 5},
    {:can_presences_marked_before?, 6},
    {:can_presences_marked_before?, 7},
    {:can_record_presence, 1},
    {:can_record_presence, 2},
    {:can_record_presence, 3},
    {:can_record_presence?, 1},
    {:can_record_presence?, 2},
    {:can_record_presence?, 3},
    {:changeset_to_record_presence, 0},
    {:changeset_to_record_presence, 1},
    {:changeset_to_record_presence, 2},
    {:presences_in_blocks, 3},
    {:presences_in_blocks, 4},
    {:presences_in_blocks, 5},
    {:presences_in_blocks!, 3},
    {:presences_in_blocks!, 4},
    {:presences_in_blocks!, 5},
    {:presences_marked_before, 4},
    {:presences_marked_before, 5},
    {:presences_marked_before, 6},
    {:presences_marked_before!, 4},
    {:presences_marked_before!, 5},
    {:presences_marked_before!, 6},
    {:query_to_presences_in_blocks, 3},
    {:query_to_presences_in_blocks, 4},
    {:query_to_presences_in_blocks, 5},
    {:query_to_presences_marked_before, 4},
    {:query_to_presences_marked_before, 5},
    {:query_to_presences_marked_before, 6},
    {:record_presence, 0},
    {:record_presence, 1},
    {:record_presence, 2},
    {:record_presence!, 0},
    {:record_presence!, 1},
    {:record_presence!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Keys.PostingKey, [
    {:can_choose_posting_key, 3},
    {:can_choose_posting_key, 4},
    {:can_choose_posting_key, 5},
    {:can_choose_posting_key?, 3},
    {:can_choose_posting_key?, 4},
    {:can_choose_posting_key?, 5},
    {:can_posting_key, 2},
    {:can_posting_key, 3},
    {:can_posting_key, 4},
    {:can_posting_key?, 2},
    {:can_posting_key?, 3},
    {:can_posting_key?, 4},
    {:can_posting_keys_of_accounts, 3},
    {:can_posting_keys_of_accounts, 4},
    {:can_posting_keys_of_accounts, 5},
    {:can_posting_keys_of_accounts?, 3},
    {:can_posting_keys_of_accounts?, 4},
    {:can_posting_keys_of_accounts?, 5},
    {:changeset_to_choose_posting_key, 2},
    {:changeset_to_choose_posting_key, 3},
    {:changeset_to_choose_posting_key, 4},
    {:choose_posting_key, 2},
    {:choose_posting_key, 3},
    {:choose_posting_key, 4},
    {:choose_posting_key!, 2},
    {:choose_posting_key!, 3},
    {:choose_posting_key!, 4},
    {:posting_key, 1},
    {:posting_key, 2},
    {:posting_key, 3},
    {:posting_key!, 1},
    {:posting_key!, 2},
    {:posting_key!, 3},
    {:posting_keys_of_accounts, 2},
    {:posting_keys_of_accounts, 3},
    {:posting_keys_of_accounts, 4},
    {:posting_keys_of_accounts!, 2},
    {:posting_keys_of_accounts!, 3},
    {:posting_keys_of_accounts!, 4},
    {:query_to_posting_key, 1},
    {:query_to_posting_key, 2},
    {:query_to_posting_key, 3},
    {:query_to_posting_keys_of_accounts, 2},
    {:query_to_posting_keys_of_accounts, 3},
    {:query_to_posting_keys_of_accounts, 4}
  ])

  delegate_interface(Regents.Keyfleet.Keys.AgentKey, [
    {:agent_keys_of_agents, 2},
    {:agent_keys_of_agents, 3},
    {:agent_keys_of_agents, 4},
    {:agent_keys_of_agents!, 2},
    {:agent_keys_of_agents!, 3},
    {:agent_keys_of_agents!, 4},
    {:agent_keys_of_person, 0},
    {:agent_keys_of_person, 1},
    {:agent_keys_of_person, 2},
    {:agent_keys_of_person!, 0},
    {:agent_keys_of_person!, 1},
    {:agent_keys_of_person!, 2},
    {:assign_agent, 3},
    {:assign_agent, 4},
    {:assign_agent, 5},
    {:assign_agent!, 3},
    {:assign_agent!, 4},
    {:assign_agent!, 5},
    {:can_agent_keys_of_agents, 3},
    {:can_agent_keys_of_agents, 4},
    {:can_agent_keys_of_agents, 5},
    {:can_agent_keys_of_agents?, 3},
    {:can_agent_keys_of_agents?, 4},
    {:can_agent_keys_of_agents?, 5},
    {:can_agent_keys_of_person, 1},
    {:can_agent_keys_of_person, 2},
    {:can_agent_keys_of_person, 3},
    {:can_agent_keys_of_person?, 1},
    {:can_agent_keys_of_person?, 2},
    {:can_agent_keys_of_person?, 3},
    {:can_assign_agent, 4},
    {:can_assign_agent, 5},
    {:can_assign_agent, 6},
    {:can_assign_agent?, 4},
    {:can_assign_agent?, 5},
    {:can_assign_agent?, 6},
    {:can_release_agent_key, 2},
    {:can_release_agent_key, 3},
    {:can_release_agent_key, 4},
    {:can_release_agent_key?, 2},
    {:can_release_agent_key?, 3},
    {:can_release_agent_key?, 4},
    {:changeset_to_assign_agent, 3},
    {:changeset_to_assign_agent, 4},
    {:changeset_to_assign_agent, 5},
    {:changeset_to_release_agent_key, 1},
    {:changeset_to_release_agent_key, 2},
    {:changeset_to_release_agent_key, 3},
    {:query_to_agent_keys_of_agents, 2},
    {:query_to_agent_keys_of_agents, 3},
    {:query_to_agent_keys_of_agents, 4},
    {:query_to_agent_keys_of_person, 0},
    {:query_to_agent_keys_of_person, 1},
    {:query_to_agent_keys_of_person, 2},
    {:release_agent_key, 1},
    {:release_agent_key, 2},
    {:release_agent_key, 3},
    {:release_agent_key!, 1},
    {:release_agent_key!, 2},
    {:release_agent_key!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Keys.EditsRestriction, [
    {:can_edits_restrictions_in_blocks, 4},
    {:can_edits_restrictions_in_blocks, 5},
    {:can_edits_restrictions_in_blocks, 6},
    {:can_edits_restrictions_in_blocks?, 4},
    {:can_edits_restrictions_in_blocks?, 5},
    {:can_edits_restrictions_in_blocks?, 6},
    {:can_edits_restrictions_recorded_since, 3},
    {:can_edits_restrictions_recorded_since, 4},
    {:can_edits_restrictions_recorded_since, 5},
    {:can_edits_restrictions_recorded_since?, 3},
    {:can_edits_restrictions_recorded_since?, 4},
    {:can_edits_restrictions_recorded_since?, 5},
    {:can_latest_edits_restrictions, 3},
    {:can_latest_edits_restrictions, 4},
    {:can_latest_edits_restrictions, 5},
    {:can_latest_edits_restrictions?, 3},
    {:can_latest_edits_restrictions?, 4},
    {:can_latest_edits_restrictions?, 5},
    {:can_record_edits_restriction, 1},
    {:can_record_edits_restriction, 2},
    {:can_record_edits_restriction, 3},
    {:can_record_edits_restriction?, 1},
    {:can_record_edits_restriction?, 2},
    {:can_record_edits_restriction?, 3},
    {:changeset_to_record_edits_restriction, 0},
    {:changeset_to_record_edits_restriction, 1},
    {:changeset_to_record_edits_restriction, 2},
    {:edits_restrictions_in_blocks, 3},
    {:edits_restrictions_in_blocks, 4},
    {:edits_restrictions_in_blocks, 5},
    {:edits_restrictions_in_blocks!, 3},
    {:edits_restrictions_in_blocks!, 4},
    {:edits_restrictions_in_blocks!, 5},
    {:edits_restrictions_recorded_since, 2},
    {:edits_restrictions_recorded_since, 3},
    {:edits_restrictions_recorded_since, 4},
    {:edits_restrictions_recorded_since!, 2},
    {:edits_restrictions_recorded_since!, 3},
    {:edits_restrictions_recorded_since!, 4},
    {:latest_edits_restrictions, 2},
    {:latest_edits_restrictions, 3},
    {:latest_edits_restrictions, 4},
    {:latest_edits_restrictions!, 2},
    {:latest_edits_restrictions!, 3},
    {:latest_edits_restrictions!, 4},
    {:query_to_edits_restrictions_in_blocks, 3},
    {:query_to_edits_restrictions_in_blocks, 4},
    {:query_to_edits_restrictions_in_blocks, 5},
    {:query_to_edits_restrictions_recorded_since, 2},
    {:query_to_edits_restrictions_recorded_since, 3},
    {:query_to_edits_restrictions_recorded_since, 4},
    {:query_to_latest_edits_restrictions, 2},
    {:query_to_latest_edits_restrictions, 3},
    {:query_to_latest_edits_restrictions, 4},
    {:record_edits_restriction, 0},
    {:record_edits_restriction, 1},
    {:record_edits_restriction, 2},
    {:record_edits_restriction!, 0},
    {:record_edits_restriction!, 1},
    {:record_edits_restriction!, 2}
  ])
end
