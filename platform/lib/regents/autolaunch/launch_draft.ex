defmodule Regents.Autolaunch.LaunchDraft.Changes.ConfirmAgentTreasury do
  @moduledoc false
  use Ash.Resource.Change
  alias Ash.Error.Changes.InvalidArgument
  alias RegentChain.Address
  alias Regents.Autolaunch.LaunchDraft

  @impl true
  def change(changeset, _opts, context) do
    shown = Ash.Changeset.get_argument(changeset, :treasury)
    Ash.Changeset.before_action(changeset, &confirm_shown(&1, shown, context.actor))
  end

  defp confirm_shown(changeset, shown, actor) do
    with {:ok, draft} <-
           Regents.Autolaunch.get_my_launch_draft_for_update(changeset.data.id, actor: actor),
         true <- LaunchDraft.treasury_confirmation_needed?(draft),
         true <- Address.equal?(draft.treasury, shown) do
      Ash.Changeset.force_change_attribute(
        %{changeset | data: draft},
        :agent_set_fields,
        draft.agent_set_fields -- [:treasury, :treasury_path]
      )
    else
      _changed ->
        Ash.Changeset.add_error(
          changeset,
          InvalidArgument.exception(field: :treasury, message: "treasury_changed")
        )
    end
  end
end

defmodule Regents.Autolaunch.LaunchDraft.Changes.EnsurePartialDefaults do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    changeset
    |> Ash.Changeset.change_new_attribute(:name, "")
    |> Ash.Changeset.change_new_attribute(:symbol, "")
  end
end

defmodule Regents.Autolaunch.LaunchDraft do
  @moduledoc false
  alias Regents.Autolaunch.{LaunchDraftImage, LaunchDraftImageStorage, LaunchLinks, Ticker}

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @account_token_fields [:name, :symbol, :description, :website | LaunchLinks.fields()]
  @treasury_fields [:treasury, :treasury_path, :eoa_acknowledgement]
  @draft_fields @account_token_fields ++ @treasury_fields
  @agent_fields @account_token_fields ++ [:treasury, :treasury_path]
  @eoa_acknowledgement "This auction will be owned by my EOA private key, and significant harm and token value will happen if it is lost or compromised. I was warned to create a Gnosis Safe or 0xSplits smart account as the owner, and I realize auction bidders and token owners will see that it is EOA-owned and more risky. I accept these problems, and wish to continue with EOA ownership of the token."
  @metadata_limits [name: 64, description: 512]
  @address ~r/\A0x[0-9a-fA-F]{40}\z/
  @zero_address "0x" <> String.duplicate("0", 40)
  @site_website "https://autolaunch.sh"

  def agent_fields, do: @agent_fields
  def token_details_complete?(draft), do: missing_token_details(draft) == []

  def missing_token_details(draft, image_ok \\ nil) do
    img? = if is_function(image_ok, 1), do: image_ok.(draft), else: image_complete?(draft)
    web = Map.get(draft, :website)

    for({f, lim} <- @metadata_limits, not within?(Map.get(draft, f), lim), do: f) ++
      if(Ticker.complete?(Map.get(draft, :symbol)), do: [], else: [:symbol]) ++
      if(web in [nil, ""] or LaunchLinks.web_link?(web), do: [], else: [:website]) ++
      Keyword.keys(LaunchLinks.problems(draft)) ++
      if(img?, do: [], else: [:image])
  end

  def treasury_complete?(draft) do
    path = Map.get(draft, :treasury_path)

    treasury_address?(Map.get(draft, :treasury)) and path in [:safe, :contract, :eoa] and
      (path != :eoa or Map.get(draft, :eoa_acknowledgement) == @eoa_acknowledgement)
  end

  def treasury_confirmation_needed?(draft) do
    Map.get(draft, :treasury_path) in [:safe, :contract] and
      Enum.any?([:treasury, :treasury_path], &(&1 in Map.get(draft, :agent_set_fields, [])))
  end

  def treasury_address?(t),
    do: is_binary(t) and Regex.match?(@address, t) and String.downcase(t) != @zero_address

  def onchain_website(%{website: w}) when w in [nil, ""], do: @site_website
  def onchain_website(%{website: w}), do: w

  def image_complete?(draft),
    do:
      owned_image_complete?(
        draft,
        :launch_draft_image_id,
        :launch_draft_image,
        :launch_draft_id,
        LaunchDraftImage,
        LaunchDraftImageStorage
      )

  def owned_image_complete?(
        %{id: did, human_account_id: hid, image: img} = draft,
        id_k,
        rel_k,
        fk,
        mod,
        storage
      )
      when is_binary(did) and is_integer(hid) and is_binary(img) do
    case {Map.get(draft, id_k), Map.get(draft, rel_k)} do
      {iid, %{__struct__: ^mod} = owned} when is_binary(iid) ->
        valid_owned_image?(owned, iid, hid, Map.get(owned, fk) == did, img, storage)

      _ ->
        false
    end
  end

  def owned_image_complete?(_, _, _, _, _, _), do: false

  defp valid_owned_image?(owned, iid, hid, same_draft?, img, storage) do
    owned.id == iid and owned.human_account_id == hid and same_draft? and
      owned.digest =~ ~r/\A[0-9a-f]{64}\z/ and img == storage.public_url(owned) and
      byte_size(img) <= 256
  end

  defp within?(v, lim), do: is_binary(v) and v != "" and String.valid?(v) and byte_size(v) <= lim

  postgres do
    table "launch_drafts"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:human_account_id])
      index([:launch_draft_image_id])
    end
  end

  actions do
    read :agent_read, get?: true, filter: expr(human_account_id == ^actor(:human_account_id))

    create :agent_create do
      accept []
      change set_attribute(:human_account_id, actor(:human_account_id))
      change Regents.Autolaunch.LaunchDraft.Changes.EnsurePartialDefaults
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      upsert? true
      upsert_identity :one_account_owned_draft_per_human
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    update :agent_save do
      accept @agent_fields
      require_atomic? false
      change Regents.Autolaunch.LaunchDraft.Changes.UpcaseTicker
      validate Regents.Autolaunch.LaunchDraft.Validations.PartialFields

      change set_attribute(:eoa_acknowledgement, nil),
        where: [any([changing(:treasury), changing(:treasury_path)])]

      change {Regents.Autolaunch.LaunchDraft.Changes.AgentFields,
              fields: @agent_fields, mark: true}

      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change set_attribute(:last_agent_pairing_id, actor(:pairing_id))
    end

    update :agent_mark_image do
      accept []
      require_atomic? false
      change {Regents.Autolaunch.LaunchDraft.Changes.AgentFields, set: [:image], mark: true}
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change set_attribute(:last_agent_pairing_id, actor(:pairing_id))
    end

    create :create_for_owner do
      accept @draft_fields
      change Regents.Autolaunch.LaunchDraft.Changes.EnsurePartialDefaults
      validate Regents.Autolaunch.LaunchDraft.Validations.PartialFields
      change Regents.Autolaunch.LaunchDraft.Changes.AssignOwner
      upsert? true
      upsert_identity :one_account_owned_draft_per_human
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [updated_at: :desc, id: :asc], load: [:launch_draft_image])
    end

    read :mine_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(human_account_id == ^actor(:human_account_id) and id == ^arg(:id))
      prepare build(load: [:launch_draft_image])
    end

    read :mine_account_owned do
      get? true
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(load: [:launch_draft_image])
    end

    read :mine_by_id_for_update do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(human_account_id == ^actor(:human_account_id) and id == ^arg(:id))
      prepare build(load: [:launch_draft_image])
      prepare fn q, _ -> Ash.Query.lock(q, :for_update) end
    end

    update :autosave_token_details do
      accept @account_token_fields
      require_atomic? false
      change Regents.Autolaunch.LaunchDraft.Changes.UpcaseTicker
      validate Regents.Autolaunch.LaunchDraft.Validations.PartialFields

      change {Regents.Autolaunch.LaunchDraft.Changes.AgentFields,
              fields: @account_token_fields, mark: false}
    end

    update :autosave_treasury do
      accept @treasury_fields
      require_atomic? false
      validate Regents.Autolaunch.LaunchDraft.Validations.PartialFields

      change {Regents.Autolaunch.LaunchDraft.Changes.AgentFields,
              fields: [:treasury, :treasury_path], mark: false}
    end

    update :confirm_agent_treasury do
      accept []
      argument :treasury, :string, allow_nil?: false
      require_atomic? false
      change Regents.Autolaunch.LaunchDraft.Changes.ConfirmAgentTreasury
    end

    update :attach_image do
      argument :launch_draft_image_id, :uuid, allow_nil?: false
      require_atomic? false
      change Regents.Autolaunch.LaunchDraft.Changes.AttachOwnedImage

      change {Regents.Autolaunch.LaunchDraft.Changes.AgentFields,
              fields: [:launch_draft_image_id], mark: false}
    end

    read :naming_listed_launch do
      argument :human_account_id, :integer, allow_nil?: false
      argument :name, :string, allow_nil?: false, constraints: [trim?: false]
      argument :symbol, :string, allow_nil?: false, constraints: [trim?: false]

      filter expr(
               human_account_id == ^arg(:human_account_id) and name == ^arg(:name) and
                 symbol == ^arg(:symbol)
             )
    end

    update :clear do
      change set_attribute(:name, "")
      change set_attribute(:symbol, "")
      change set_attribute(:description, nil)
      change set_attribute(:website, nil)
      change set_attribute(:telegram, nil)
      change set_attribute(:discord, nil)
      change set_attribute(:other_link_1, nil)
      change set_attribute(:other_link_2, nil)
      change set_attribute(:other_link_3, nil)
      change set_attribute(:image, nil)
      change set_attribute(:launch_draft_image_id, nil)
      change set_attribute(:treasury, nil)
      change set_attribute(:treasury_path, :safe)
      change set_attribute(:eoa_acknowledgement, nil)
      change set_attribute(:agent_set_fields, [])
    end
  end

  policies do
    policy action([:agent_read, :agent_create, :agent_save, :agent_mark_image]) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([:agent_save, :agent_mark_image]) do
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action([
             :create_for_owner,
             :mine,
             :mine_by_id,
             :mine_account_owned,
             :mine_by_id_for_update,
             :autosave_token_details,
             :autosave_treasury,
             :confirm_agent_treasury,
             :attach_image
           ]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([
             :mine,
             :mine_by_id,
             :mine_account_owned,
             :mine_by_id_for_update,
             :autosave_token_details,
             :autosave_treasury,
             :confirm_agent_treasury,
             :attach_image
           ]) do
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action([:naming_listed_launch, :clear]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    attribute :last_agent_pairing_id, :uuid
    uuid_primary_key :id

    attribute :name, :string,
      source: :token_name,
      allow_nil?: false,
      default: "",
      public?: true,
      constraints: [allow_empty?: true]

    attribute :symbol, :string,
      allow_nil?: false,
      default: "",
      public?: true,
      constraints: [allow_empty?: true]

    attribute :description, :string, source: :summary, public?: true
    attribute :website, :string, public?: true
    attribute :telegram, :string, public?: true
    attribute :discord, :string, public?: true
    attribute :other_link_1, :string, public?: true
    attribute :other_link_2, :string, public?: true
    attribute :other_link_3, :string, public?: true
    attribute :image, :string, public?: true
    attribute :treasury, :string, public?: true

    attribute :treasury_path, :atom,
      allow_nil?: false,
      public?: true,
      default: :safe,
      constraints: [one_of: [:safe, :eoa, :contract]]

    attribute :eoa_acknowledgement, :string,
      public?: true,
      constraints: [max_length: 512, trim?: false]

    attribute :agent_set_fields, {:array, :atom},
      allow_nil?: false,
      public?: true,
      default: [],
      constraints: [items: [one_of: @agent_fields ++ [:image]]]

    timestamps()
  end

  relationships do
    belongs_to :human_account, Regents.Account.Accounts.HumanAccount,
      allow_nil?: false,
      attribute_type: :integer

    belongs_to :launch_draft_image, Regents.Autolaunch.LaunchDraftImage, allow_nil?: true
  end

  identities do
    identity :one_account_owned_draft_per_human, [:human_account_id]
  end
end
