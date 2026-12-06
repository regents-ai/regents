defmodule Regents.Autolaunch.AuctionReading do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionReading.{Market, Page}
  @page_bytes 131_072
  @refresh_fields ~w(read_block block_hash read_at degraded market page)a

  postgres do
    table "auction_readings"
    schema("autolaunch_app")
    repo(Regents.Repo)
    references(do: reference(:auction, on_delete: :delete))
  end

  actions do
    defaults [:read]

    create :record do
      accept [:auction_id | @refresh_fields]
      validate {__MODULE__.PageSize, bytes: @page_bytes}
    end

    update :refresh do
      require_atomic? false
      accept @refresh_fields
      change increment(:version)
      validate {__MODULE__.PageSize, bytes: @page_bytes}
    end

    update :degrade do
      require_atomic? false
      accept []
      change set_attribute(:degraded, true)
      change increment(:version)
    end
  end

  policies do
    policy action(:read), do: authorize_if(always())

    policy action(~w(record refresh degrade)a),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "public"
    broadcast_type :broadcast
    publish :record, ["auction_market", :auction_id], returns: :map, transform: &market(&1.data)
    publish :refresh, ["auction_market", :auction_id], returns: :map, transform: &market(&1.data)
    publish :degrade, ["auction_market", :auction_id], returns: :map, transform: &market(&1.data)

    publish :record, ["auction_page", :auction_id],
      returns: :map,
      transform: &page(&1.data),
      filter: &(&1.data.page != nil)

    publish :refresh, ["auction_page", :auction_id],
      returns: :map,
      transform: &page(&1.data),
      filter: &Ash.Changeset.changing_attribute?(&1.changeset, :page)
  end

  def market_topic(auction_id), do: "public:auction_market:#{auction_id}"
  def page_topic(auction_id), do: "public:auction_page:#{auction_id}"

  def market(r),
    do: Map.take(r, ~w(auction_id version read_at read_block degraded market)a)

  def page(r), do: Map.take(r, ~w(auction_id version page)a)

  attributes do
    attribute :read_block, :integer, allow_nil?: false, public?: true
    attribute :block_hash, :string, allow_nil?: false, public?: true
    attribute :read_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :degraded, :boolean, allow_nil?: false, default: false, public?: true
    attribute :version, :integer, allow_nil?: false, default: 1, public?: true
    attribute :market, Market, allow_nil?: false, public?: true
    attribute :page, Page, public?: true
  end

  relationships do
    belongs_to :auction, Regents.Autolaunch.Auction,
      primary_key?: true,
      allow_nil?: false,
      attribute_writable?: true,
      public?: true
  end

  defmodule PageSize do
    @moduledoc false
    use Ash.Resource.Validation
    @impl true
    def validate(cs, opts, _ctx) do
      case Ash.Changeset.get_attribute(cs, :page) do
        nil ->
          :ok

        page ->
          if :erlang.external_size(page) <= opts[:bytes],
            do: :ok,
            else: {:error, field: :page, message: "is larger than a reading holds"}
      end
    end
  end

  code_interface do
    define :get_auction_reading,
      action: :read,
      get_by: [:auction_id],
      get?: true,
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_auction_reading,
      action: :record,
      functions: [:subject, :can, :can?, :action, :action!]

    define :refresh_auction_reading,
      action: :refresh,
      functions: [:subject, :can, :can?, :action, :action!]

    define :degrade_auction_reading,
      action: :degrade,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
