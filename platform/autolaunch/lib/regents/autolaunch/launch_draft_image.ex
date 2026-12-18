defmodule Regents.Autolaunch.LaunchDraftImage.Changes.AssignOwner do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Account.Actors.Human

  @impl true
  def change(cs, _, %{actor: %Human{human_account_id: id}}) when is_integer(id),
    do: Ash.Changeset.change_attribute(cs, :human_account_id, id)

  def change(cs, _, _), do: cs
end

defmodule Regents.Autolaunch.LaunchDraftImage do
  @moduledoc false
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.LaunchDraft
  alias Regents.Autolaunch.LaunchDraftImage.Changes.{AssignOwner, PrepareImmutableImage}

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  @reuse_fields ~w(id digest content_type byte_size bytes original_filename human_account_id launch_draft_id)a

  postgres do
    table "launch_draft_images"
    schema("autolaunch_app")
    repo(Regents.Repo)

    references do
      reference(:human_account, on_delete: :restrict)
      reference(:launch_draft, on_delete: :restrict)
    end
  end

  actions do
    create :store_for_owner do
      accept ~w(bytes content_type original_filename launch_draft_id)a
      change AssignOwner
      change PrepareImmutableImage
    end

    read :read, primary?: true, filter: expr(human_account_id == ^actor(:human_account_id))

    read :mine_by_id do
      get? true
      argument :launch_draft_id, :uuid, allow_nil?: false
      argument :id, :uuid, allow_nil?: false

      filter expr(
               human_account_id == ^actor(:human_account_id) and
                 launch_draft_id == ^arg(:launch_draft_id) and id == ^arg(:id)
             )
    end

    read :mine_for_reuse do
      get? true
      argument :launch_draft_id, :uuid, allow_nil?: false
      argument :digest, :string, allow_nil?: false

      filter expr(
               human_account_id == ^actor(:human_account_id) and
                 launch_draft_id == ^arg(:launch_draft_id) and digest == ^arg(:digest)
             )

      prepare build(select: @reuse_fields)
    end

    read :public_by_id_and_digest do
      get? true
      argument :id, :uuid, allow_nil?: false
      argument :digest, :string, allow_nil?: false
      filter expr(id == ^arg(:id) and digest == ^arg(:digest))
      prepare build(select: ~w(id digest content_type byte_size bytes)a)
    end

    read :public_colors do
      argument :ids, {:array, :uuid}, allow_nil?: false
      filter expr(id in ^arg(:ids))
      prepare build(select: [:id, :digest, :color])
    end
  end

  policies do
    policy action([:store_for_owner, :mine_by_id, :mine_for_reuse]),
      do: authorize_if(actor_attribute_equals(:__struct__, Human))

    policy action(:read) do
      authorize_if actor_attribute_equals(:__struct__, Human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([:read, :mine_by_id, :mine_for_reuse]),
      do: authorize_if(expr(human_account_id == ^actor(:human_account_id)))

    policy action([:public_by_id_and_digest, :public_colors]), do: authorize_if(always())
  end

  attributes do
    uuid_primary_key :id

    attribute :digest, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A[0-9a-f]{64}\z/, max_length: 64]

    attribute :content_type, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\Aimage\/(png|jpeg|webp)\z/]

    attribute :byte_size, :integer,
      allow_nil?: false,
      public?: true,
      constraints: [min: 1, max: 2_097_152]

    attribute :color, :string,
      allow_nil?: false,
      public?: true,
      constraints: [match: ~r/\A#[0-9a-f]{6}\z/, max_length: 7]

    attribute :bytes, :binary, allow_nil?: false, sensitive?: true, select_by_default?: false

    attribute :original_filename, :string,
      allow_nil?: false,
      constraints: [min_length: 1, max_length: 255]

    timestamps()
  end

  relationships do
    belongs_to :human_account, HumanAccount, allow_nil?: false, attribute_type: :integer
    belongs_to :launch_draft, LaunchDraft, allow_nil?: false, read_action: :mine
  end

  identities do
    identity :one_version_per_draft, [:launch_draft_id, :digest]
  end

  code_interface do
    define :create_launch_draft_image,
      action: :store_for_owner,
      args: [:bytes, :content_type, :original_filename, :launch_draft_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_launch_draft_image_for_reuse,
      action: :mine_for_reuse,
      args: [:launch_draft_id, :digest],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_launch_draft_image_by_id,
      action: :mine_by_id,
      args: [:launch_draft_id, :id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_public_launch_draft_image,
      action: :public_by_id_and_digest,
      args: [:id, :digest],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :launch_draft_image_colors,
      action: :public_colors,
      args: [:ids],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
