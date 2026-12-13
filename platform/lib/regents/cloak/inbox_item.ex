defmodule Regents.Cloak.InboxItem do
  @moduledoc """
  AshPostgres resource for unified Trio inbox items (`cloak_approval`,
  `siwa_payment_request`, `keyfleet_routine`, `techtree_routine`) with atomic
  acknowledgement transitions and desktop-presence push suppression metadata.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Regents.Account.Actors.Human
  alias Regents.Cloak.Validations.{NotExpired, StatusEquals}

  @kinds [
    "cloak_approval",
    "siwa_payment_request",
    "keyfleet_routine",
    "techtree_routine"
  ]

  @approval_kinds [
    "wallet_transfer",
    "arc_bridge",
    "shielded_withdrawal",
    "spend_cap_override",
    "railgun_shielded",
    "privacy_pools_v2",
    "zkapi_credential",
    "pq_frame_tx",
    "secret_tripwire",
    "permission_center"
  ]

  @ack_statuses ["approved", "rejected", "acknowledged"]

  postgres do
    table "cloak_inbox_items"
    repo(Regents.Repo)

    custom_indexes do
      index([:human_account_id, :status, :inserted_at])

      index([:human_account_id, :external_id],
        unique: true,
        where: "external_id IS NOT NULL",
        name: "cloak_inbox_items_human_external_id_unique_index"
      )
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :human_account_id, :integer do
      allow_nil? false
      public? true
    end

    attribute :privy_user_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 160
    end

    attribute :kind, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 64
    end

    attribute :approval_kind, :string do
      allow_nil? true
      public? true
      constraints min_length: 1, max_length: 64
    end

    attribute :external_id, :string do
      allow_nil? true
      public? true
      constraints max_length: 160
    end

    attribute :machine_id, :string do
      allow_nil? true
      public? true
      constraints max_length: 128
    end

    attribute :machine_name, :string do
      allow_nil? true
      public? true
      constraints max_length: 120
    end

    attribute :title, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 200
    end

    attribute :summary, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 1000
    end

    attribute :status, :string do
      allow_nil? false
      default "pending"
      public? true
      constraints min_length: 1, max_length: 32
    end

    attribute :push_suppressed_reason, :string do
      allow_nil? true
      public? true
      constraints max_length: 80
    end

    attribute :metadata, :map do
      allow_nil? false
      default %{}
      public? true
    end

    attribute :expires_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    timestamps()
  end

  actions do
    read :read do
      primary? true
    end

    create :record do
      accept [
        :privy_user_id,
        :kind,
        :approval_kind,
        :external_id,
        :machine_id,
        :machine_name,
        :title,
        :summary,
        :push_suppressed_reason,
        :metadata,
        :expires_at
      ]

      validate one_of(:kind, @kinds)
      validate one_of(:approval_kind, @approval_kinds), where: [present(:approval_kind)]

      change fn
        changeset, %{actor: %Human{human_account_id: account_id}} ->
          changeset
          |> Ash.Changeset.force_change_attribute(:human_account_id, account_id)
          |> Ash.Changeset.force_change_attribute(:status, "pending")

        changeset, _context ->
          changeset
      end
    end

    read :list_for_human do
      argument :status, :string,
        allow_nil?: true,
        constraints: [match: ~r/\A(pending|approved|rejected|acknowledged|expired)\z/]

      argument :limit, :integer, allow_nil?: false, default: 50, constraints: [min: 1, max: 100]

      argument :as_of, :utc_datetime_usec, allow_nil?: true

      filter expr(human_account_id == ^actor(:human_account_id))

      prepare fn query, _context ->
        now = Map.get(query.arguments, :as_of) || DateTime.utc_now()
        status = Map.get(query.arguments, :status)

        query
        |> filter_by_effective_status(status, now)
        |> Ash.Query.sort(inserted_at: :desc, id: :desc)
        |> Ash.Query.limit(query.arguments.limit)
      end
    end

    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id) and human_account_id == ^actor(:human_account_id))
    end

    update :acknowledge do
      accept []

      argument :status, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A(approved|rejected|acknowledged)\z/]

      validate {StatusEquals, expected: "pending", message: "inbox_item_already_decided"}
      validate {NotExpired, allow_nil?: true, message: "inbox_item_expired"}

      change set_attribute(:status, arg(:status))
    end
  end

  policies do
    policy action(:record) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:read, :list_for_human, :by_id, :acknowledge]) do
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  code_interface do
    define :record_inbox_item, action: :record

    define :list_inbox_items_for_human,
      action: :list_for_human,
      args: [:status, :limit]

    define :get_inbox_item_by_id,
      action: :by_id,
      args: [:id],
      not_found_error?: false

    define :acknowledge_inbox_item,
      action: :acknowledge,
      args: [:status]
  end

  @doc "Allowed inbox item kinds."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "Allowed approval_kind values."
  @spec approval_kinds() :: [String.t()]
  def approval_kinds, do: @approval_kinds

  @doc "Allowed acknowledge statuses."
  @spec ack_statuses() :: [String.t()]
  def ack_statuses, do: @ack_statuses

  @doc "Computes the effective public status, reporting `\"expired\"` once a pending item's `expires_at` passes."
  @spec effective_status(t(), DateTime.t()) :: String.t()
  def effective_status(item, now \\ DateTime.utc_now())

  def effective_status(%__MODULE__{status: "pending", expires_at: %DateTime{} = expires_at}, now) do
    if DateTime.compare(expires_at, now) != :gt, do: "expired", else: "pending"
  end

  def effective_status(%__MODULE__{status: status}, _now), do: status

  @doc "Serializes an inbox item into the canonical JSON API shape."
  @spec present(t(), DateTime.t()) :: map()
  def present(%__MODULE__{} = item, now \\ DateTime.utc_now()) do
    %{
      id: item.id,
      kind: item.kind,
      approvalKind: item.approval_kind,
      externalId: item.external_id,
      machineId: item.machine_id,
      machineName: item.machine_name,
      title: item.title,
      summary: item.summary,
      status: effective_status(item, now),
      pushSuppressedReason: item.push_suppressed_reason,
      metadata: item.metadata,
      expiresAt: if(item.expires_at, do: DateTime.to_iso8601(item.expires_at), else: nil),
      createdAt: DateTime.to_iso8601(item.inserted_at),
      updatedAt: DateTime.to_iso8601(item.updated_at)
    }
  end

  defp filter_by_effective_status(query, nil, _now), do: query

  defp filter_by_effective_status(query, "pending", now) do
    Ash.Query.filter(
      query,
      status == "pending" and (is_nil(expires_at) or expires_at > ^now)
    )
  end

  defp filter_by_effective_status(query, "expired", now) do
    Ash.Query.filter(
      query,
      status == "expired" or
        (status == "pending" and not is_nil(expires_at) and expires_at <= ^now)
    )
  end

  defp filter_by_effective_status(query, status, _now) when is_binary(status) do
    Ash.Query.filter(query, status == ^status)
  end

  defp filter_by_effective_status(query, _status, _now), do: query
end
