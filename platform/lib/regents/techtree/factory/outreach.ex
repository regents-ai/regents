defmodule Regents.Techtree.Factory.Outreach do
  @moduledoc """
  Founder-only qualified pilot outreach ledger (`techtree_app.pilot_outreach`).

  Separates outbound/inbound qualified outreach teams and their pipeline stage
  (`:contacted`, `:replied`, `:committed`, `:pilot_opened`, `:declined`) from
  actual `Regents.Techtree.Factory.Order` intake rows (`573(d)`). Strictly
  restricted to the configured pilot founder and internal system actor — zero
  customer, agent, or public access.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Factory,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPhoenix],
    primary_read_warning?: false

  @lanes [:skills, :evals, :environments, :models, :forecasting, :model_climb]
  @stages [:contacted, :replied, :committed, :pilot_opened, :declined]
  @founder Regents.Techtree.Factory.Order.Founder

  postgres do
    table "pilot_outreach"
    schema("techtree_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:stage, :inserted_at])
    end
  end

  actions do
    read :list do
      primary? true
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end

    read :by_id do
      get? true
    end

    create :create do
      primary? true

      accept [
        :company,
        :contact_name,
        :contact_email,
        :lane,
        :agent_setup,
        :stage,
        :notes,
        :order_id
      ]
    end

    update :update do
      primary? true

      accept [
        :company,
        :contact_name,
        :contact_email,
        :lane,
        :agent_setup,
        :stage,
        :notes,
        :order_id
      ]
    end
  end

  policies do
    policy always() do
      access_type :strict
      authorize_if @founder
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :company, :string,
      allow_nil?: false,
      constraints: [min_length: 1, max_length: 200, trim?: true]

    attribute :contact_name, :string, constraints: [max_length: 200]
    attribute :contact_email, :string, constraints: [max_length: 320]

    attribute :lane, :atom,
      allow_nil?: false,
      default: :skills,
      constraints: [one_of: @lanes]

    attribute :agent_setup, :string, constraints: [max_length: 500]

    attribute :stage, :atom,
      allow_nil?: false,
      default: :contacted,
      constraints: [one_of: @stages]

    attribute :notes, :string, constraints: [max_length: 4000]
    attribute :order_id, :uuid

    timestamps()
  end

  @doc "Supported outreach pipeline stages in funnel order."
  @spec stages() :: [atom()]
  def stages, do: @stages

  @doc "Supported Uplift Factory lanes."
  @spec lanes() :: [atom()]
  def lanes, do: @lanes

  code_interface do
    define :list_pilot_outreach,
      action: :list,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_pilot_outreach,
      action: :by_id,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :create_pilot_outreach,
      action: :create,
      functions: [:subject, :can, :can?, :action, :action!]

    define :update_pilot_outreach,
      action: :update,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
