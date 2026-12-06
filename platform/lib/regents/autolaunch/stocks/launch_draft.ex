defmodule Regents.Autolaunch.Stocks.LaunchDraft.Changes.CarryStock do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Autolaunch.Stocks.Assets

  @impl true
  def change(cs, _, _), do: Ash.Changeset.force_change_attribute(cs, :stock_address, carried(cs))

  defp carried(%{data: %{chain: from, stock_address: addr}}) when is_binary(addr) do
    case Assets.counterpart(from, addr) do
      {:ok, %{address: c}} -> c
      :error -> nil
    end
  end

  defp carried(_), do: nil
end

defmodule Regents.Autolaunch.Stocks.LaunchDraft.Changes.DeriveStockChainId do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Autolaunch.{LaunchChain, Stocks.Assets}

  @impl true
  def change(cs, _, _) do
    ch = Ash.Changeset.get_attribute(cs, :chain)

    if ch in LaunchChain.chains(),
      do: Ash.Changeset.force_change_attribute(cs, :stock_chain_id, Assets.chain_id(ch)),
      else: Ash.Changeset.add_error(cs, field: :chain, message: "is not a launch chain")
  end
end

defmodule Regents.Autolaunch.Stocks.LaunchDraft do
  @moduledoc false
  alias Regents.Account.Accounts.HumanAccount
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.{LaunchChain, LaunchDraft, LaunchLinks}

  alias Regents.Autolaunch.LaunchDraft.Changes.{AgentFields, AssignOwner, AttachOwnedImage}
  alias Regents.Autolaunch.LaunchDraft.Changes.UpcaseTicker

  alias Regents.Autolaunch.LaunchDraft.Validations.PartialFields
  alias Regents.Autolaunch.Stocks.{Assets, LaunchDraftImage, LaunchDraftImageStorage}
  alias Regents.Autolaunch.Stocks.LaunchDraft.Changes.{CarryStock, DeriveStockChainId}

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  @token_fields [:name, :symbol, :description, :website | LaunchLinks.fields()]
  @terms_fields [:stock_address]
  @agent_fields @token_fields ++ [:chain, :stock_address]
  @human_owned ~w(mine_account_owned mine_by_id mine_by_id_for_update autosave_token_details autosave_terms choose_chain attach_image)a

  def agent_fields, do: @agent_fields
  def token_details_complete?(draft), do: missing_token_details(draft) == []
  def missing(draft), do: missing_token_details(draft) ++ missing_terms(draft)
  def onchain_website(draft), do: LaunchDraft.onchain_website(draft)
  def launch_ready?(draft), do: token_details_complete?(draft) and missing_terms(draft) == []

  defp missing_token_details(draft) do
    LaunchDraft.missing_token_details(draft, fn d ->
      LaunchDraft.owned_image_complete?(
        d,
        :stock_launch_draft_image_id,
        :stock_launch_draft_image,
        :stock_launch_draft_id,
        LaunchDraftImage,
        LaunchDraftImageStorage
      )
    end)
  end

  defp missing_terms(draft) do
    case Assets.fetch_admitted(
           Map.get(draft, :stock_chain_id),
           Map.get(draft, :stock_address) || ""
         ) do
      {:ok, _} -> []
      _ -> [:stock_address]
    end
  end

  defp validate_stock(cs, allow_blank?) do
    addr = Ash.Changeset.get_attribute(cs, :stock_address)

    changing? =
      Ash.Changeset.changing_attribute?(cs, :stock_address) or
        Ash.Changeset.changing_attribute?(cs, :chain)

    cond do
      not changing? ->
        :ok

      allow_blank? and addr in [nil, ""] ->
        :ok

      match?(
        {:ok, _},
        Assets.fetch_admitted(Assets.chain_id(Ash.Changeset.get_attribute(cs, :chain)), addr)
      ) ->
        :ok

      true ->
        {:error, field: :stock_address, message: "is not available to pair on this network"}
    end
  end

  postgres do
    table "stock_launch_drafts"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:stock_launch_draft_image_id])
    end

    references do
      reference(:human_account, on_delete: :restrict)
      reference(:stock_launch_draft_image, on_delete: :restrict)
    end
  end

  actions do
    read :agent_read, get?: true, filter: expr(human_account_id == ^actor(:human_account_id))

    create :agent_create do
      accept []
      change set_attribute(:human_account_id, actor(:human_account_id))
      change DeriveStockChainId
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      upsert? true
      upsert_identity :one_stocks_draft_per_human
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    update :agent_save do
      accept @agent_fields
      require_atomic? false
      change UpcaseTicker
      validate {PartialFields, lane: :stocks}
      change DeriveStockChainId
      change CarryStock, where: [changing(:chain), negate(changing(:stock_address))]
      validate fn cs, _ -> validate_stock(cs, false) end
      change {AgentFields, fields: @agent_fields, mark: true}
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change set_attribute(:last_agent_pairing_id, actor(:pairing_id))
    end

    update :agent_mark_image do
      accept []
      require_atomic? false
      change {AgentFields, set: [:image], mark: true}
      change {RegentAgents.RequirePairing, repo: Regents.Repo}
      change set_attribute(:last_agent_pairing_id, actor(:pairing_id))
    end

    create :create_for_owner do
      change AssignOwner
      change DeriveStockChainId
      upsert? true
      upsert_identity :one_stocks_draft_per_human
      upsert_fields []
      upsert_condition expr(false)
      return_skipped_upsert? true
    end

    read :mine_account_owned do
      get? true
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(load: [:stock_launch_draft_image])
    end

    read :mine_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(human_account_id == ^actor(:human_account_id) and id == ^arg(:id))
      prepare build(load: [:stock_launch_draft_image])
    end

    read :mine_by_id_for_update do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(human_account_id == ^actor(:human_account_id) and id == ^arg(:id))
      prepare build(load: [:stock_launch_draft_image])
      prepare fn q, _ -> Ash.Query.lock(q, :for_update) end
    end

    update :autosave_token_details do
      accept @token_fields
      require_atomic? false
      change UpcaseTicker
      validate {PartialFields, lane: :stocks}
      change {AgentFields, fields: @token_fields, mark: false}
    end

    update :autosave_terms do
      accept [:chain | @terms_fields]
      require_atomic? false
      change DeriveStockChainId
      validate {PartialFields, lane: :stocks}
      validate fn cs, _ -> validate_stock(cs, true) end, before_action?: true
      change {AgentFields, fields: [:chain | @terms_fields], mark: false}
    end

    update :choose_chain do
      accept [:chain]
      require_atomic? false
      change DeriveStockChainId
      change CarryStock, where: [changing(:chain)]
      change {AgentFields, fields: [:chain, :stock_address], mark: false}
    end

    update :attach_image do
      argument :stock_launch_draft_image_id, :uuid, allow_nil?: false
      require_atomic? false
      change {AttachOwnedImage, lane: :stocks}
      change {AgentFields, fields: [:stock_launch_draft_image_id], mark: false}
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
      change set_attribute(:stock_launch_draft_image_id, nil)
      change set_attribute(:stock_address, nil)
      change set_attribute(:agent_set_fields, [])
    end
  end

  policies do
    policy action([:agent_read, :agent_create, :agent_save, :agent_mark_image]),
      do: authorize_if({RegentAgents.Checks.Paired, repo: Regents.Repo})

    policy action([:agent_save, :agent_mark_image]),
      do: authorize_if(expr(human_account_id == ^actor(:human_account_id)))

    policy action([:create_for_owner | @human_owned]),
      do: authorize_if(actor_attribute_equals(:__struct__, Human))

    policy action(@human_owned),
      do: authorize_if(expr(human_account_id == ^actor(:human_account_id)))

    policy action([:naming_listed_launch, :clear]),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    attribute :last_agent_pairing_id, :uuid
    uuid_primary_key :id

    attribute :chain, :atom,
      allow_nil?: false,
      public?: true,
      default: :base,
      constraints: [one_of: LaunchChain.chains()]

    attribute :name, :string, allow_nil?: false, default: "", constraints: [allow_empty?: true]
    attribute :symbol, :string, allow_nil?: false, default: "", constraints: [allow_empty?: true]
    attribute :description, :string
    attribute :website, :string
    attribute :telegram, :string
    attribute :discord, :string
    attribute :other_link_1, :string
    attribute :other_link_2, :string
    attribute :other_link_3, :string
    attribute :image, :string
    attribute :stock_address, :string
    attribute :stock_chain_id, :integer, allow_nil?: false

    attribute :agent_set_fields, {:array, :atom},
      allow_nil?: false,
      public?: true,
      default: [],
      constraints: [items: [one_of: @agent_fields ++ [:image]]]

    timestamps()
  end

  relationships do
    belongs_to :human_account, HumanAccount, allow_nil?: false, attribute_type: :integer
    belongs_to :stock_launch_draft_image, LaunchDraftImage, allow_nil?: true
  end

  identities do
    identity :one_stocks_draft_per_human, [:human_account_id]
  end

  code_interface do
    define :create_stocks_launch_draft,
      action: :create_for_owner,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_stocks_launch_draft,
      action: :mine_account_owned,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_stocks_launch_draft_by_id,
      action: :mine_by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_stocks_launch_draft_for_update,
      action: :mine_by_id_for_update,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :autosave_stocks_token_details,
      action: :autosave_token_details,
      functions: [:subject, :can, :can?, :action, :action!]

    define :choose_stocks_launch_chain,
      action: :choose_chain,
      args: [:chain],
      functions: [:subject, :can, :can?, :action, :action!]

    define :autosave_stocks_terms,
      action: :autosave_terms,
      functions: [:subject, :can, :can?, :action, :action!]

    define :attach_stocks_launch_draft_image,
      action: :attach_image,
      args: [:stock_launch_draft_image_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :stocks_launch_draft_naming_listed_launch,
      action: :naming_listed_launch,
      args: [:human_account_id, :name, :symbol],
      functions: [:subject]

    define :clear_stocks_launch_draft,
      action: :clear,
      default_options: [bulk_options: [strategy: :atomic, return_errors?: true]],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
