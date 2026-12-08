defmodule Regents.Keyfleet.Fleets.Fleet do
  @moduledoc """
  A DB-backed Keyfleet fleet — public founding fleet, dedicated Trading Fleet,
  or private single-owner Personal Fleet — with its dynamic preset, routing
  path, visibility, per-fleet code/notebook provisioning limits, trading
  horizons, and optional on-chain contract deployment.

  Public/trading fleets backed by on-chain Key contracts record their full
  17-field deployment atomically (`:record_deployment`). Private single-owner
  Personal Fleets (`kind: :personal, visibility: :private`) have no on-chain
  Key sale: only their owner (`owner_human_account_id`) and that owner's paired
  agents have member standing (synthetic Key #1) for private rooms, workspace
  graph, git repositories, and Marimo notebooks.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Fleets,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  require Ash.Query

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.Fleets.Changes.{BuildInfluencerFleet, BuildPersonalFleet}
  alias Regents.Keyfleet.Fleets.Checks.FleetVisibility
  alias Regents.Keyfleet.Fleets.Validations.PersonalFleetLimit

  # `KeyfleetKeys.TOKEN_ID_STRIDE`: a Key's token id is its fleet's number
  # times this, plus its Key number.
  @token_id_stride 10_000_000_000

  @kinds [:public, :personal, :trading, :influencer]
  @presets [:classic, :fibonacci, :accelerant, :regents_club, :personal, :trading, :influencer]
  @visibilities [:public, :private]
  @ui_modes [:standard, :developer]

  @addresses [
    :keys_address,
    :manager_address,
    :rewards_address,
    :votes_address,
    :treasury_address,
    :shards_address,
    :usdc_address,
    :regent_address,
    :regent_staking_address,
    :autolaunch_factory_address,
    :club_claims_address
  ]

  @deployment [:chain_id, :chain_fleet_id] ++
                @addresses ++ [:deployed_block, :trait_table_hash, :deck_hash, :deck_size]

  @doc "The fields a deployment records, every one of them required."
  def deployment_fields, do: @deployment

  @doc "Allowed fleet kinds."
  def kinds, do: @kinds

  @doc "Allowed fleet presets."
  def presets, do: @presets

  @doc "Whether `number` can be a fleet's Key number: from 1 to 9,999,999,999."
  def key_number?(number), do: is_integer(number) and number > 0 and number < @token_id_stride

  @doc "The token id on the chain of the fleet's Key `key_number`."
  def onchain_token_id(%{chain_fleet_id: fleet}, key_number)
      when is_integer(fleet) and key_number > 0 and key_number < @token_id_stride,
      do: fleet * @token_id_stride + key_number

  @doc """
  The fleet's Key number of the chain's token id `token_id`: `{:ok, number}`,
  or `:foreign` for a token of another fleet.
  """
  def key_number(%{chain_fleet_id: fleet}, token_id) when is_integer(token_id) do
    case {div(token_id, @token_id_stride), rem(token_id, @token_id_stride)} do
      {^fleet, number} when number > 0 -> {:ok, number}
      _other -> :foreign
    end
  end

  @doc """
  Whether the fleet's Key `key_number` is dealt its card by number, the deck's
  card N for Key N, rather than drawn: every Key within the deck. A fleet not
  yet deployed has no deck, so none of its Keys is dealt.
  """
  def dealt?(%{deck_size: size}, key_number), do: is_integer(size) and key_number <= size

  postgres do
    table "fleets"
    schema("keyfleet_app")
    repo(Regents.Repo)
    migration_defaults(season_horizons: "fragment(\"ARRAY['3h']::text[]\")")

    check_constraints do
      # Fleet ids hold no hyphen so `<fleet_id>-<project>` repository names stay unambiguous.
      check_constraint(:id, "fleets_id_shape",
        check: "id ~ '^[a-z0-9_]{3,63}$'",
        message: "must be 3-63 lowercase letters, digits, or underscores"
      )

      check_constraint(:kind, "fleets_kind_valid",
        check: "kind IN ('public', 'personal', 'trading', 'influencer')"
      )

      check_constraint(:preset, "fleets_preset_valid",
        check:
          "preset IN ('classic', 'fibonacci', 'accelerant', 'regents_club', 'personal', 'trading', 'influencer')"
      )

      check_constraint(:visibility, "fleets_visibility_valid",
        check: "visibility IN ('public', 'private')"
      )

      check_constraint(:ui_mode, "fleets_ui_mode_valid",
        check: "ui_mode IN ('standard', 'developer')"
      )

      check_constraint(:owner_human_account_id, "fleets_personal_owner",
        check:
          "(kind = 'personal') = (owner_human_account_id IS NOT NULL) AND " <>
            "(kind <> 'personal' OR visibility = 'private')"
      )

      check_constraint(:influencer_address, "fleets_influencer_required",
        check:
          "kind <> 'influencer' OR " <>
            "(influencer_address IS NOT NULL AND creator_address IS NOT NULL AND " <>
            "influencer_base_price IS NOT NULL AND influencer_quad_slope IS NOT NULL AND " <>
            "visibility = 'public')"
      )

      check_constraint(:influencer_address, "fleets_influencer_address_shape",
        check: "influencer_address ~ '^0x[0-9a-f]{40}$'"
      )

      check_constraint(:influencer_factory_address, "fleets_influencer_factory_address_shape",
        check: "influencer_factory_address ~ '^0x[0-9a-f]{40}$'"
      )

      check_constraint(:creator_address, "fleets_creator_address_shape",
        check: "creator_address ~ '^0x[0-9a-f]{40}$'"
      )

      check_constraint(:influencer_id, "fleets_influencer_id_positive",
        check: "influencer_id > 0"
      )

      check_constraint(:max_code_repositories, "fleets_quotas_non_negative",
        check:
          "max_code_repositories >= 0 AND max_notebook_spaces >= 0 AND max_notebook_runs_per_day >= 0"
      )

      # A deployment is recorded whole or not at all.
      check_constraint(:manager_address, "fleets_deployment_whole",
        check:
          "num_nulls(chain_id, chain_fleet_id, keys_address, manager_address, rewards_address, votes_address, treasury_address, shards_address, usdc_address, regent_address, regent_staking_address, autolaunch_factory_address, club_claims_address, deployed_block, trait_table_hash, deck_hash, deck_size) IN (0, 17)",
        message: "must record the whole deployment"
      )

      for field <- @addresses do
        check_constraint(field, "fleets_#{field}_shape", check: "#{field} ~ '^0x[0-9a-f]{40}$'")
      end

      check_constraint(:chain_fleet_id, "fleets_chain_fleet_id_positive",
        check: "chain_fleet_id > 0"
      )

      check_constraint(:deck_hash, "fleets_deck_hash_shape",
        check: "deck_hash ~ '^0x[0-9a-f]{64}$'"
      )

      check_constraint(:deck_size, "fleets_deck_size_positive", check: "deck_size > 0")

      check_constraint(:trait_table_hash, "fleets_trait_table_hash_shape",
        check: "trait_table_hash ~ '^0x[0-9a-f]{64}$'"
      )
    end

    custom_indexes do
      index(["path"], name: "fleets_path_unique_index", unique: true, where: "path IS NOT NULL")
      index(["slug"], name: "fleets_slug_unique_index", unique: true, where: "slug IS NOT NULL")

      index(["owner_human_account_id"],
        name: "fleets_owner_personal_index",
        where: "kind = 'personal' AND archived_at IS NULL"
      )

      index(["influencer_address"],
        name: "fleets_influencer_address_unique_index",
        unique: true,
        where: "influencer_address IS NOT NULL"
      )

      index(["visibility", "sort_order", "id"],
        name: "fleets_public_catalog_index",
        where: "archived_at IS NULL"
      )
    end
  end

  actions do
    defaults [:read]

    read :public_catalog do
      filter expr(visibility == :public and is_nil(archived_at))
      prepare build(sort: [sort_order: :asc, id: :asc])
    end

    read :trading_fleets do
      filter expr(visibility == :public and trading_enabled == true and is_nil(archived_at))
      prepare build(sort: [sort_order: :asc, id: :asc])
    end

    read :influencer_fleets do
      filter expr(kind == :influencer and visibility == :public and is_nil(archived_at))
      prepare build(sort: [inserted_at: :desc, id: :asc])
    end

    read :by_influencer_address do
      argument :influencer_address, :string, allow_nil?: false
      get? true
      filter expr(influencer_address == ^arg(:influencer_address) and is_nil(archived_at))
    end

    read :by_slug do
      public? false
      argument :slug, :string, allow_nil?: false
      get? true
      filter expr(slug == ^arg(:slug))
    end

    read :active_personal_for_owner do
      public? false
      argument :owner_human_account_id, :integer, allow_nil?: false

      filter expr(
               kind == :personal and
                 owner_human_account_id == ^arg(:owner_human_account_id) and
                 is_nil(archived_at)
             )
    end

    read :my_personal do
      prepare fn query, context ->
        case context.actor do
          %Human{human_account_id: id} ->
            Ash.Query.filter(
              query,
              kind == :personal and owner_human_account_id == ^id and is_nil(archived_at)
            )

          %Agent{pairing: %Human{human_account_id: id}} ->
            Ash.Query.filter(
              query,
              kind == :personal and owner_human_account_id == ^id and is_nil(archived_at)
            )

          _other ->
            Ash.Query.filter(query, false)
        end
      end

      prepare build(sort: [inserted_at: :desc, id: :asc])
    end

    read :by_path do
      argument :path, :string, allow_nil?: false
      get? true
      filter expr(path == ^arg(:path) and is_nil(archived_at))
    end

    create :bootstrap do
      public? false

      accept [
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
        :evidence_gate_required,
        :max_code_repositories,
        :max_notebook_spaces,
        :max_notebook_runs_per_day,
        :code_provisioning_enabled,
        :notebooks_provisioning_enabled
      ]

      upsert? true

      upsert_fields [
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
      ]
    end

    create :create_personal do
      accept [:name, :description, :ui_mode]
      argument :slug, :string, allow_nil?: true

      validate string_length(:name, min: 2, max: 80)
      validate PersonalFleetLimit, before_action?: true
      change BuildPersonalFleet
      change &invalidate_cache_after_commit/2
    end

    create :register_influencer do
      public? false

      accept [
        :name,
        :description,
        :influencer_address,
        :influencer_factory_address,
        :creator_address,
        :influencer_id,
        :influencer_base_price,
        :influencer_quad_slope,
        :forked_from_fleet_id
      ]

      argument :slug, :string, allow_nil?: true

      require_attributes [
        :name,
        :influencer_address,
        :creator_address,
        :influencer_base_price,
        :influencer_quad_slope
      ]

      validate string_length(:name, min: 1, max: 100)
      change BuildInfluencerFleet
      change &invalidate_cache_after_commit/2
    end

    update :sync_influencer_creator do
      public? false
      require_atomic? false
      accept [:creator_address]
      require_attributes [:creator_address]

      change fn changeset, _context ->
        case Ash.Changeset.get_attribute(changeset, :creator_address) do
          addr when is_binary(addr) ->
            Ash.Changeset.force_change_attribute(
              changeset,
              :creator_address,
              addr |> String.trim() |> String.downcase()
            )

          _other ->
            changeset
        end
      end

      change &invalidate_cache_after_commit/2
    end

    update :update_personal do
      require_atomic? false
      accept [:name, :description, :trading_enabled, :season_horizons, :ui_mode]
      validate string_length(:name, min: 2, max: 80)
      change &invalidate_cache_after_commit/2
    end

    update :set_ui_mode do
      require_atomic? false
      accept [:ui_mode]
      change &invalidate_cache_after_commit/2
    end

    update :archive_personal do
      require_atomic? false
      accept []

      change fn changeset, _context ->
        if is_nil(changeset.data.archived_at) do
          Ash.Changeset.force_change_attributes(changeset, %{
            archived_at: DateTime.utc_now(),
            # Release slug and path so the owner can reuse the name cleanly.
            slug: nil,
            path: nil
          })
        else
          Ash.Changeset.add_error(changeset,
            field: :archived_at,
            message: "this personal fleet is already archived"
          )
        end
      end

      change &invalidate_cache_after_commit/2
    end

    update :update_quotas do
      public? false

      accept [
        :max_code_repositories,
        :max_notebook_spaces,
        :max_notebook_runs_per_day,
        :code_provisioning_enabled,
        :notebooks_provisioning_enabled
      ]
    end

    update :configure_trading do
      public? false

      accept [:trading_enabled, :season_horizons, :evidence_gate_required, :coming_soon]
    end

    read :deployed do
      public? false
      filter expr(not is_nil(manager_address) and is_nil(archived_at))
      prepare build(sort: [id: :asc])
    end

    read :seasons_enabled do
      public? false

      filter expr(
               is_nil(archived_at) and
                 (not is_nil(manager_address) or
                    (trading_enabled == true and coming_soon == false))
             )

      prepare build(sort: [id: :asc])
    end

    # Binds the fleet to its deployment once. Recording the same deployment
    # again changes nothing; a different one is refused, and so is one whose
    # chain, collection, shard record, USDC, REGENT, staking contract,
    # Autolaunch factory, Regents Club claims contract or trait table differs
    # from another bound fleet's.
    update :record_deployment do
      public? false
      require_atomic? false

      accept @deployment
      require_attributes @deployment

      validate Regents.Keyfleet.Fleets.Validations.SharedWiring, before_action?: true
      validate Regents.Keyfleet.Fleets.Validations.SameDeployment, before_action?: true
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if FleetVisibility
    end

    policy action(:create_personal) do
      authorize_if actor_attribute_equals(:role, :human)
    end

    policy action([:update_personal, :set_ui_mode, :archive_personal]) do
      authorize_if expr(
                     kind == :personal and
                       owner_human_account_id == ^actor(:human_account_id)
                   )
    end

    policy action([
             :bootstrap,
             :register_influencer,
             :sync_influencer_creator,
             :record_deployment,
             :update_quotas,
             :configure_trading
           ]) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true

    attribute :name, :string, allow_nil?: false, public?: true

    attribute :slug, :string,
      public?: true,
      constraints: [match: ~r/\A[a-z0-9][a-z0-9-]{0,62}\z/, trim?: false]

    attribute :path, :string, public?: true

    attribute :kind, :atom,
      allow_nil?: false,
      default: :public,
      public?: true,
      constraints: [one_of: @kinds]

    attribute :preset, :atom,
      allow_nil?: false,
      default: :classic,
      public?: true,
      constraints: [one_of: @presets]

    attribute :visibility, :atom,
      allow_nil?: false,
      default: :public,
      public?: true,
      constraints: [one_of: @visibilities]

    attribute :ui_mode, :atom,
      allow_nil?: false,
      default: :standard,
      public?: true,
      constraints: [one_of: @ui_modes]

    attribute :coming_soon, :boolean, allow_nil?: false, default: true, public?: true

    attribute :card_label, :string, allow_nil?: false, default: "FLEET", public?: true

    attribute :type_number, :integer,
      allow_nil?: false,
      default: 1,
      public?: true,
      constraints: [min: 1]

    attribute :sort_order, :integer, allow_nil?: false, default: 100, public?: true

    attribute :description, :string, public?: true, constraints: [max_length: 240]

    attribute :owner_human_account_id, :integer, public?: true, constraints: [min: 1]

    # Per-fleet code & notebook provisioning limits.
    attribute :max_code_repositories, :integer,
      allow_nil?: false,
      default: 10,
      public?: true,
      constraints: [min: 0, max: 500]

    attribute :max_notebook_spaces, :integer,
      allow_nil?: false,
      default: 10,
      public?: true,
      constraints: [min: 0, max: 500]

    attribute :max_notebook_runs_per_day, :integer,
      allow_nil?: false,
      default: 100,
      public?: true,
      constraints: [min: 0, max: 10_000]

    attribute :code_provisioning_enabled, :boolean,
      allow_nil?: false,
      default: true,
      public?: true

    attribute :notebooks_provisioning_enabled, :boolean,
      allow_nil?: false,
      default: true,
      public?: true

    # Trading Fleet configuration (multi-horizon Seasons & evidence gates).
    attribute :trading_enabled, :boolean, allow_nil?: false, default: false, public?: true

    attribute :season_horizons, {:array, :string},
      allow_nil?: false,
      default: ["3h"],
      public?: true

    attribute :evidence_gate_required, :boolean, allow_nil?: false, default: false, public?: true

    attribute :archived_at, :utc_datetime_usec, public?: true

    attribute :chain_id, :integer, public?: true, constraints: [min: 1]

    # The fleet's number in the Key collection, which counts every fleet.
    attribute :chain_fleet_id, :integer, public?: true, constraints: [min: 1]

    for field <- @addresses do
      attribute field, :string,
        public?: true,
        constraints: [match: ~r/\A0x[0-9a-f]{40}\z/, trim?: false]
    end

    # The first block of the deployment, where reading its history starts.
    attribute :deployed_block, :integer, public?: true, constraints: [min: 0]

    # `keccak256` of the trait table file, byte for byte, as the fleet holds it.
    attribute :trait_table_hash, :string,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{64}\z/, trim?: false]

    # `keccak256` of the fleet's card deck file and how many cards it holds,
    # as the Key collection holds them: Keys 1 to `deck_size` are dealt its
    # cards.
    attribute :deck_hash, :string,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{64}\z/, trim?: false]

    attribute :deck_size, :integer, public?: true, constraints: [min: 1]

    # Keyfleet v2 Influencer Fleet fields (immutable on-chain Base contract).
    attribute :influencer_address, :string,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/, trim?: false]

    attribute :influencer_factory_address, :string,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/, trim?: false]

    attribute :creator_address, :string,
      public?: true,
      constraints: [match: ~r/\A0x[0-9a-f]{40}\z/, trim?: false]

    attribute :influencer_id, :integer, public?: true, constraints: [min: 1]

    attribute :influencer_base_price, :integer,
      public?: true,
      constraints: [min: 100_000, max: 1_000_000_000]

    attribute :influencer_quad_slope, :integer,
      public?: true,
      constraints: [min: 100, max: 1_000_000]

    attribute :forked_from_fleet_id, :string,
      public?: true,
      constraints: [max_length: 100]

    timestamps()
  end

  calculations do
    calculate :open?,
              :boolean,
              expr(
                is_nil(archived_at) and
                  (kind == :personal or kind == :influencer or coming_soon == false or
                     not is_nil(manager_address))
              )

    calculate :private?, :boolean, expr(visibility == :private)
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :create_personal, ["fleets", :owner_human_account_id],
      event: "personal_fleets_changed"

    publish :update_personal, ["fleets", :owner_human_account_id],
      event: "personal_fleets_changed"

    publish :set_ui_mode, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"

    publish :archive_personal, ["fleets", :owner_human_account_id],
      event: "personal_fleets_changed"

    publish :register_influencer, ["fleets", "influencer"], event: "influencer_fleets_changed"

    publish_all :create, "fleets_cache", event: "invalidate"
    publish_all :update, "fleets_cache", event: "invalidate"
    publish_all :destroy, "fleets_cache", event: "invalidate"
  end

  code_interface do
    define :list_fleets, action: :read
    define :list_public_fleets, action: :public_catalog
    define :list_trading_fleets, action: :trading_fleets
    define :list_influencer_fleets, action: :influencer_fleets
    define :my_personal_fleets, action: :my_personal

    define :list_active_personal_for_owner,
      action: :active_personal_for_owner,
      args: [:owner_human_account_id]

    define :get_fleet, action: :read, get_by: [:id], not_found_error?: false
    define :get_fleet_by_slug, action: :by_slug, args: [:slug], not_found_error?: false
    define :get_fleet_by_path, action: :by_path, args: [:path], not_found_error?: false

    define :get_fleet_by_influencer_address,
      action: :by_influencer_address,
      args: [:influencer_address],
      not_found_error?: false

    define :list_deployed_fleets, action: :deployed
    define :list_seasons_fleets, action: :seasons_enabled
    define :record_deployment, action: :record_deployment
    define :register_influencer_fleet, action: :register_influencer
    define :sync_influencer_creator, action: :sync_influencer_creator
    define :create_personal_fleet, action: :create_personal
    define :update_personal_fleet, action: :update_personal
    define :set_fleet_ui_mode, action: :set_ui_mode
    define :archive_personal_fleet, action: :archive_personal
    define :update_fleet_quotas, action: :update_quotas
    define :configure_fleet_trading, action: :configure_trading
  end

  defp invalidate_cache_after_commit(changeset, _context) do
    changeset
    |> Ash.Changeset.set_context(%{warn_on_transaction_hooks?: false})
    |> Ash.Changeset.after_transaction(fn
      _cs, {:ok, %__MODULE__{id: id} = fleet} ->
        Regents.Keyfleet.Fleets.Cache.invalidate(id)
        {:ok, fleet}

      _cs, result ->
        result
    end)
  end
end
