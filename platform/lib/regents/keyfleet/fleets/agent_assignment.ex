defmodule Regents.Keyfleet.Fleets.AgentAssignment do
  @moduledoc """
  Per-fleet organization metadata for a cryptographically SIWA-paired agent
  (`RegentAgents.PairedAgent`) inside a private Personal Fleet
  (`keyfleet_app.fleet_agent_assignments`).

  Strictly annotates real paired agents (`paired_agent_id`) owned by the fleet's
  human owner — never stores unpaired or unverified agents. Carries the agent's
  specific Personal Agent Bench `runtime_label`, connection `surface`,
  `role_group`, capability tags, pause state, notes, and which `OnboardingPass`
  enrolled it so the adaptive 1–2 / ~10 / 50+ Roster UI stays fast and structured.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Fleets,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Keyfleet.Fleets.{Fleet, PersonalAgentCatalog}

  @surfaces PersonalAgentCatalog.surface_atoms()

  postgres do
    table "fleet_agent_assignments"
    schema("keyfleet_app")
    repo(Regents.Repo)
    migration_defaults(capabilities: "fragment(\"ARRAY[]::text[]\")")

    references do
      reference(:fleet, on_delete: :delete)
    end

    check_constraints do
      check_constraint(:surface, "fleet_agent_assignments_surface_valid",
        check: "surface IN ('cli', 'desktop', 'cloud', 'messaging', 'phone_email', 'other')"
      )
    end

    custom_indexes do
      index(["fleet_id", "role_group"], name: "fleet_agent_assignments_fleet_role_index")
      index(["owner_human_account_id"], name: "fleet_agent_assignments_owner_index")
      index(["onboarding_pass_id"], name: "fleet_agent_assignments_pass_index")
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :upsert, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
    publish :update, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
    publish :destroy, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
  end

  attributes do
    uuid_primary_key :id

    attribute :fleet_id, :string, allow_nil?: false, public?: true
    attribute :owner_human_account_id, :integer, allow_nil?: false, public?: true
    attribute :paired_agent_id, :uuid, allow_nil?: false, public?: true
    attribute :onboarding_pass_id, :uuid, public?: true

    attribute :runtime_label, :string do
      public? true
      constraints max_length: 80, trim?: true
    end

    attribute :surface, :atom do
      allow_nil? false
      default :cli
      public? true
      constraints one_of: @surfaces
    end

    attribute :role_group, :string do
      allow_nil? false
      default "general"
      public? true
      constraints min_length: 1, max_length: 40, trim?: true
    end

    attribute :capabilities, {:array, :string} do
      allow_nil? false
      default []
      public? true
    end

    attribute :paused, :boolean, allow_nil?: false, default: false, public?: true

    attribute :notes, :string do
      public? true
      constraints max_length: 240, trim?: true
    end

    timestamps()
  end

  relationships do
    belongs_to :fleet, Fleet do
      source_attribute :fleet_id
      destination_attribute :id
      attribute_type :string
      allow_nil? false
    end
  end

  identities do
    identity :unique_fleet_agent, [:fleet_id, :paired_agent_id]
  end

  actions do
    defaults [:read, :destroy]

    create :upsert do
      upsert? true
      upsert_identity :unique_fleet_agent

      upsert_fields [
        :onboarding_pass_id,
        :runtime_label,
        :surface,
        :role_group,
        :capabilities,
        :paused,
        :notes,
        :updated_at
      ]

      accept [
        :fleet_id,
        :owner_human_account_id,
        :paired_agent_id,
        :onboarding_pass_id,
        :runtime_label,
        :surface,
        :role_group,
        :capabilities,
        :paused,
        :notes
      ]

      change fn changeset, _context ->
        role =
          changeset
          |> Ash.Changeset.get_attribute(:role_group)
          |> PersonalAgentCatalog.normalize_role_group()

        caps =
          changeset
          |> Ash.Changeset.get_attribute(:capabilities)
          |> List.wrap()
          |> Enum.map(&(&1 |> to_string() |> String.trim() |> String.slice(0, 32)))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()
          |> Enum.take(12)

        changeset
        |> Ash.Changeset.force_change_attribute(:role_group, role)
        |> Ash.Changeset.force_change_attribute(:capabilities, caps)
      end
    end

    update :update do
      require_atomic? false
      accept [:runtime_label, :surface, :role_group, :capabilities, :paused, :notes]

      change fn changeset, _context ->
        case Ash.Changeset.fetch_change(changeset, :role_group) do
          {:ok, role} ->
            Ash.Changeset.force_change_attribute(
              changeset,
              :role_group,
              PersonalAgentCatalog.normalize_role_group(role)
            )

          :error ->
            changeset
        end
      end
    end

    read :for_fleet do
      argument :fleet_id, :string, allow_nil?: false
      filter expr(fleet_id == ^arg(:fleet_id))
      prepare build(sort: [inserted_at: :desc])
    end

    read :for_owner do
      argument :owner_human_account_id, :integer, allow_nil?: false
      filter expr(owner_human_account_id == ^arg(:owner_human_account_id))
      prepare build(sort: [updated_at: :desc])
    end

    read :for_onboarding_pass do
      argument :onboarding_pass_id, :uuid, allow_nil?: false
      filter expr(onboarding_pass_id == ^arg(:onboarding_pass_id))
      prepare build(sort: [inserted_at: :desc])
    end

    read :by_fleet_agent do
      get? true
      argument :fleet_id, :string, allow_nil?: false
      argument :paired_agent_id, :uuid, allow_nil?: false
      filter expr(fleet_id == ^arg(:fleet_id) and paired_agent_id == ^arg(:paired_agent_id))
    end
  end

  policies do
    bypass actor_attribute_equals(:role, :system) do
      authorize_if always()
    end

    policy action([
             :read,
             :for_fleet,
             :for_owner,
             :for_onboarding_pass,
             :by_fleet_agent,
             :update,
             :destroy
           ]) do
      authorize_if expr(owner_human_account_id == ^actor(:human_account_id))
    end

    policy action(:upsert) do
      authorize_if expr(
                     ^actor(:role) == :human and
                       owner_human_account_id == ^actor(:human_account_id)
                   )
    end
  end

  code_interface do
    define :list_agent_assignments_for_fleet, action: :for_fleet, args: [:fleet_id]
    define :list_agent_assignments_for_owner, action: :for_owner, args: [:owner_human_account_id]

    define :list_agent_assignments_for_pass,
      action: :for_onboarding_pass,
      args: [:onboarding_pass_id]

    define :get_agent_assignment,
      action: :by_fleet_agent,
      args: [:fleet_id, :paired_agent_id],
      not_found_error?: false

    define :upsert_agent_assignment, action: :upsert
    define :update_agent_assignment, action: :update
    define :delete_agent_assignment, action: :destroy
  end
end
