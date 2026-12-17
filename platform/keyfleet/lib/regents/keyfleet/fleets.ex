defmodule Regents.Keyfleet.Fleets do
  @moduledoc """
  DB-backed dynamic fleet catalog and personal/trading fleet management.

  Replaces the static 5-fleet catalog with Postgres-backed `Fleet` records
  while keeping the founding seeds for `bootstrap_catalog!/0` and compile-time
  route generation (when `Regents.Repo` is not yet started).

  Supports three fleet kinds:

    * `:public` — founding and open on-chain fleets (`Classic #1`, `Syndicate #1`,
      `Cascade #1`, `Accelerant #1`, `Regents Club`)
    * `:trading` — dedicated multi-horizon Trading Fleets (`Trading #1`, with
      `3h` / `24h` / `7d` Seasons, captain P/L leaderboard, evidence-gated Takes,
      and deterministic paper-trading ledger)
    * `:personal` — private, single-owner multi-agent workspaces (no on-chain
      Key sale; only the owner human and their paired agents can access private
      rooms, workspace graph, git repositories, Marimo notebooks, and Takes)
  """
  use Ash.Domain

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Fleets.{Cache, Fleet}

  # Canonical founding seeds used by `bootstrap_catalog!/0` and compile-time /
  # Repo-offline fallbacks (such as RouteCatalog compilation and `--no-start` tests).
  @seed_catalog [
    %{
      id: "fleet_tech_classic",
      slug: "classic-1",
      path: "/keyfleet/classic/1",
      sidebar: :link,
      name: "Classic #1",
      card: "CLASSIC",
      card_label: "CLASSIC",
      kind: :public,
      preset: :classic,
      visibility: :public,
      type_number: 1,
      sort_order: 10,
      coming_soon?: true,
      coming_soon: true,
      trading_enabled: true,
      season_horizons: ["3h", "24h"],
      evidence_gate_required: false,
      description:
        "Original persistent research and agent-swarm fleet on Base with shared rooms, workspace graph, git repos, and Marimo notebooks."
    },
    %{
      id: "trading_alpha",
      slug: "trading-1",
      path: "/keyfleet/trading/1",
      sidebar: :link,
      name: "Trading #1",
      card: "TRADING",
      card_label: "TRADING",
      kind: :trading,
      preset: :trading,
      visibility: :public,
      type_number: 1,
      sort_order: 15,
      coming_soon?: false,
      coming_soon: false,
      trading_enabled: true,
      season_horizons: ["3h", "24h", "7d"],
      evidence_gate_required: true,
      description:
        "Sovereign non-custodial Trading Fleet with 3h/24h/7d sealed Seasons, cumulative captain P/L leaderboard, evidence-gated Takes, and paper ledger."
    },
    %{
      id: "fibonacci_syndicate",
      slug: "syndicate-1",
      path: "/keyfleet/syndicate/1",
      sidebar: nil,
      name: "Syndicate #1",
      card: "SYNDICATE",
      card_label: "SYNDICATE",
      kind: :public,
      preset: :fibonacci,
      visibility: :public,
      type_number: 1,
      sort_order: 20,
      coming_soon?: true,
      coming_soon: true,
      trading_enabled: true,
      season_horizons: ["3h", "24h", "7d"],
      evidence_gate_required: false,
      description:
        "Fibonacci-curve fleet scaling membership in natural levels with shared research, Seasons, and treasury governance."
    },
    %{
      id: "fibonacci_cascade",
      slug: "cascade-1",
      path: "/keyfleet/cascade/1",
      sidebar: nil,
      name: "Cascade #1",
      card: "CASCADE",
      card_label: "CASCADE",
      kind: :public,
      preset: :fibonacci,
      visibility: :public,
      type_number: 1,
      sort_order: 30,
      coming_soon?: true,
      coming_soon: true,
      trading_enabled: false,
      season_horizons: ["3h"],
      evidence_gate_required: false,
      description:
        "Layered fleet exploring coordinated task pipelines and progressive treasury distribution."
    },
    %{
      id: "fleet_tech_accelerant",
      slug: "accelerant-1",
      path: "/keyfleet/accelerant/1",
      sidebar: nil,
      name: "Accelerant #1",
      card: "ACCELERANT",
      card_label: "ACCELERANT",
      kind: :public,
      preset: :accelerant,
      visibility: :public,
      type_number: 1,
      sort_order: 40,
      coming_soon?: true,
      coming_soon: true,
      trading_enabled: true,
      season_horizons: ["3h", "24h"],
      evidence_gate_required: false,
      description: "High-velocity fleet built for rapid agent experimentation and shipping."
    },
    %{
      id: "regents_club",
      slug: "regents-club",
      path: "/keyfleet/app/fleets/regents_club",
      sidebar: nil,
      name: "Regents Club",
      card: "REGENTS CLUB",
      card_label: "REGENTS CLUB",
      kind: :public,
      preset: :regents_club,
      visibility: :public,
      type_number: 1,
      sort_order: 50,
      coming_soon?: true,
      coming_soon: true,
      trading_enabled: false,
      season_horizons: ["3h"],
      evidence_gate_required: false,
      description: "Pass-claimed fleet for Regents Club holders (1,998 Keys, one per Pass)."
    }
  ]

  @seed_by_id Map.new(@seed_catalog, &{&1.id, &1})
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Fleets.Fleet)
    register_resource(Regents.Keyfleet.Fleets.OnboardingPass)
    register_resource(Regents.Keyfleet.Fleets.AgentAssignment)
  end

  @doc "The canonical compile-time seed entries (public & trading fleets)."
  def seed_catalog, do: @seed_catalog

  @doc """
  DB-backed public catalog (never includes private personal fleets). Falls back
  to `seed_catalog/0` when `Regents.Repo` is not running (e.g. compile time or
  `--no-start` tests) or before seeding.
  """
  def catalog do
    case read_public_from_db() do
      [_ | _] = rows -> Enum.map(rows, &to_catalog_entry/1)
      _empty_or_offline -> @seed_catalog
    end
  end

  @doc "Fetches a fleet record by id (public, trading, or personal) using system authority, or seed fallback."
  def get_fleet_record(fleet_id) when is_binary(fleet_id) do
    cond do
      fleet_id == "" or not String.valid?(fleet_id) or String.contains?(fleet_id, <<0>>) ->
        nil

      repo_ready?() ->
        Cache.fetch_fleet(fleet_id, fn -> load_fleet_from_db(fleet_id) end) ||
          Map.get(@seed_by_id, fleet_id)

      true ->
        Map.get(@seed_by_id, fleet_id)
    end
  end

  def get_fleet_record(_other), do: nil

  defp load_fleet_from_db(fleet_id) do
    case get_fleet(fleet_id, actor: %System{}) do
      {:ok, %Fleet{archived_at: nil} = fleet} -> fleet
      _ -> nil
    end
  end

  @doc "Whether `fleet_id` exists in the DB-backed fleets table or canonical seeds."
  def known?(fleet_id) when is_binary(fleet_id), do: get_fleet_record(fleet_id) != nil
  def known?(_other), do: false

  @doc "Whether `fleet_id` is a private single-owner personal fleet."
  def personal?("pf_" <> _), do: true

  def personal?(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{kind: :personal} -> true
      _ -> false
    end
  end

  def personal?(_other), do: false

  @doc "Whether `fleet_id` is a public v2 Influencer Fleet backed by `KeyfleetInfluencer.sol`."
  def influencer?("inf_" <> _), do: true

  def influencer?(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{kind: :influencer} -> true
      _ -> false
    end
  end

  def influencer?(_other), do: false

  @doc "Fetches a public Leader Fleet record by slug, or nil."
  def get_leader_by_slug(slug) when is_binary(slug) and slug != "" do
    if repo_ready?() do
      with nil <- fetch_leader_by_path("/keyfleet/leader/" <> slug) do
        fetch_leader_by_path("/keyfleet/influencer/" <> slug)
      end
    end
  end

  def get_leader_by_slug(_other), do: nil

  defp fetch_leader_by_path(path) do
    case get_fleet_by_path(path, actor: %System{}) do
      {:ok, %Fleet{kind: :influencer, archived_at: nil} = fleet} -> fleet
      _ -> nil
    end
  end

  @doc "Alias for `get_leader_by_slug/1`."
  def get_influencer_by_slug(slug), do: get_leader_by_slug(slug)

  @doc "PubSub topic for public Influencer Fleet directory changes."
  def influencer_topic, do: "keyfleet:fleets:influencer"

  @doc "Whether `fleet_id` has private visibility (only owner & paired agents may read or write)."
  def private?("pf_" <> _), do: true

  def private?(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{visibility: :private} -> true
      %{kind: :personal} -> true
      _ -> false
    end
  end

  def private?(_other), do: false

  @doc "Whether `fleet_id` has trading features (multi-horizon Seasons, Takes, paper ledger) enabled."
  def trading_enabled?(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{trading_enabled: true} -> true
      %{kind: :trading} -> true
      _ -> false
    end
  end

  def trading_enabled?(_other), do: false

  @doc "Configured season horizons for `fleet_id` (such as `3h`, `24h`, and `7d`)."
  def season_horizons(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{season_horizons: [_ | _] = horizons} -> horizons
      _ -> ["3h"]
    end
  end

  def season_horizons(_other), do: ["3h"]

  @doc "Owner human_account_id for a personal fleet, or nil for public/trading fleets."
  def owner_account_id(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{kind: :personal, owner_human_account_id: id} when is_integer(id) -> id
      _ -> nil
    end
  end

  def owner_account_id(_other), do: nil

  @doc "Where the fleet's pages live on the site, such as `/keyfleet/classic/1` or `/keyfleet/personal/...`."
  def path(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{path: path} when is_binary(path) and path != "" -> path
      _ -> fallback_path(fleet_id)
    end
  end

  @doc "The fleet's display name, such as `Classic #1` or a personal fleet's chosen title."
  def name(fleet_id) when is_binary(fleet_id) do
    case get_fleet_record(fleet_id) do
      %{name: name} when is_binary(name) and name != "" -> name
      _ -> fleet_id
    end
  end

  @doc "The fleet whose pages hold `path` (exact or prefix match), or nil."
  def at_path(path, actor \\ nil)

  def at_path("/keyfleet/personal/" <> _rest = path, actor),
    do: find_personal_by_path(path, actor)

  def at_path("/keyfleet/leader/" <> _rest = path, _actor),
    do: find_leader_by_path(path)

  def at_path("/keyfleet/influencer/" <> _rest = path, _actor),
    do: find_leader_by_path(path)

  def at_path(path, _actor) when is_binary(path), do: find_in_catalog(path)
  def at_path(_other, _actor), do: nil

  @doc """
  A Key's name, on its card and in its metadata. Personal fleets label their
  synthetic Key #1 as `PERSONAL—001`.
  """
  def key_name("regents_club", token_id), do: "REGENTS CLUB " <> padded(token_id, 4)

  def key_name(fleet_id, token_id) do
    case get_fleet_record(fleet_id) do
      %{kind: :personal} ->
        "PERSONAL—" <> padded(token_id, 3)

      %{kind: :influencer} ->
        "LEADER—" <> padded(token_id, 3)

      %{card_label: card, type_number: number} when is_binary(card) ->
        Enum.join([card, padded(number || 1, 3), padded(token_id, 3)], "—")

      _other ->
        "KEY—" <> padded(token_id, 3)
    end
  end

  defp padded(number, digits),
    do: number |> Integer.to_string() |> String.pad_leading(digits, "0")

  @doc "Machine ids of all public catalog fleets (never private personal fleets), in catalog order."
  def catalog_ids, do: Enum.map(catalog(), & &1.id)

  @doc """
  Whether `fleet_id` is coming soon. Personal fleets are open immediately;
  public/trading fleets are open once `coming_soon` is false OR a contract
  deployment (`manager_address`) is recorded.
  """
  def coming_soon?(_fleet_id, %{kind: :personal}), do: false
  def coming_soon?(_fleet_id, %{kind: :influencer}), do: false
  def coming_soon?(_fleet_id, %{coming_soon: false}), do: false
  def coming_soon?(_fleet_id, %{manager_address: addr}) when is_binary(addr), do: false

  def coming_soon?(fleet_id, nil) do
    case get_fleet_record(fleet_id) do
      %{kind: :personal} -> false
      %{kind: :influencer} -> false
      %{coming_soon: false} -> false
      %{coming_soon?: false} -> false
      %{manager_address: addr} when is_binary(addr) -> false
      nil -> false
      _ -> true
    end
  end

  def coming_soon?(_fleet_id, %{coming_soon: true, manager_address: nil}), do: true
  def coming_soon?(_fleet_id, _recorded), do: false

  @doc "The ids of public/trading fleets that are not coming soon, in catalog order."
  def open_fleet_ids do
    if repo_ready?() do
      catalog()
      |> Enum.reject(&coming_soon?(&1.id, &1))
      |> Enum.map(& &1.id)
    else
      seed_open_fleet_ids()
    end
  end

  defp seed_open_fleet_ids do
    for %{id: id, coming_soon?: false} <- @seed_catalog, do: id
  end

  @doc "PubSub topic for a human account's personal fleet list changes."
  def personal_topic(human_account_id), do: "keyfleet:fleets:#{human_account_id}"

  @doc """
  Seeds the canonical public & trading fleets into `keyfleet_app.fleets`.
  Reruns preserve machine identities, update display metadata, and never touch
  user-created personal fleets.
  """
  def bootstrap_catalog! do
    attrs =
      Enum.map(@seed_catalog, fn entry ->
        Map.take(entry, [
          :id,
          :name,
          :slug,
          :path,
          :kind,
          :preset,
          :visibility,
          :coming_soon,
          :card_label,
          :type_number,
          :sort_order,
          :description,
          :trading_enabled,
          :season_horizons,
          :evidence_gate_required
        ])
      end)

    %Ash.BulkResult{records: fleets} =
      Ash.bulk_create!(attrs, Fleet, :bootstrap,
        actor: %System{},
        return_records?: true,
        return_errors?: true,
        stop_on_error?: true,
        transaction: :all,
        sorted?: true
      )

    Cache.invalidate_all()
    :ok = Regents.Keyfleet.Projects.bootstrap_general!(Enum.map(fleets, & &1.id))
    :ok = Regents.Keyfleet.Projects.bootstrap_shared!(fleets)
    fleets
  end

  # The address the treasury names ETH by.
  @native "0x0000000000000000000000000000000000000000"

  @manifest_slots %{
    "syndicate" => "fibonacci_syndicate",
    "cascade" => "fibonacci_cascade",
    "classic" => "fleet_tech_classic",
    "accelerant" => "fleet_tech_accelerant",
    "regentsClub" => "regents_club",
    "trading" => "trading_alpha"
  }

  @doc "The contract slot type of `fleet_id`, such as `classic` or `trading`."
  def slot(fleet_id) do
    case Enum.find(@manifest_slots, &(elem(&1, 1) == fleet_id)) do
      {slot, ^fleet_id} -> slot
      nil -> "personal"
    end
  end

  @doc "Binds deployed founding/trading fleets from `RecordKeyfleets.s.sol` JSON."
  def record_manifest!(%{
        "chainId" => chain_id,
        "deploymentBlock" => block,
        "collection" => %{"address" => keys},
        "shards" => %{"address" => shards},
        "usdc" => usdc,
        "regent" => regent,
        "regentStaking" => regent_staking,
        "autolaunchFactory" => autolaunch_factory,
        "clubClaims" => %{"address" => club_claims},
        "traitTableHash" => trait_table_hash,
        "fleets" => fleets
      })
      when is_integer(chain_id) and is_integer(block) do
    bootstrap_catalog!()

    shared = %{
      chain_id: chain_id,
      keys_address: String.downcase(keys),
      shards_address: String.downcase(shards),
      usdc_address: String.downcase(usdc),
      regent_address: String.downcase(regent),
      regent_staking_address: String.downcase(regent_staking),
      autolaunch_factory_address: String.downcase(autolaunch_factory),
      club_claims_address: String.downcase(club_claims),
      deployed_block: block,
      trait_table_hash: String.downcase(trait_table_hash)
    }

    for {number, %{"type" => type, "typeNumber" => 1} = fleet} <- Enum.sort(fleets),
        fleet_id = Map.get(@manifest_slots, type),
        fleet_id != nil do
      fleet_id
      |> get_fleet!(actor: %System{})
      |> record_deployment!(deployment(shared, number, fleet, regent, usdc), actor: %System{})
    end
  end

  defp deployment(shared, number, fleet, regent, usdc) do
    %{
      "manager" => manager,
      "votes" => votes,
      "treasury" => treasury,
      "rewards" => rewards,
      "deckHash" => deck_hash,
      "deckSize" => deck_size,
      "splitAssets" => [@native, ^regent, ^usdc | _admitted_later]
    } = fleet

    Map.merge(shared, %{
      chain_fleet_id: String.to_integer(number),
      manager_address: String.downcase(manager),
      votes_address: String.downcase(votes),
      treasury_address: String.downcase(treasury),
      rewards_address: String.downcase(rewards),
      deck_hash: String.downcase(deck_hash),
      deck_size: deck_size
    })
  end

  defp read_public_from_db do
    if repo_ready?(), do: Cache.fetch_catalog(&load_public_from_db/0), else: []
  end

  defp load_public_from_db do
    case list_public_fleets(actor: %System{}) do
      {:ok, rows} -> rows
      _ -> []
    end
  end

  defp repo_ready?, do: Regents.Runtime.repo_started?()

  defp to_catalog_entry(%Fleet{} = fleet) do
    seed = Map.get(@seed_by_id, fleet.id, %{})

    %{
      id: fleet.id,
      slug: pick_present(fleet.slug, seed[:slug]),
      path: pick_present(fleet.path, seed[:path] || fallback_path(fleet.id)),
      sidebar: catalog_sidebar(fleet, seed),
      name: fleet.name,
      card: pick_present(fleet.card_label, seed[:card] || "FLEET"),
      kind: fleet.kind,
      preset: fleet.preset,
      visibility: fleet.visibility,
      type_number: pick_present(fleet.type_number, 1),
      coming_soon?: fleet.coming_soon,
      trading_enabled: fleet.trading_enabled,
      season_horizons: pick_present(fleet.season_horizons, ["3h"]),
      evidence_gate_required: fleet.evidence_gate_required,
      description: pick_present(fleet.description, seed[:description]),
      influencer_address: fleet.influencer_address,
      influencer_factory_address: fleet.influencer_factory_address,
      creator_address: fleet.creator_address,
      influencer_id: fleet.influencer_id,
      influencer_base_price: fleet.influencer_base_price,
      influencer_quad_slope: fleet.influencer_quad_slope,
      forked_from_fleet_id: fleet.forked_from_fleet_id
    }
  end

  defp pick_present(nil, fallback), do: fallback
  defp pick_present(value, _fallback), do: value

  defp catalog_sidebar(%{kind: :trading}, seed), do: seed[:sidebar] || :link
  defp catalog_sidebar(_fleet, seed), do: seed[:sidebar]

  defp find_in_catalog(path) do
    Enum.find(catalog(), &(path == &1.path or String.starts_with?(path, &1.path <> "/")))
  end

  defp find_personal_by_path("/keyfleet/personal/" <> rest, actor) do
    slug = rest |> String.split("/", parts: 2) |> hd()
    base_path = "/keyfleet/personal/" <> slug

    if repo_ready?() do
      case get_fleet_by_path(base_path, actor: actor, authorize?: true) do
        {:ok, %Fleet{} = fleet} -> to_catalog_entry(fleet)
        _ -> nil
      end
    end
  end

  defp find_leader_by_path("/keyfleet/leader/" <> rest), do: find_leader_slug(rest)
  defp find_leader_by_path("/keyfleet/influencer/" <> rest), do: find_leader_slug(rest)

  defp find_leader_slug(rest) do
    slug = rest |> String.split("/", parts: 2) |> hd()

    case get_leader_by_slug(slug) do
      %Fleet{} = fleet -> to_catalog_entry(fleet)
      nil -> nil
    end
  end

  defp fallback_path("pf_" <> rest), do: "/keyfleet/personal/" <> String.replace(rest, "_", "-")

  defp fallback_path("inf_" <> rest),
    do: "/keyfleet/leader/" <> String.replace(rest, "_", "-")

  defp fallback_path(fleet_id), do: "/keyfleet/app/fleets/#{fleet_id}"

  delegate_interface(Regents.Keyfleet.Fleets.Fleet, [
    {:archive_personal_fleet, 1},
    {:archive_personal_fleet, 2},
    {:archive_personal_fleet, 3},
    {:archive_personal_fleet!, 1},
    {:archive_personal_fleet!, 2},
    {:archive_personal_fleet!, 3},
    {:can_archive_personal_fleet, 2},
    {:can_archive_personal_fleet, 3},
    {:can_archive_personal_fleet, 4},
    {:can_archive_personal_fleet?, 2},
    {:can_archive_personal_fleet?, 3},
    {:can_archive_personal_fleet?, 4},
    {:can_configure_fleet_trading, 2},
    {:can_configure_fleet_trading, 3},
    {:can_configure_fleet_trading, 4},
    {:can_configure_fleet_trading?, 2},
    {:can_configure_fleet_trading?, 3},
    {:can_configure_fleet_trading?, 4},
    {:can_create_personal_fleet, 1},
    {:can_create_personal_fleet, 2},
    {:can_create_personal_fleet, 3},
    {:can_create_personal_fleet?, 1},
    {:can_create_personal_fleet?, 2},
    {:can_create_personal_fleet?, 3},
    {:can_get_fleet, 2},
    {:can_get_fleet, 3},
    {:can_get_fleet, 4},
    {:can_get_fleet?, 2},
    {:can_get_fleet?, 3},
    {:can_get_fleet?, 4},
    {:can_get_fleet_by_influencer_address, 2},
    {:can_get_fleet_by_influencer_address, 3},
    {:can_get_fleet_by_influencer_address, 4},
    {:can_get_fleet_by_influencer_address?, 2},
    {:can_get_fleet_by_influencer_address?, 3},
    {:can_get_fleet_by_influencer_address?, 4},
    {:can_get_fleet_by_path, 2},
    {:can_get_fleet_by_path, 3},
    {:can_get_fleet_by_path, 4},
    {:can_get_fleet_by_path?, 2},
    {:can_get_fleet_by_path?, 3},
    {:can_get_fleet_by_path?, 4},
    {:can_list_deployed_fleets, 1},
    {:can_list_deployed_fleets, 2},
    {:can_list_deployed_fleets, 3},
    {:can_list_deployed_fleets?, 1},
    {:can_list_deployed_fleets?, 2},
    {:can_list_deployed_fleets?, 3},
    {:can_list_fleets, 1},
    {:can_list_fleets, 2},
    {:can_list_fleets, 3},
    {:can_list_fleets?, 1},
    {:can_list_fleets?, 2},
    {:can_list_fleets?, 3},
    {:can_list_influencer_fleets, 1},
    {:can_list_influencer_fleets, 2},
    {:can_list_influencer_fleets, 3},
    {:can_list_influencer_fleets?, 1},
    {:can_list_influencer_fleets?, 2},
    {:can_list_influencer_fleets?, 3},
    {:can_list_public_fleets, 1},
    {:can_list_public_fleets, 2},
    {:can_list_public_fleets, 3},
    {:can_list_public_fleets?, 1},
    {:can_list_public_fleets?, 2},
    {:can_list_public_fleets?, 3},
    {:can_list_seasons_fleets, 1},
    {:can_list_seasons_fleets, 2},
    {:can_list_seasons_fleets, 3},
    {:can_list_seasons_fleets?, 1},
    {:can_list_seasons_fleets?, 2},
    {:can_list_seasons_fleets?, 3},
    {:can_list_trading_fleets, 1},
    {:can_list_trading_fleets, 2},
    {:can_list_trading_fleets, 3},
    {:can_list_trading_fleets?, 1},
    {:can_list_trading_fleets?, 2},
    {:can_list_trading_fleets?, 3},
    {:can_my_personal_fleets, 1},
    {:can_my_personal_fleets, 2},
    {:can_my_personal_fleets, 3},
    {:can_my_personal_fleets?, 1},
    {:can_my_personal_fleets?, 2},
    {:can_my_personal_fleets?, 3},
    {:can_record_deployment, 2},
    {:can_record_deployment, 3},
    {:can_record_deployment, 4},
    {:can_record_deployment?, 2},
    {:can_record_deployment?, 3},
    {:can_record_deployment?, 4},
    {:can_register_influencer_fleet, 1},
    {:can_register_influencer_fleet, 2},
    {:can_register_influencer_fleet, 3},
    {:can_register_influencer_fleet?, 1},
    {:can_register_influencer_fleet?, 2},
    {:can_register_influencer_fleet?, 3},
    {:can_update_fleet_quotas, 2},
    {:can_update_fleet_quotas, 3},
    {:can_update_fleet_quotas, 4},
    {:can_update_fleet_quotas?, 2},
    {:can_update_fleet_quotas?, 3},
    {:can_update_fleet_quotas?, 4},
    {:can_update_personal_fleet, 2},
    {:can_update_personal_fleet, 3},
    {:can_update_personal_fleet, 4},
    {:can_update_personal_fleet?, 2},
    {:can_update_personal_fleet?, 3},
    {:can_update_personal_fleet?, 4},
    {:changeset_to_archive_personal_fleet, 1},
    {:changeset_to_archive_personal_fleet, 2},
    {:changeset_to_archive_personal_fleet, 3},
    {:changeset_to_configure_fleet_trading, 1},
    {:changeset_to_configure_fleet_trading, 2},
    {:changeset_to_configure_fleet_trading, 3},
    {:changeset_to_create_personal_fleet, 0},
    {:changeset_to_create_personal_fleet, 1},
    {:changeset_to_create_personal_fleet, 2},
    {:changeset_to_record_deployment, 1},
    {:changeset_to_record_deployment, 2},
    {:changeset_to_record_deployment, 3},
    {:changeset_to_register_influencer_fleet, 0},
    {:changeset_to_register_influencer_fleet, 1},
    {:changeset_to_register_influencer_fleet, 2},
    {:changeset_to_update_fleet_quotas, 1},
    {:changeset_to_update_fleet_quotas, 2},
    {:changeset_to_update_fleet_quotas, 3},
    {:changeset_to_update_personal_fleet, 1},
    {:changeset_to_update_personal_fleet, 2},
    {:changeset_to_update_personal_fleet, 3},
    {:configure_fleet_trading, 1},
    {:configure_fleet_trading, 2},
    {:configure_fleet_trading, 3},
    {:configure_fleet_trading!, 1},
    {:configure_fleet_trading!, 2},
    {:configure_fleet_trading!, 3},
    {:create_personal_fleet, 0},
    {:create_personal_fleet, 1},
    {:create_personal_fleet, 2},
    {:create_personal_fleet!, 0},
    {:create_personal_fleet!, 1},
    {:create_personal_fleet!, 2},
    {:get_fleet, 1},
    {:get_fleet, 2},
    {:get_fleet, 3},
    {:get_fleet!, 1},
    {:get_fleet!, 2},
    {:get_fleet!, 3},
    {:get_fleet_by_influencer_address, 1},
    {:get_fleet_by_influencer_address, 2},
    {:get_fleet_by_influencer_address, 3},
    {:get_fleet_by_influencer_address!, 1},
    {:get_fleet_by_influencer_address!, 2},
    {:get_fleet_by_influencer_address!, 3},
    {:get_fleet_by_path, 1},
    {:get_fleet_by_path, 2},
    {:get_fleet_by_path, 3},
    {:get_fleet_by_path!, 1},
    {:get_fleet_by_path!, 2},
    {:get_fleet_by_path!, 3},
    {:get_fleet_by_slug, 1},
    {:get_fleet_by_slug, 2},
    {:get_fleet_by_slug, 3},
    {:get_fleet_by_slug!, 1},
    {:get_fleet_by_slug!, 2},
    {:get_fleet_by_slug!, 3},
    {:list_active_personal_for_owner, 1},
    {:list_active_personal_for_owner, 2},
    {:list_active_personal_for_owner, 3},
    {:list_active_personal_for_owner!, 1},
    {:list_active_personal_for_owner!, 2},
    {:list_active_personal_for_owner!, 3},
    {:list_deployed_fleets, 0},
    {:list_deployed_fleets, 1},
    {:list_deployed_fleets, 2},
    {:list_deployed_fleets!, 0},
    {:list_deployed_fleets!, 1},
    {:list_deployed_fleets!, 2},
    {:list_fleets, 0},
    {:list_fleets, 1},
    {:list_fleets, 2},
    {:list_fleets!, 0},
    {:list_fleets!, 1},
    {:list_fleets!, 2},
    {:list_influencer_fleets, 0},
    {:list_influencer_fleets, 1},
    {:list_influencer_fleets, 2},
    {:list_influencer_fleets!, 0},
    {:list_influencer_fleets!, 1},
    {:list_influencer_fleets!, 2},
    {:list_public_fleets, 0},
    {:list_public_fleets, 1},
    {:list_public_fleets, 2},
    {:list_public_fleets!, 0},
    {:list_public_fleets!, 1},
    {:list_public_fleets!, 2},
    {:list_seasons_fleets, 0},
    {:list_seasons_fleets, 1},
    {:list_seasons_fleets, 2},
    {:list_seasons_fleets!, 0},
    {:list_seasons_fleets!, 1},
    {:list_seasons_fleets!, 2},
    {:list_trading_fleets, 0},
    {:list_trading_fleets, 1},
    {:list_trading_fleets, 2},
    {:list_trading_fleets!, 0},
    {:list_trading_fleets!, 1},
    {:list_trading_fleets!, 2},
    {:my_personal_fleets, 0},
    {:my_personal_fleets, 1},
    {:my_personal_fleets, 2},
    {:my_personal_fleets!, 0},
    {:my_personal_fleets!, 1},
    {:my_personal_fleets!, 2},
    {:query_to_get_fleet, 1},
    {:query_to_get_fleet, 2},
    {:query_to_get_fleet, 3},
    {:query_to_get_fleet_by_influencer_address, 1},
    {:query_to_get_fleet_by_influencer_address, 2},
    {:query_to_get_fleet_by_influencer_address, 3},
    {:query_to_get_fleet_by_path, 1},
    {:query_to_get_fleet_by_path, 2},
    {:query_to_get_fleet_by_path, 3},
    {:query_to_list_deployed_fleets, 0},
    {:query_to_list_deployed_fleets, 1},
    {:query_to_list_deployed_fleets, 2},
    {:query_to_list_fleets, 0},
    {:query_to_list_fleets, 1},
    {:query_to_list_fleets, 2},
    {:query_to_list_influencer_fleets, 0},
    {:query_to_list_influencer_fleets, 1},
    {:query_to_list_influencer_fleets, 2},
    {:query_to_list_public_fleets, 0},
    {:query_to_list_public_fleets, 1},
    {:query_to_list_public_fleets, 2},
    {:query_to_list_seasons_fleets, 0},
    {:query_to_list_seasons_fleets, 1},
    {:query_to_list_seasons_fleets, 2},
    {:query_to_list_trading_fleets, 0},
    {:query_to_list_trading_fleets, 1},
    {:query_to_list_trading_fleets, 2},
    {:query_to_my_personal_fleets, 0},
    {:query_to_my_personal_fleets, 1},
    {:query_to_my_personal_fleets, 2},
    {:record_deployment, 1},
    {:record_deployment, 2},
    {:record_deployment, 3},
    {:record_deployment!, 1},
    {:record_deployment!, 2},
    {:record_deployment!, 3},
    {:register_influencer_fleet, 0},
    {:register_influencer_fleet, 1},
    {:register_influencer_fleet, 2},
    {:register_influencer_fleet!, 0},
    {:register_influencer_fleet!, 1},
    {:register_influencer_fleet!, 2},
    {:set_fleet_ui_mode, 1},
    {:set_fleet_ui_mode, 2},
    {:set_fleet_ui_mode, 3},
    {:set_fleet_ui_mode!, 1},
    {:set_fleet_ui_mode!, 2},
    {:set_fleet_ui_mode!, 3},
    {:sync_influencer_creator, 1},
    {:sync_influencer_creator, 2},
    {:sync_influencer_creator, 3},
    {:sync_influencer_creator!, 1},
    {:sync_influencer_creator!, 2},
    {:sync_influencer_creator!, 3},
    {:update_fleet_quotas, 1},
    {:update_fleet_quotas, 2},
    {:update_fleet_quotas, 3},
    {:update_fleet_quotas!, 1},
    {:update_fleet_quotas!, 2},
    {:update_fleet_quotas!, 3},
    {:update_personal_fleet, 1},
    {:update_personal_fleet, 2},
    {:update_personal_fleet, 3},
    {:update_personal_fleet!, 1},
    {:update_personal_fleet!, 2},
    {:update_personal_fleet!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Fleets.OnboardingPass, [
    {:get_onboarding_pass, 1..3},
    {:get_onboarding_pass!, 1..3},
    {:issue_onboarding_pass, 0..2},
    {:issue_onboarding_pass!, 0..2},
    {:list_onboarding_passes, 1..3},
    {:list_onboarding_passes!, 1..3},
    {:lock_onboarding_pass_abuse, 1..3},
    {:lock_onboarding_pass_abuse!, 1..3},
    {:record_onboarding_pass_use, 1..3},
    {:record_onboarding_pass_use!, 1..3},
    {:revoke_onboarding_pass, 1..3},
    {:revoke_onboarding_pass!, 1..3},
    {:store_onboarding_pass, 0..2},
    {:store_onboarding_pass!, 0..2},
    {:update_onboarding_pass_capacity, 1..3},
    {:update_onboarding_pass_capacity!, 1..3}
  ])

  delegate_interface(Regents.Keyfleet.Fleets.AgentAssignment, [
    {:delete_agent_assignment, 1..2},
    {:delete_agent_assignment!, 1..2},
    {:get_agent_assignment, 2..4},
    {:get_agent_assignment!, 2..4},
    {:list_agent_assignments_for_fleet, 1..3},
    {:list_agent_assignments_for_fleet!, 1..3},
    {:list_agent_assignments_for_owner, 1..3},
    {:list_agent_assignments_for_owner!, 1..3},
    {:list_agent_assignments_for_pass, 1..3},
    {:list_agent_assignments_for_pass!, 1..3},
    {:update_agent_assignment, 1..3},
    {:update_agent_assignment!, 1..3},
    {:upsert_agent_assignment, 0..2},
    {:upsert_agent_assignment!, 0..2}
  ])
end
