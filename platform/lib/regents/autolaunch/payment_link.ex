defmodule Regents.Autolaunch.PaymentLink do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System
  @addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-f]{40}\z/]
  @label [min_length: 1, max_length: 96, trim?: true]

  postgres do
    table "payment_links"
    schema("autolaunch_app")
    repo(Regents.Repo)
    custom_indexes(do: index([:subject_id]))
  end

  actions do
    read :by_subject_and_receiver do
      public? false
      get? true
      argument :subject_id, :uuid, allow_nil?: false
      argument :receiver_address, :string, allow_nil?: false, constraints: @addr

      filter expr(subject_id == ^arg(:subject_id) and receiver_address == ^arg(:receiver_address))
    end

    create :record_confirmation do
      public? false
      accept []
      upsert? true
      upsert_identity :unique_receiver_address
      upsert_fields []
      return_skipped_upsert? true
      argument :subject_id, :uuid, allow_nil?: false
      argument :receiver_address, :string, allow_nil?: false, constraints: @addr
      argument :label, :string, allow_nil?: false, constraints: @label
      change set_attribute(:subject_id, arg(:subject_id))
      change set_attribute(:receiver_address, arg(:receiver_address))
      change set_attribute(:label, arg(:label))
      upsert_condition expr(false)
    end
  end

  policies do
    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id, public?: false
    attribute :receiver_address, :string, allow_nil?: false, public?: true, constraints: @addr
    attribute :label, :string, allow_nil?: false, public?: true, constraints: @label
    create_timestamp :created_at
  end

  relationships do
    belongs_to :subject, Regents.Autolaunch.Subject, allow_nil?: false
  end

  identities do
    identity :unique_receiver_address, [:receiver_address]
  end
end
