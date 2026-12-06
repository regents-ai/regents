defmodule Regents.Autolaunch.Stocks.LaunchOperation do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Sort

  @steps [:launch]
  @states [:prepared, :chain_verified]

  postgres do
    table "stock_launch_operations"
    schema("autolaunch_app")
    repo(Regents.Repo)

    references do
      reference(:human_account, on_delete: :restrict)
      reference(:launch_draft, on_delete: :restrict)
    end

    identity_index_names(unique_action_id: "stock_launch_operations_action_id_index")
  end

  actions do
    defaults [:read]

    read :by_action_id do
      get? true
      argument :action_id, :string, allow_nil?: false
      filter expr(action_id == ^arg(:action_id))
    end

    read :for_signer_on_chain do
      argument :signer, :string, allow_nil?: false
      argument :chain_id, :integer, allow_nil?: false

      filter expr(
               string_downcase(signer) == string_downcase(^arg(:signer)) and
                 fragment("(?->'chain'->>'chain_id')::bigint = ?", review, ^arg(:chain_id))
             )

      prepare build(
                sort: [
                  {Ash.Sort.expr_sort(prepared_by == :agent, :boolean), :asc},
                  inserted_at: :desc
                ]
              )
    end

    read :by_id_for_update do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare fn query, _context -> Ash.Query.lock(query, :for_update) end
    end

    update :verify do
      accept [:result]
      validate attribute_equals(:state, :prepared)
      change set_attribute(:state, :chain_verified)
      change set_attribute(:terminal_at, &DateTime.utc_now/0)
    end

    create :prepare do
      accept [:action_id, :review, :signer, :step]
      argument :human_account_id, :integer, allow_nil?: false
      argument :launch_draft_id, :uuid, allow_nil?: false
      change set_attribute(:human_account_id, arg(:human_account_id))
      change set_attribute(:launch_draft_id, arg(:launch_draft_id))
    end

    # kept for the person the pairing names while the pairing is locked.
    create :agent_prepare do
      accept [:action_id, :review, :signer, :step]
      argument :launch_draft_id, :uuid, allow_nil?: false
      change set_attribute(:human_account_id, actor(:human_account_id))
      change set_attribute(:launch_draft_id, arg(:launch_draft_id))

      validate {Regents.Autolaunch.AgentLaunch.PersonsDraft,
                draft: Regents.Autolaunch.Stocks.LaunchDraft},
               only_when_valid?: true

      change set_attribute(:prepared_by, :agent)
      change {RegentAgents.RequirePairing, repo: Regents.Repo}

      change {Regents.Autolaunch.AgentLaunch.Preparations,
              of: [:launch_draft_id], same: [:review]}
    end

    read :agent_preparations do
      filter expr(prepared_by == :agent and state == :prepared)
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end

    destroy :trim do
      validate attribute_equals(:prepared_by, :agent)
      validate attribute_equals(:state, :prepared)
    end
  end

  policies do
    bypass action(:agent_prepare) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy always() do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :action_id, :string,
      allow_nil?: false,
      constraints: [min_length: 64, max_length: 64]

    attribute :review, :map, source: :envelope, allow_nil?: false, sensitive?: true

    attribute :signer, :string,
      allow_nil?: false,
      constraints: [min_length: 42, max_length: 42]

    attribute :step, :atom, allow_nil?: false, constraints: [one_of: @steps]
    attribute :state, :atom, allow_nil?: false, default: :prepared, constraints: [one_of: @states]

    attribute :prepared_by, :atom,
      allow_nil?: false,
      default: :person,
      constraints: [one_of: [:person, :agent]]

    attribute :result, :map, default: %{}
    attribute :reason, :string, constraints: [max_length: 120], select_by_default?: false
    attribute :terminal_at, :utc_datetime_usec
    timestamps()
  end

  relationships do
    belongs_to :human_account, Regents.Account.Accounts.HumanAccount do
      allow_nil? false
      attribute_type :integer
    end

    belongs_to :launch_draft, Regents.Autolaunch.Stocks.LaunchDraft do
      allow_nil? false
    end
  end

  identities do
    identity :unique_action_id, [:action_id]
  end
end
