defmodule Regents.Autolaunch.ShareVideoRequest.Changes.DailyLimit do
  @moduledoc false
  use Ash.Resource.Change
  require Ash.Query
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.ShareVideoRequest
  alias Regents.Repo
  @daily 1000
  @impl true
  def change(changeset, _opts, _context), do: Ash.Changeset.before_action(changeset, &hold/1)

  defp hold(cs) do
    if is_nil(Ash.Changeset.get_attribute(cs, :human_account_id)), do: cs, else: held(cs)
  end

  defp held(cs) do
    <<key::signed-64, _::binary>> = :crypto.hash(:sha256, "share_video_requests:daily")
    Repo.query!("SELECT pg_advisory_xact_lock($1::bigint)", [key])

    made =
      ShareVideoRequest |> Ash.Query.for_read(:made_today, %{}, actor: %System{}) |> Ash.count!()

    qkey = Ash.Changeset.get_attribute(cs, :key)

    queued? =
      ShareVideoRequest
      |> Ash.Query.for_read(:queued, %{}, actor: %System{})
      |> Ash.Query.filter(key == ^qkey)
      |> Ash.exists?()

    if made < @daily or queued? do
      cs
    else
      Ash.Changeset.add_error(
        cs,
        Ash.Error.Invalid.Unavailable.exception(resource: ShareVideoRequest, reason: :daily_limit)
      )
    end
  end
end

defmodule Regents.Autolaunch.ShareVideoRequest.Render do
  @moduledoc false
  use Ash.Resource.Change
  @impl true
  def change(cs, opts, ctx),
    do: Application.fetch_env!(:regents, :autolaunch_share_video_renderer).change(cs, opts, ctx)
end

defmodule Regents.Autolaunch.ShareVideoRequest.Actions.Room do
  @moduledoc false
  use Ash.Resource.Actions.Implementation
  require Ash.Query
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.ShareVideoRequest

  @impl true
  def run(input, _opts, _ctx) do
    held =
      ShareVideoRequest |> Ash.Query.filter(not is_nil(mp4)) |> Ash.sum!(:size, actor: %System{})

    {:ok, (held || 0) < input.arguments.bytes}
  end
end

defmodule Regents.Autolaunch.ShareVideoRequest do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    extensions: [AshOban],
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.System

  oban do
    triggers do
      trigger :render do
        action :render
        where expr(state == :queued)
        queue(:autolaunch_share_videos)
        max_attempts(2)
        timeout :timer.minutes(5)
        on_error(:fail)
        on_error_fails_job?(true)
        lock_for_update?(false)
        scheduler_cron(false)
        worker_module_name(__MODULE__.Workers.Render)
      end

      trigger :forget do
        action :forget_video
        where expr(not is_nil(mp4) and inserted_at < ago(1, :day))
        queue(:autolaunch_default)
        scheduler_cron("41 * * * *")
        worker_module_name(__MODULE__.Workers.Forget)
        scheduler_module_name(__MODULE__.Schedulers.Forget)
      end
    end
  end

  postgres do
    table "share_video_requests"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:key, :inserted_at])
      index([:state, :inserted_at])
      index([:human_account_id, :inserted_at])
      index([:human_account_id, :auction_id, :kind, :inserted_at])
      index([:human_account_id, :subject, :kind, :inserted_at])
    end

    identity_wheres_to_sql(queued_key: "state = 'queued'")
  end

  actions do
    defaults [:read, :destroy]

    create :request do
      accept ~w(key kind auction_id subject human_account_id wallet)a
      upsert? true
      upsert_identity :queued_key
      upsert_fields []
      return_skipped_upsert? true
      upsert_condition expr(false)
      validate present(:auction_id), where: [attribute_in(:kind, [:token, :auction])]
      validate present(:subject), where: [attribute_in(:kind, [:covered_calls, :exposure])]
      change set_attribute(:state, :queued)
      change __MODULE__.Changes.DailyLimit
      change run_oban_trigger(:render)
    end

    read :latest do
      get? true
      argument :key, :string, allow_nil?: false
      filter expr(key == ^arg(:key))
      prepare build(sort: [inserted_at: :desc], limit: 1, load: [:stored?])
    end

    read :queued do
      filter expr(state == :queued)
      prepare build(sort: [inserted_at: :asc])
    end

    read :own do
      argument :human_account_id, :integer, allow_nil?: false
      argument :auction_id, :uuid, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:token, :auction]]
      argument :wallet, :string, allow_nil?: false

      filter expr(
               human_account_id == ^arg(:human_account_id) and auction_id == ^arg(:auction_id) and
                 kind == ^arg(:kind) and wallet == ^arg(:wallet) and inserted_at > ago(1, :day)
             )

      prepare build(sort: [inserted_at: :desc], limit: 5, load: [:stored?])
    end

    read :own_market do
      argument :human_account_id, :integer, allow_nil?: false
      argument :subject, :string, allow_nil?: false
      argument :wallet, :string, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:covered_calls, :exposure]]

      filter expr(
               human_account_id == ^arg(:human_account_id) and subject == ^arg(:subject) and
                 kind == ^arg(:kind) and wallet == ^arg(:wallet) and inserted_at > ago(1, :day)
             )

      prepare build(sort: [inserted_at: :desc], limit: 5, load: [:stored?])
    end

    read :made_today,
      filter:
        expr(not is_nil(human_account_id) and state != :failed and inserted_at > ago(24, :hour))

    action :room, :boolean do
      argument :bytes, :integer, allow_nil?: false
      run __MODULE__.Actions.Room
    end

    read :video do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare build(select: [:id, :state, :mp4, :saved])
    end

    update :hand_over do
      validate attribute_equals(:state, :ready)
      validate attribute_equals(:saved, false)
      change set_attribute(:mp4, nil)
    end

    update :forget_video do
      validate attribute_equals(:state, :ready)
      change set_attribute(:mp4, nil)
    end

    update :render, transaction?: false, require_atomic?: false, do: change(__MODULE__.Render)

    update :fail do
      validate attribute_equals(:state, :queued)
      change set_attribute(:state, :failed)
    end
  end

  policies do
    bypass [action(~w(read render fail forget_video)a), AshOban.Checks.AshObanInteraction],
      do: authorize_if(always())

    policy always(), do: authorize_if(actor_attribute_equals(:__struct__, System))
  end

  attributes do
    uuid_primary_key :id
    attribute :key, :string, allow_nil?: false

    attribute :kind, :atom,
      allow_nil?: false,
      constraints: [one_of: ~w(token auction covered_calls exposure)a]

    attribute :auction_id, :uuid
    attribute :subject, :string
    attribute :human_account_id, :integer
    attribute :wallet, :string
    attribute :mp4, :binary, select_by_default?: false
    attribute :saved, :boolean, allow_nil?: false, default: true
    attribute :state, :atom, allow_nil?: false, constraints: [one_of: ~w(queued ready failed)a]
    timestamps()
  end

  calculations do
    calculate :stored?, :boolean, expr(not is_nil(mp4))
    calculate :size, :integer, expr(fragment("octet_length(?)", mp4))
  end

  identities do
    identity :queued_key, [:key], where: expr(state == :queued)
  end

  code_interface do
    define :request_share_video,
      action: :request,
      functions: [:subject, :can, :can?, :action, :action!]

    define :latest_share_video_request,
      action: :latest,
      args: [:key],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :own_share_video_requests,
      action: :own,
      args: [:human_account_id, :auction_id, :kind, :wallet],
      functions: [:subject, :can, :can?, :action, :action!]

    define :own_market_share_video_requests,
      action: :own_market,
      args: [:human_account_id, :subject, :kind, :wallet],
      functions: [:subject, :can, :can?, :action, :action!]

    define :share_video_mp4,
      action: :video,
      args: [:id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :share_video_room,
      action: :room,
      args: [:bytes],
      functions: [:subject, :can, :can?, :action, :action!]

    define :hand_over_share_video,
      action: :hand_over,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
