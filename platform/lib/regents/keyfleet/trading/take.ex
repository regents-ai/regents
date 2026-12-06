defmodule Regents.Keyfleet.Trading.Take do
  @moduledoc """
  A structured, versioned, evidence-gated investment Take inside a Keyfleet
  Trading Fleet (or private Personal Fleet).

  Uses `AshStateMachine` for explicit lifecycle transitions:

    * `:active | :verified` -> `:active` (`:revise`, author-Key only; increments
      version and clears prior version-bound verification metadata)
    * `:active` -> `:verified` (`:verify_evidence`, strictly by an independent
      Key different from the author Key on public fleets; bound to
      `verified_version` and `verified_digest`)
    * `:active | :verified` -> `:falsified` (`:falsify`, author-Key only;
      permanently records why the thesis failed)
    * `:active | :verified` -> `:closed` (`:close`, author-Key only)

  Every open, revision, and falsification appends a SHA-256-hashed immutable
  `TakeVersion` row in the same transaction.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Trading,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    extensions: [AshStateMachine]

  alias Regents.Keyfleet.Fleets
  alias Regents.Keyfleet.Graph.Validations.KnownFleet
  alias Regents.Keyfleet.Trading.Changes.{RecordTakeVersion, StampActorKey}
  alias Regents.Keyfleet.Trading.PaperMath

  alias Regents.Keyfleet.Trading.Validations.{
    AuthorKeyOnly,
    EvidenceRequired,
    IndependentReviewer
  }

  @directions [:long, :short, :neutral]
  @horizon_match ~r/\A(3h|24h|7d|30d)\z/
  @states [:active, :verified, :falsified, :closed]

  postgres do
    table "trading_takes"
    schema("keyfleet_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:symbol, "trading_takes_symbol_shape",
        check: "symbol = 'USDC' OR symbol ~ '^[A-Z0-9]+-USD$'"
      )

      check_constraint(:direction, "trading_takes_direction_valid",
        check: "direction IN ('long', 'short', 'neutral')"
      )

      check_constraint(:horizon, "trading_takes_horizon_valid",
        check: "horizon IN ('3h', '24h', '7d', '30d')"
      )

      check_constraint(:state, "trading_takes_state_valid",
        check: "state IN ('active', 'verified', 'falsified', 'closed')"
      )

      check_constraint(:confidence_bps, "trading_takes_confidence_range",
        check: "confidence_bps >= 0 AND confidence_bps <= 10000"
      )

      check_constraint(:version, "trading_takes_version_positive", check: "version >= 1")
      check_constraint(:token_id, "trading_takes_token_id_positive", check: "token_id >= 1")
    end

    custom_indexes do
      index(["fleet_id", "inserted_at DESC"], name: "trading_takes_fleet_inserted_at_index")
      index(["fleet_id", "state", "inserted_at"], name: "trading_takes_fleet_state_index")
      index(["fleet_id", "symbol"], name: "trading_takes_fleet_symbol_index")
      index(["parent_take_id"], name: "trading_takes_parent_index")
    end
  end

  state_machine do
    initial_states([:active])
    default_initial_state(:active)

    transitions do
      transition(:revise, from: [:active, :verified], to: :active)
      transition(:verify_evidence, from: :active, to: :verified)
      transition(:falsify, from: [:active, :verified], to: :falsified)
      transition(:close, from: [:active, :verified], to: :closed)
    end
  end

  actions do
    defaults [:read]

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :state, :atom, constraints: [one_of: @states]
      argument :symbol, :string

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:state)) or state == ^arg(:state)) and
                 (is_nil(^arg(:symbol)) or symbol == ^arg(:symbol))
             )

      prepare build(
                sort: [inserted_at: :desc],
                load: [:versions_count, :critiques_count, :orders_count, :forks_count, :verified?],
                limit: 100
              )
    end

    create :open do
      transaction? true

      accept [
        :fleet_id,
        :title,
        :thesis,
        :symbol,
        :direction,
        :horizon,
        :confidence_bps,
        :evidence_url,
        :notebook_commit_ref,
        :entry_price,
        :parent_take_id
      ]

      argument :diff_summary, :string, constraints: [max_length: 240]

      validate KnownFleet
      validate EvidenceRequired
      validate string_length(:title, min: 3, max: 140)
      validate string_length(:thesis, min: 10, max: 4_000)

      change {StampActorKey, key_field: :token_id, wallet_field: :author_wallet}
      change set_attribute(:version, 1)
      change {RecordTakeVersion, default_summary: "Initial Take"}
    end

    update :revise do
      transaction? true
      require_atomic? false

      accept [:title, :thesis, :direction, :confidence_bps, :evidence_url, :notebook_commit_ref]

      argument :diff_summary, :string,
        allow_nil?: false,
        constraints: [min_length: 3, max_length: 240]

      validate AuthorKeyOnly
      validate EvidenceRequired

      change transition_state(:active), always_atomic?: true
      change atomic_update(:version, expr(version + 1))
      change set_attribute(:verified_by_key, nil)
      change set_attribute(:verified_at, nil)
      change set_attribute(:verified_version, nil)
      change set_attribute(:verified_digest, nil)
      change set_attribute(:verification_kind, nil)
      change set_attribute(:verification_note, nil)

      change {RecordTakeVersion, default_summary: "Revised Take"}
    end

    update :verify_evidence do
      transaction? true
      require_atomic? false

      accept [:verification_note]

      validate EvidenceRequired
      validate IndependentReviewer

      change transition_state(:verified), always_atomic?: true

      change {StampActorKey,
              key_field: :verified_by_key, wallet_field: nil, stamp_agent_wallet?: false}

      change atomic_update(:verified_at, expr(now()))

      change fn changeset, _context ->
        take = changeset.data
        sha = __MODULE__.content_digest(take)

        kind =
          if Fleets.personal?(take.fleet_id),
            do: :owner_self,
            else: :peer_key

        Ash.Changeset.force_change_attributes(changeset, %{
          verified_version: take.version,
          verified_digest: sha,
          verification_kind: kind
        })
      end
    end

    update :falsify do
      transaction? true
      require_atomic? false

      accept [:falsified_reason]
      require_attributes [:falsified_reason]
      validate AuthorKeyOnly
      validate string_length(:falsified_reason, min: 5, max: 500)

      change transition_state(:falsified), always_atomic?: true
      change atomic_update(:version, expr(version + 1))

      change {RecordTakeVersion, default_summary: "Falsified Take"}
    end

    update :close do
      require_atomic? false
      accept [:last_mark_price]

      validate AuthorKeyOnly

      change transition_state(:closed), always_atomic?: true

      change fn changeset, _context ->
        mark = Ash.Changeset.get_attribute(changeset, :last_mark_price)
        pnl = PaperMath.take_pnl_pct(changeset.data.direction, changeset.data.entry_price, mark)

        if pnl,
          do: Ash.Changeset.force_change_attribute(changeset, :paper_pnl_pct, pnl),
          else: changeset
      end
    end

    update :mark_to_market do
      public? false
      require_atomic? false
      accept [:last_mark_price]

      change fn changeset, _context ->
        mark = Ash.Changeset.get_attribute(changeset, :last_mark_price)
        pnl = PaperMath.take_pnl_pct(changeset.data.direction, changeset.data.entry_price, mark)

        if pnl,
          do: Ash.Changeset.force_change_attribute(changeset, :paper_pnl_pct, pnl),
          else: changeset
      end
    end
  end

  policies do
    policy action([:read, :in_fleet]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :general_room, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:open, :revise, :verify_evidence, :falsify, :close]) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :seasons, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action(:mark_to_market) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :title, :string, allow_nil?: false, public?: true
    attribute :thesis, :string, allow_nil?: false, public?: true

    attribute :symbol, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A(USDC|[A-Z0-9]+-USD)\z/, trim?: false, max_length: 32]

    attribute :direction, :atom,
      allow_nil?: false,
      default: :long,
      public?: true,
      constraints: [one_of: @directions]

    attribute :horizon, :string,
      allow_nil?: false,
      default: "24h",
      public?: true,
      constraints: [match: @horizon_match]

    attribute :confidence_bps, :integer,
      allow_nil?: false,
      default: 6_000,
      public?: true,
      constraints: [min: 0, max: 10_000]

    attribute :evidence_url, :string, public?: true, constraints: [max_length: 512]
    attribute :notebook_commit_ref, :string, public?: true, constraints: [max_length: 256]

    attribute :version, :integer, allow_nil?: false, default: 1, public?: true
    attribute :token_id, :integer, allow_nil?: false, public?: true, constraints: [min: 1]
    attribute :author_wallet, :string, allow_nil?: false, public?: true
    attribute :acting_agent_wallet, :string, public?: true
    attribute :beneficiary_privy_user_id, :string, sensitive?: true

    attribute :entry_price, :decimal, public?: true
    attribute :last_mark_price, :decimal, public?: true
    attribute :paper_pnl_pct, :decimal, public?: true

    attribute :verified_by_key, :integer, public?: true, constraints: [min: 1]
    attribute :verified_at, :utc_datetime_usec, public?: true
    attribute :verified_version, :integer, public?: true, constraints: [min: 1]
    attribute :verified_digest, :string, public?: true, constraints: [max_length: 64]

    attribute :verification_kind, :atom,
      public?: true,
      constraints: [one_of: [:owner_self, :peer_key]]

    attribute :verification_note, :string, public?: true, constraints: [max_length: 400]
    attribute :falsified_reason, :string, public?: true, constraints: [max_length: 500]

    timestamps()
  end

  relationships do
    belongs_to :fleet, Regents.Keyfleet.Fleets.Fleet do
      attribute_type :string
      attribute_writable? true
      allow_nil? false
      public? true
    end

    belongs_to :parent_take, __MODULE__ do
      attribute_writable? true
      allow_nil? true
      public? true
    end

    has_many :forks, __MODULE__, destination_attribute: :parent_take_id
    has_many :versions, Regents.Keyfleet.Trading.TakeVersion, destination_attribute: :take_id
    has_many :critiques, Regents.Keyfleet.Trading.TakeCritique, destination_attribute: :take_id
    has_many :paper_orders, Regents.Keyfleet.Trading.PaperOrder, destination_attribute: :take_id
  end

  aggregates do
    # Counts inherit the parent Take's fleet read authorization.
    count :versions_count, :versions, public?: true, authorize?: false
    # Counts inherit the parent Take's fleet read authorization.
    count :critiques_count, :critiques, public?: true, authorize?: false
    # Counts inherit the parent Take's fleet read authorization.
    count :orders_count, :paper_orders, public?: true, authorize?: false
    # Counts inherit the parent Take's fleet read authorization.
    count :forks_count, :forks, public?: true, authorize?: false
  end

  calculations do
    calculate :verified?,
              :boolean,
              expr(
                state == :verified and not is_nil(verified_by_key) and
                  (is_nil(verified_version) or verified_version == version)
              )
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :open, ["trading", :fleet_id], event: "trading_changed"
    publish :revise, ["trading", :fleet_id], event: "trading_changed"
    publish :verify_evidence, ["trading", :fleet_id], event: "trading_changed"
    publish :falsify, ["trading", :fleet_id], event: "trading_changed"
    publish :close, ["trading", :fleet_id], event: "trading_changed"
  end

  @doc """
  Computes the canonical SHA-256 content digest for `take` at its current
  `version`, matching `Regents.Keyfleet.Trading.Changes.RecordTakeVersion`.
  """
  @spec content_digest(map()) :: String.t()
  def content_digest(take) when is_map(take) do
    PaperMath.content_sha256(%{
      fleet_id: Map.get(take, :fleet_id),
      title: Map.get(take, :title),
      thesis: Map.get(take, :thesis),
      symbol: Map.get(take, :symbol),
      direction: Map.get(take, :direction),
      horizon: Map.get(take, :horizon),
      evidence_ref: Map.get(take, :notebook_commit_ref) || Map.get(take, :evidence_url),
      version_number: Map.get(take, :version)
    })
  end

  @doc """
  Human-readable verification badge label for `take`:

    * `"Owner reviewed (vN)"` when `:verified` on a Personal Fleet or with
      `verification_kind: :owner_self`
    * `"Reviewed by Key #K (vN)"` when `:verified` on a public fleet
    * `nil` when unverified or when `verified_version` does not match `version`
  """
  @spec verification_label(map()) :: String.t() | nil
  def verification_label(%{state: :verified, verified_by_key: key} = take)
      when is_integer(key) do
    version = Map.get(take, :version)
    verified_version = Map.get(take, :verified_version)

    if is_nil(verified_version) or verified_version == version do
      v = verified_version || version || 1
      kind = Map.get(take, :verification_kind)
      fleet_id = Map.get(take, :fleet_id)

      if kind == :owner_self or Fleets.personal?(fleet_id) do
        "Owner reviewed (v#{v})"
      else
        "Reviewed by Key ##{key} (v#{v})"
      end
    end
  end

  def verification_label(_take), do: nil

  code_interface do
    define :list_takes, action: :in_fleet, args: [:fleet_id]
    define :get_take, action: :read, get_by: [:id], not_found_error?: false
    define :open_take, action: :open
    define :revise_take, action: :revise
    define :verify_take_evidence, action: :verify_evidence
    define :falsify_take, action: :falsify
    define :close_take, action: :close
    define :mark_take_to_market, action: :mark_to_market
  end
end
