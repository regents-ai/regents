defmodule Regents.Keyfleet.Flight.WorkUnit do
  @moduledoc """
  One live unit of work inside a fleet's Flight Control execution graph.

  Combines:
  - **Typed execution modes** (`:probe`, `:spec`, `:build`, `:verify`, `:ops`) so
    open-ended research and concrete code builds coexist cleanly;
  - **Scale folding** (`:ephemeral` one-offs vs. `:durable` goal-linked work,
    promotable or collapsible at any time);
  - **Vercel Board-style expiring claim leases** (`lease_holder_id`,
    `lease_expires_at`, atomic `:claim` returning `TaskClaimedError`, `:renew`
    heartbeats, and `depends_on_ids` dependency gating);
  - **Per-stage Gate Contracts** (`plan`, `execute`, `review`, `ship` mapped to
    `auto`, `verifier_gate`, `peer_gate`, `human_gate`) plus automatic tripwire
    detection when `retry_count >= 3`;
  - **Independent peer verification** (`reviewer_actor_id != author_actor_id`,
    even across sibling paired agents sharing Key #1 inside a Personal Fleet);
  - **First-class `dead_end` memory** (`stage: :dead_end` + `dead_end_reason`)
    auto-injected into future sibling claims.
  """
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Flight,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    extensions: [AshStateMachine]

  alias Regents.Keyfleet.Flight.ActorIdentity
  alias Regents.Keyfleet.Flight.Errors.{LeaseMismatchError, SelfReviewError, TaskClaimedError}
  alias Regents.Keyfleet.Graph.Validations.KnownFleet

  @modes [:probe, :spec, :build, :verify, :ops]
  @scales [:ephemeral, :durable]
  @stages [:plan, :execute, :review, :approve, :shipped, :dead_end, :canceled]
  @recoverable_stages [:plan, :execute]
  @default_gate_policy %{
    "plan" => "auto",
    "execute" => "auto",
    "review" => "peer_gate",
    "ship" => "human_gate"
  }
  @default_lease_ttl 300
  @max_lease_ttl 1_800
  @tripwire_retry_threshold 3

  @doc "Allowed work unit modes."
  def modes, do: @modes

  @doc "Allowed work unit scales."
  def scales, do: @scales

  @doc "Allowed work unit stages."
  def stages, do: @stages

  @doc "Stages eligible for claiming and lease recovery."
  def recoverable_stages, do: @recoverable_stages

  @doc "Returns true when `unit` is in a claimable/recoverable stage (`:plan` or `:execute`)."
  def recoverable_stage?(%__MODULE__{stage: stage}), do: stage in @recoverable_stages
  def recoverable_stage?(_other), do: false

  @doc "Returns true when `unit` has no active lease (unleased or expired at `now`)."
  def lease_available?(%__MODULE__{} = unit, now \\ DateTime.utc_now()) do
    is_nil(unit.lease_holder_id) or
      (not is_nil(unit.lease_expires_at) and DateTime.compare(unit.lease_expires_at, now) != :gt)
  end

  @doc "Default per-stage gate contract."
  def default_gate_policy, do: @default_gate_policy

  @doc "Retry count that triggers an automatic human tripwire."
  def tripwire_retry_threshold, do: @tripwire_retry_threshold

  postgres do
    table "flight_work_units"
    schema("keyfleet_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:mode, "flight_work_units_mode_valid",
        check: "mode IN ('probe', 'spec', 'build', 'verify', 'ops')"
      )

      check_constraint(:scale, "flight_work_units_scale_valid",
        check: "scale IN ('ephemeral', 'durable')"
      )

      check_constraint(:stage, "flight_work_units_stage_valid",
        check:
          "stage IN ('plan', 'execute', 'review', 'approve', 'shipped', 'dead_end', 'canceled')"
      )

      check_constraint(:retry_count, "flight_work_units_retry_non_negative",
        check: "retry_count >= 0"
      )

      check_constraint(:estimated_cost_micro_usdc, "flight_work_units_cost_non_negative",
        check: "estimated_cost_micro_usdc >= 0"
      )
    end

    custom_indexes do
      index(["fleet_id", "updated_at DESC"], name: "flight_work_units_fleet_updated_index")
      index(["fleet_id", "stage", "scale"], name: "flight_work_units_fleet_stage_scale_index")
      index(["fleet_id", "mode"], name: "flight_work_units_fleet_mode_index")
      index(["parent_id"], name: "flight_work_units_parent_index")

      index(["lease_expires_at"],
        name: "flight_work_units_active_lease_index",
        where: "lease_holder_id IS NOT NULL AND lease_expires_at IS NOT NULL"
      )
    end
  end

  state_machine do
    state_attribute(:stage)
    initial_states([:plan, :execute])
    default_initial_state(:plan)

    transitions do
      transition(:claim, from: [:plan, :execute], to: :execute)
      transition(:submit, from: [:plan, :execute, :review], to: [:review, :approve, :shipped])
      transition(:review, from: [:review], to: [:approve, :shipped, :execute, :dead_end])
      transition(:approve_ship, from: [:plan, :execute, :review, :approve], to: :shipped)
      transition(:mark_dead_end, from: [:plan, :execute, :review, :approve], to: :dead_end)
      transition(:cancel, from: [:plan, :execute, :review, :approve], to: :canceled)
    end
  end

  actions do
    defaults [:read]

    read :in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :mode, :atom, constraints: [one_of: @modes]
      argument :stage, :atom, constraints: [one_of: @stages]
      argument :include_ephemeral, :boolean, default: true
      argument :limit, :integer, default: 100, constraints: [min: 1, max: 200]

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 (is_nil(^arg(:mode)) or mode == ^arg(:mode)) and
                 (is_nil(^arg(:stage)) or stage == ^arg(:stage)) and
                 (^arg(:include_ephemeral) == true or scale == :durable)
             )

      prepare fn query, _context ->
        limit = Ash.Query.get_argument(query, :limit) || 100
        Ash.Query.sort(query, updated_at: :desc) |> Ash.Query.limit(limit)
      end
    end

    read :dead_ends_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :project, :string
      argument :limit, :integer, default: 15, constraints: [min: 1, max: 50]

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 stage == :dead_end and
                 (is_nil(^arg(:project)) or project == ^arg(:project))
             )

      prepare fn query, _context ->
        limit = Ash.Query.get_argument(query, :limit) || 15
        Ash.Query.sort(query, updated_at: :desc) |> Ash.Query.limit(limit)
      end
    end

    read :expired_leases do
      public? false

      filter expr(
               not is_nil(lease_holder_id) and
                 not is_nil(lease_expires_at) and
                 lease_expires_at <= now()
             )

      prepare build(limit: 100)
    end

    read :get_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :id, :uuid, allow_nil?: false
      get? true

      validate KnownFleet
      filter expr(fleet_id == ^arg(:fleet_id) and id == ^arg(:id))
    end

    read :by_ids_in_fleet do
      argument :fleet_id, :string, allow_nil?: false
      argument :ids, {:array, :uuid}, allow_nil?: false

      validate KnownFleet
      filter expr(fleet_id == ^arg(:fleet_id) and id in ^arg(:ids))
    end

    read :find_open_by_external_ref do
      argument :fleet_id, :string, allow_nil?: false
      argument :external_ref, :string, allow_nil?: false

      validate KnownFleet

      filter expr(
               fleet_id == ^arg(:fleet_id) and
                 stage in [:plan, :execute, :review, :approve] and
                 fragment("(? ->> 'ref') = ?", external_refs, ^arg(:external_ref))
             )

      prepare fn query, _context ->
        query
        |> Ash.Query.sort(updated_at: :desc)
        |> Ash.Query.limit(1)
      end
    end

    create :spawn do
      accept [
        :fleet_id,
        :project,
        :title,
        :summary,
        :mode,
        :scale,
        :stage,
        :parent_id,
        :depends_on_ids,
        :graph_item_id,
        :gate_policy,
        :current_step,
        :artifact_refs,
        :external_refs
      ]

      validate KnownFleet
      validate string_length(:title, min: 1, max: 180)

      change fn changeset, context ->
        actor_id = ActorIdentity.actor_id(context.actor)
        actor_name = ActorIdentity.actor_name(context.actor)

        gate_policy =
          Map.merge(
            @default_gate_policy,
            Ash.Changeset.get_attribute(changeset, :gate_policy) || %{}
          )

        changeset
        |> Ash.Changeset.force_change_attribute(:gate_policy, gate_policy)
        |> Ash.Changeset.force_change_attribute(:author_actor_id, actor_id)
        |> Ash.Changeset.force_change_attribute(:author_name, actor_name)
      end
    end

    update :claim do
      require_atomic? false
      accept [:current_step]

      argument :ttl_seconds, :integer,
        default: @default_lease_ttl,
        constraints: [min: 30, max: @max_lease_ttl]

      change fn changeset, context ->
        now = DateTime.utc_now()
        actor_id = ActorIdentity.actor_id(context.actor)
        actor_name = ActorIdentity.actor_name(context.actor)
        ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds) || @default_lease_ttl
        expires = DateTime.add(now, ttl, :second)
        data = changeset.data

        if active_other_holder?(data.lease_holder_id, data.lease_expires_at, actor_id, now) do
          Ash.Changeset.add_error(
            changeset,
            TaskClaimedError.exception(
              work_unit_id: data.id,
              lease_holder_id: data.lease_holder_id,
              lease_expires_at: DateTime.to_iso8601(data.lease_expires_at)
            )
          )
        else
          changeset
          |> Ash.Changeset.force_change_attribute(:lease_holder_id, actor_id)
          |> Ash.Changeset.force_change_attribute(:lease_holder_name, actor_name)
          |> Ash.Changeset.force_change_attribute(:lease_expires_at, expires)
          |> Ash.Changeset.force_change_attribute(:heartbeat_at, now)
          |> AshStateMachine.transition_state(:execute)
          |> Ash.Changeset.before_action(&lock_and_verify_claim(&1, actor_id, ttl))
        end
      end
    end

    update :renew do
      require_atomic? false
      accept [:current_step, :artifact_refs, :external_refs]

      argument :ttl_seconds, :integer,
        default: @default_lease_ttl,
        constraints: [min: 30, max: @max_lease_ttl]

      argument :retry_delta, :integer, default: 0, constraints: [min: 0, max: 10]

      argument :cost_delta_micro_usdc, :integer,
        default: 0,
        constraints: [min: 0, max: 100_000_000]

      change fn changeset, context ->
        now = DateTime.utc_now()
        actor_id = ActorIdentity.actor_id(context.actor)
        data = changeset.data

        if active_other_holder?(data.lease_holder_id, data.lease_expires_at, actor_id, now) do
          Ash.Changeset.add_error(
            changeset,
            LeaseMismatchError.exception(
              work_unit_id: data.id,
              actor_id: actor_id,
              lease_holder_id: data.lease_holder_id
            )
          )
        else
          ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds) || @default_lease_ttl
          retry_delta = Ash.Changeset.get_argument(changeset, :retry_delta) || 0
          cost_delta = Ash.Changeset.get_argument(changeset, :cost_delta_micro_usdc) || 0
          actor_name = ActorIdentity.actor_name(context.actor)

          changeset
          |> Ash.Changeset.force_change_attribute(:lease_holder_id, actor_id)
          |> Ash.Changeset.force_change_attribute(:lease_holder_name, actor_name)
          |> Ash.Changeset.force_change_attribute(
            :lease_expires_at,
            DateTime.add(now, ttl, :second)
          )
          |> Ash.Changeset.force_change_attribute(:heartbeat_at, now)
          |> Ash.Changeset.force_change_attribute(:retry_count, data.retry_count + retry_delta)
          |> Ash.Changeset.force_change_attribute(
            :estimated_cost_micro_usdc,
            data.estimated_cost_micro_usdc + cost_delta
          )
          |> Ash.Changeset.before_action(
            &lock_and_verify_renew(&1, actor_id, ttl, retry_delta, cost_delta)
          )
        end
      end
    end

    update :release do
      require_atomic? false
      accept []

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
      end
    end

    update :reap_expired_lease do
      public? false
      require_atomic? false
      accept []

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
      end
    end

    update :promote do
      require_atomic? false
      accept []
      change set_attribute(:scale, :durable)
    end

    update :collapse do
      require_atomic? false
      accept []
      change set_attribute(:scale, :ephemeral)
    end

    update :steer do
      require_atomic? false
      accept []
      argument :note, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 2000]

      change fn changeset, context ->
        note = Ash.Changeset.get_argument(changeset, :note)

        entry = %{
          "id" => Ash.UUID.generate(),
          "by" => ActorIdentity.actor_name(context.actor),
          "actor_id" => ActorIdentity.actor_id(context.actor),
          "note" => String.trim(note),
          "at" => DateTime.utc_now() |> DateTime.to_iso8601()
        }

        existing = changeset.data.steer_notes || []

        Ash.Changeset.force_change_attribute(
          changeset,
          :steer_notes,
          Enum.take(existing ++ [entry], -25)
        )
      end
    end

    update :submit do
      require_atomic? false
      accept [:summary, :verification_receipt, :artifact_refs, :external_refs, :current_step]

      change fn changeset, context ->
        data = changeset.data
        policy = Map.merge(@default_gate_policy, data.gate_policy || %{})
        review_gate = Map.get(policy, "review", "peer_gate")
        ship_gate = Map.get(policy, "ship", "human_gate")

        next_stage =
          cond do
            review_gate == "peer_gate" -> :review
            ship_gate == "human_gate" -> :approve
            true -> :shipped
          end

        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
        |> Ash.Changeset.force_change_attribute(:heartbeat_at, DateTime.utc_now())
        |> Ash.Changeset.force_change_attribute(
          :author_actor_id,
          data.author_actor_id || ActorIdentity.actor_id(context.actor)
        )
        |> AshStateMachine.transition_state(next_stage)
      end
    end

    update :review do
      require_atomic? false
      accept [:verification_receipt]

      argument :verdict, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A(approved|changes_requested|rejected)\z/, trim?: false]

      argument :note, :string, constraints: [max_length: 2000]

      change fn changeset, context ->
        reviewer_id = ActorIdentity.actor_id(context.actor)
        data = changeset.data

        if is_binary(data.author_actor_id) and data.author_actor_id == reviewer_id do
          Ash.Changeset.add_error(
            changeset,
            SelfReviewError.exception(work_unit_id: data.id, actor_id: reviewer_id)
          )
        else
          verdict = Ash.Changeset.get_argument(changeset, :verdict)
          note = Ash.Changeset.get_argument(changeset, :note)
          policy = Map.merge(@default_gate_policy, data.gate_policy || %{})
          ship_gate = Map.get(policy, "ship", "human_gate")

          next_stage =
            case {verdict, ship_gate} do
              {"approved", "auto"} -> :shipped
              {"approved", _} -> :approve
              {"changes_requested", _} -> :execute
              {"rejected", _} -> :dead_end
            end

          cs =
            changeset
            |> Ash.Changeset.force_change_attribute(:reviewer_actor_id, reviewer_id)
            |> Ash.Changeset.force_change_attribute(
              :reviewer_name,
              ActorIdentity.actor_name(context.actor)
            )
            |> Ash.Changeset.force_change_attribute(:verdict, verdict)
            |> AshStateMachine.transition_state(next_stage)

          cs =
            if verdict == "rejected" and is_binary(note) and String.trim(note) != "" do
              Ash.Changeset.force_change_attribute(cs, :dead_end_reason, String.trim(note))
            else
              cs
            end

          if is_binary(note) and String.trim(note) != "" do
            entry = %{
              "id" => Ash.UUID.generate(),
              "by" => ActorIdentity.actor_name(context.actor),
              "actor_id" => reviewer_id,
              "note" => "[review: #{verdict}] " <> String.trim(note),
              "at" => DateTime.utc_now() |> DateTime.to_iso8601()
            }

            existing = data.steer_notes || []

            Ash.Changeset.force_change_attribute(
              cs,
              :steer_notes,
              Enum.take(existing ++ [entry], -25)
            )
          else
            cs
          end
        end
      end
    end

    update :approve_ship do
      require_atomic? false
      accept [:external_refs]

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
        |> AshStateMachine.transition_state(:shipped)
      end
    end

    update :mark_dead_end do
      require_atomic? false
      accept [:dead_end_reason, :artifact_refs]

      validate present(:dead_end_reason)

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
        |> AshStateMachine.transition_state(:dead_end)
      end
    end

    update :cancel do
      require_atomic? false
      accept []

      change fn changeset, _context ->
        changeset
        |> Ash.Changeset.force_change_attribute(:lease_holder_id, nil)
        |> Ash.Changeset.force_change_attribute(:lease_holder_name, nil)
        |> Ash.Changeset.force_change_attribute(:lease_expires_at, nil)
        |> AshStateMachine.transition_state(:canceled)
      end
    end

    update :update_gate_policy do
      require_atomic? false
      accept [:gate_policy]

      change fn changeset, _context ->
        incoming = Ash.Changeset.get_attribute(changeset, :gate_policy) || %{}
        existing = changeset.data.gate_policy || @default_gate_policy
        merged = sanitize_gate_policy(existing, incoming)
        Ash.Changeset.force_change_attribute(changeset, :gate_policy, merged)
      end
    end

    update :link_graph_item do
      require_atomic? false
      accept [:graph_item_id]
      validate present(:graph_item_id)
    end
  end

  policies do
    policy action([
             :read,
             :in_fleet,
             :dead_ends_in_fleet,
             :get_in_fleet,
             :by_ids_in_fleet,
             :find_open_by_external_ref
           ]) do
      authorize_if {Regents.Keyfleet.Access.Check, read: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([
             :spawn,
             :claim,
             :renew,
             :release,
             :promote,
             :collapse,
             :steer,
             :submit,
             :review,
             :approve_ship,
             :mark_dead_end,
             :cancel,
             :update_gate_policy,
             :link_graph_item
           ]) do
      authorize_if {Regents.Keyfleet.Access.Check, write: :workspace, scope: :fleet_id}
      authorize_if actor_attribute_equals(:role, :system)
    end

    policy action([:expired_leases, :reap_expired_lease]) do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :fleet_id, :string, allow_nil?: false, public?: true, constraints: [max_length: 63]

    attribute :project, :string,
      allow_nil?: false,
      default: "general",
      public?: true,
      constraints: [max_length: 32]

    attribute :title, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 180]

    attribute :summary, :string, public?: true, constraints: [max_length: 4_000]

    attribute :mode, :atom,
      allow_nil?: false,
      default: :build,
      public?: true,
      constraints: [one_of: @modes]

    attribute :scale, :atom,
      allow_nil?: false,
      default: :durable,
      public?: true,
      constraints: [one_of: @scales]

    attribute :stage, :atom,
      allow_nil?: false,
      default: :plan,
      public?: true,
      constraints: [one_of: @stages]

    attribute :parent_id, :uuid, public?: true
    attribute :depends_on_ids, {:array, :uuid}, allow_nil?: false, default: [], public?: true
    attribute :graph_item_id, :string, public?: true, constraints: [max_length: 64]

    attribute :gate_policy, :map,
      allow_nil?: false,
      default: @default_gate_policy,
      public?: true

    # Board-style expiring lease & live execution telemetry
    attribute :lease_holder_id, :string, public?: true, constraints: [max_length: 120]
    attribute :lease_holder_name, :string, public?: true, constraints: [max_length: 120]
    attribute :lease_expires_at, :utc_datetime_usec, public?: true
    attribute :heartbeat_at, :utc_datetime_usec, public?: true
    attribute :current_step, :string, public?: true, constraints: [max_length: 240]

    attribute :retry_count, :integer,
      allow_nil?: false,
      default: 0,
      public?: true,
      constraints: [min: 0]

    attribute :estimated_cost_micro_usdc, :integer,
      allow_nil?: false,
      default: 0,
      public?: true,
      constraints: [min: 0]

    # Provenance & peer verification
    attribute :author_actor_id, :string, public?: true, constraints: [max_length: 120]
    attribute :author_name, :string, public?: true, constraints: [max_length: 120]
    attribute :reviewer_actor_id, :string, public?: true, constraints: [max_length: 120]
    attribute :reviewer_name, :string, public?: true, constraints: [max_length: 120]
    attribute :verdict, :string, public?: true, constraints: [max_length: 32]
    attribute :verification_receipt, :map, public?: true
    attribute :artifact_refs, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :dead_end_reason, :string, public?: true, constraints: [max_length: 2_000]
    attribute :steer_notes, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :external_refs, :map, allow_nil?: false, default: %{}, public?: true

    timestamps()
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet:flight"
    broadcast_type :phoenix_broadcast

    publish_all :create, [:fleet_id], event: "flight_changed"
    publish_all :update, [:fleet_id], event: "flight_changed"
  end

  code_interface do
    define :list_work_units, action: :in_fleet, args: [:fleet_id]
    define :list_dead_ends, action: :dead_ends_in_fleet, args: [:fleet_id]
    define :get_work_unit, action: :get_in_fleet, args: [:fleet_id, :id], not_found_error?: false
    define :list_work_units_by_ids, action: :by_ids_in_fleet, args: [:fleet_id, :ids]

    define :find_open_work_units_by_external_ref,
      action: :find_open_by_external_ref,
      args: [:fleet_id, :external_ref]

    define :spawn_work_unit, action: :spawn
    define :claim_work_unit, action: :claim
    define :renew_work_unit, action: :renew
    define :release_work_unit, action: :release
    define :reap_expired_lease, action: :reap_expired_lease
    define :list_expired_leases, action: :expired_leases
    define :promote_work_unit, action: :promote
    define :collapse_work_unit, action: :collapse
    define :steer_work_unit, action: :steer, args: [:note]
    define :submit_work_unit, action: :submit
    define :review_work_unit, action: :review, args: [:verdict]
    define :approve_ship_work_unit, action: :approve_ship
    define :mark_work_unit_dead_end, action: :mark_dead_end
    define :cancel_work_unit, action: :cancel
    define :update_work_unit_gate_policy, action: :update_gate_policy
    define :link_work_unit_graph_item, action: :link_graph_item
  end

  @gate_stages ~w(plan execute review ship)
  @gate_values ~w(auto verifier_gate peer_gate human_gate)

  defp sanitize_gate_policy(existing, incoming) when is_map(incoming) do
    base = Map.merge(@default_gate_policy, existing || %{})

    Enum.reduce(incoming, base, fn {k, v}, acc ->
      key = to_string(k)
      val = to_string(v)

      if key in @gate_stages and val in @gate_values,
        do: Map.put(acc, key, val),
        else: acc
    end)
  end

  defp sanitize_gate_policy(existing, _incoming),
    do: Map.merge(@default_gate_policy, existing || %{})

  defp normalize_utc_datetime(%DateTime{} = dt), do: dt
  defp normalize_utc_datetime(%NaiveDateTime{} = ndt), do: DateTime.from_naive!(ndt, "Etc/UTC")
  defp normalize_utc_datetime(_other), do: nil

  defp active_other_holder?(holder_id, expires_at, actor_id, now)
       when is_binary(holder_id) and holder_id != actor_id do
    case normalize_utc_datetime(expires_at) do
      %DateTime{} = dt -> DateTime.compare(dt, now) == :gt
      nil -> false
    end
  end

  defp active_other_holder?(_holder_id, _expires_at, _actor_id, _now), do: false

  defp lock_and_verify_claim(changeset, actor_id, ttl) do
    now = DateTime.utc_now()

    case Regents.Repo.query(
           "SELECT stage, lease_holder_id, lease_expires_at FROM keyfleet_app.flight_work_units WHERE id = $1 FOR UPDATE",
           [Ecto.UUID.dump!(changeset.data.id)]
         ) do
      {:ok, %{rows: [[stage, holder_id, expires_at]]}} ->
        expires_dt = normalize_utc_datetime(expires_at)

        cond do
          stage not in ["plan", "execute"] ->
            Ash.Changeset.add_error(changeset,
              field: :stage,
              message: "cannot claim work unit in stage #{stage}"
            )

          active_other_holder?(holder_id, expires_dt, actor_id, now) ->
            Ash.Changeset.add_error(
              changeset,
              TaskClaimedError.exception(
                work_unit_id: changeset.data.id,
                lease_holder_id: holder_id,
                lease_expires_at: if(expires_dt, do: DateTime.to_iso8601(expires_dt), else: nil)
              )
            )

          true ->
            changeset
            |> Ash.Changeset.force_change_attribute(
              :lease_expires_at,
              DateTime.add(now, ttl, :second)
            )
            |> Ash.Changeset.force_change_attribute(:heartbeat_at, now)
        end

      _other ->
        changeset
    end
  end

  defp lock_and_verify_renew(changeset, actor_id, ttl, retry_delta, cost_delta) do
    now = DateTime.utc_now()

    case Regents.Repo.query(
           "SELECT lease_holder_id, lease_expires_at, retry_count, estimated_cost_micro_usdc FROM keyfleet_app.flight_work_units WHERE id = $1 FOR UPDATE",
           [Ecto.UUID.dump!(changeset.data.id)]
         ) do
      {:ok, %{rows: [[holder_id, expires_at, live_retries, live_cost]]}} ->
        expires_dt = normalize_utc_datetime(expires_at)

        if active_other_holder?(holder_id, expires_dt, actor_id, now) do
          Ash.Changeset.add_error(
            changeset,
            LeaseMismatchError.exception(
              work_unit_id: changeset.data.id,
              actor_id: actor_id,
              lease_holder_id: holder_id
            )
          )
        else
          changeset
          |> Ash.Changeset.force_change_attribute(
            :lease_expires_at,
            DateTime.add(now, ttl, :second)
          )
          |> Ash.Changeset.force_change_attribute(:heartbeat_at, now)
          |> Ash.Changeset.force_change_attribute(:retry_count, (live_retries || 0) + retry_delta)
          |> Ash.Changeset.force_change_attribute(
            :estimated_cost_micro_usdc,
            (live_cost || 0) + cost_delta
          )
        end

      _other ->
        changeset
    end
  end
end
