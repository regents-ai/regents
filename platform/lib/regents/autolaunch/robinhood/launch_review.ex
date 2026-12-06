defmodule Regents.Autolaunch.Robinhood.LaunchReview do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Sort

  postgres do
    table "robinhood_launch_reviews"
    schema("autolaunch_app")
    repo(Regents.Repo)
  end

  actions do
    defaults [:read]

    create :record do
      accept [
        :chain_id,
        :signer,
        :human_account_id,
        :name,
        :symbol,
        :stock,
        :telegram,
        :discord,
        :links
      ]
    end

    # kept for the person the pairing names while the pairing is locked.
    create :agent_record do
      accept [:chain_id, :signer, :name, :symbol, :stock, :telegram, :discord, :links]
      change set_attribute(:human_account_id, actor(:human_account_id))
      change set_attribute(:prepared_by, :agent)
      change {RegentAgents.RequirePairing, repo: Regents.Repo}

      change {Regents.Autolaunch.AgentLaunch.Preparations,
              of: [:human_account_id, :chain_id],
              same: [:signer, :name, :symbol, :stock, :telegram, :discord, :links]}
    end

    read :agent_preparations do
      filter expr(prepared_by == :agent and is_nil(adopted_at))
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end

    destroy :trim do
      validate attribute_equals(:prepared_by, :agent)
      validate absent(:adopted_at)
    end

    update :adopt do
      accept []
      change set_attribute(:adopted_at, &DateTime.utc_now/0)
    end

    read :matching do
      get? true
      argument :chain_id, :integer, allow_nil?: false
      argument :signer, :string, allow_nil?: false
      argument :name, :string, allow_nil?: false
      argument :symbol, :string, allow_nil?: false
      argument :stock, :string, allow_nil?: false

      filter expr(
               chain_id == ^arg(:chain_id) and signer == ^arg(:signer) and name == ^arg(:name) and
                 symbol == ^arg(:symbol) and stock == ^arg(:stock)
             )

      prepare build(
                sort: [
                  {Ash.Sort.expr_sort(prepared_by == :agent, :boolean), :asc},
                  inserted_at: :desc
                ],
                limit: 1
              )
    end
  end

  policies do
    bypass action(:agent_record) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy always() do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :chain_id, :integer, allow_nil?: false, constraints: [min: 1]
    attribute :signer, :string, allow_nil?: false, constraints: [min_length: 42, max_length: 42]
    attribute :human_account_id, :integer, allow_nil?: false
    attribute :name, :string, allow_nil?: false, constraints: [trim?: false]
    attribute :symbol, :string, allow_nil?: false, constraints: [trim?: false]
    attribute :stock, :string, allow_nil?: false, constraints: [min_length: 42, max_length: 42]
    attribute :telegram, :string, constraints: [max_length: 256]
    attribute :discord, :string, constraints: [max_length: 256]

    attribute :links, {:array, :string},
      allow_nil?: false,
      default: [],
      constraints: [max_length: 3, items: [max_length: 256]]

    attribute :prepared_by, :atom,
      allow_nil?: false,
      default: :person,
      constraints: [one_of: [:person, :agent]]

    attribute :adopted_at, :utc_datetime_usec
    create_timestamp :inserted_at
  end
end
