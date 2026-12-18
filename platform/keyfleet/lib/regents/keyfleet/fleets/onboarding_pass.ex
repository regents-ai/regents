defmodule Regents.Keyfleet.Fleets.OnboardingPass.Issued do
  @moduledoc """
  Returned once when an owner issues a short-lived multi-use Personal Fleet
  Onboarding Pass (`kfp_...`). Only the SHA-256 hash is stored in Postgres.
  """
  @enforce_keys [:pass, :code]
  defstruct [:pass, :code]
end

defmodule Regents.Keyfleet.Fleets.OnboardingPass do
  @moduledoc """
  Short-lived, bounded, multi-use, 1-click revocable Onboarding Pass scoped to
  one owner's Personal Fleet (`keyfleet_app.fleet_onboarding_passes`).

  Lets a signed-in person hand ONE prompt + pass (`kfp_...`) to their main agent
  so it can cryptographically SIWA-pair all of their local, desktop, cloud, and
  messaging personal agents (1–100) via `POST /api/agents/v1/pair` (`regents pair`),
  Hosted MCP, or WebMCP without generating dozens of single-use codes by hand.

  Security invariants:
    * Only the SHA-256 hash (`pass_hash`) is stored; plaintext `kfp_...` is shown once.
    * Bounded lifetime (`default: 30 minutes`, max `60 minutes`) and bounded uses
      (`default: 25`, max `100`, matching `RegentAgents.PairedAgent`'s 100-agent cap).
    * 1-click revocable at any time (`revoked_at` stamped immediately).
    * Every agent paired through a pass still proves its own SIWA wallet key and
      creates a genuine `RegentAgents.PairedAgent` record.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Keyfleet.Fleets,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  alias Regents.Account.Actors.{Human, System}
  alias Regents.Keyfleet.Fleets.Fleet

  @default_ttl_seconds 1_800
  @max_ttl_seconds 3_600
  @default_max_uses 25
  @max_allowed_uses 100
  @max_active_per_fleet 3
  @code_prefix "kfp_"

  @doc "Prefix identifying a multi-use Keyfleet Onboarding Pass."
  def code_prefix, do: @code_prefix

  @doc "Default pass lifetime in seconds (30 minutes)."
  def default_ttl_seconds, do: @default_ttl_seconds

  @doc "Default bounded agent slots per onboarding pass."
  def default_max_uses, do: @default_max_uses

  @doc "Maximum allowed agent slots per onboarding pass."
  def max_allowed_uses, do: @max_allowed_uses

  @doc "Maximum concurrent active passes kept per Personal Fleet."
  def max_active_per_fleet, do: @max_active_per_fleet

  @doc "Returns true when `code` looks like a Keyfleet Onboarding Pass."
  def pass_code?(code) when is_binary(code),
    do: code |> String.trim() |> String.starts_with?(@code_prefix)

  def pass_code?(_other), do: false

  @doc "Computes the lowercase SHA-256 hex digest stored in `pass_hash`."
  def hash(code) when is_binary(code),
    do: :crypto.hash(:sha256, String.trim(code)) |> Base.encode16(case: :lower)

  @doc "Whether `pass` was automatically locked for viral/abuse traffic."
  def abuse_locked?(%__MODULE__{locked_at: %DateTime{}}), do: true
  def abuse_locked?(_other), do: false

  @doc "Lifecycle state of `pass`: `:active`, `:locked_abuse`, `:revoked`, `:exhausted`, or `:expired`."
  def status(%__MODULE__{locked_at: %DateTime{}}), do: :locked_abuse
  def status(%__MODULE__{revoked_at: %DateTime{}}), do: :revoked

  def status(%__MODULE__{uses_count: u, max_uses: m, expires_at: expires_at}) do
    cond do
      u >= m -> :exhausted
      DateTime.compare(expires_at, DateTime.utc_now()) != :gt -> :expired
      true -> :active
    end
  end

  def status(_other), do: :revoked

  @doc "Whether `pass` is currently active (not locked, not revoked, not expired, and has uses left)."
  def active?(%__MODULE__{} = pass), do: status(pass) == :active
  def active?(_other), do: false

  @doc "Remaining slots on `pass` (0 when revoked or expired)."
  def remaining_uses(%__MODULE__{} = pass) do
    if active?(pass), do: max(pass.max_uses - pass.uses_count, 0), else: 0
  end

  def remaining_uses(_other), do: 0

  postgres do
    table "fleet_onboarding_passes"
    schema("keyfleet_app")
    repo(Regents.Repo)

    references do
      reference(:fleet, on_delete: :delete)
    end

    check_constraints do
      check_constraint(:max_uses, "fleet_onboarding_passes_max_uses_bounds",
        check: "max_uses >= 1 AND max_uses <= 100"
      )

      check_constraint(:uses_count, "fleet_onboarding_passes_uses_bounds",
        check: "uses_count >= 0 AND uses_count <= max_uses"
      )
    end

    custom_indexes do
      index(["fleet_id", "issued_at"], name: "fleet_onboarding_passes_fleet_issued_index")
      index(["owner_human_account_id"], name: "fleet_onboarding_passes_owner_index")
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    prefix "keyfleet"
    broadcast_type :phoenix_broadcast

    publish :store, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
    publish :revoke, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
    publish :lock_abuse, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"

    publish :update_capacity, ["fleets", :owner_human_account_id],
      event: "personal_fleets_changed"

    publish :record_use, ["fleets", :owner_human_account_id], event: "personal_fleets_changed"
  end

  attributes do
    uuid_primary_key :id

    attribute :fleet_id, :string, allow_nil?: false, public?: true
    attribute :owner_human_account_id, :integer, allow_nil?: false, public?: true
    attribute :privy_user_id, :string, allow_nil?: false, sensitive?: true

    attribute :pass_hash, :string do
      allow_nil? false
      sensitive? true
      constraints min_length: 64, max_length: 64, match: ~r/\A[0-9a-f]{64}\z/
    end

    attribute :code_preview, :string do
      allow_nil? false
      public? true
      constraints min_length: 4, max_length: 16
    end

    attribute :max_uses, :integer do
      allow_nil? false
      default @default_max_uses
      public? true
      constraints min: 1, max: @max_allowed_uses
    end

    attribute :uses_count, :integer do
      allow_nil? false
      default 0
      public? true
      constraints min: 0
    end

    attribute :issued_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :expires_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :revoked_at, :utc_datetime_usec, public?: true
    attribute :locked_at, :utc_datetime_usec, public?: true

    attribute :lock_reason, :string do
      public? true
      constraints max_length: 64
    end

    attribute :last_used_at, :utc_datetime_usec, public?: true

    timestamps()
  end

  relationships do
    belongs_to :fleet, Fleet do
      source_attribute :fleet_id
      destination_attribute :id
      attribute_type :string
      allow_nil? false
    end
  end

  identities do
    identity :unique_pass_hash, [:pass_hash]
  end

  actions do
    defaults [:read]

    action :issue, :struct do
      constraints instance_of: Regents.Keyfleet.Fleets.OnboardingPass.Issued
      argument :fleet_id, :string, allow_nil?: false, constraints: [min_length: 3, max_length: 63]

      argument :max_uses, :integer,
        default: @default_max_uses,
        constraints: [min: 1, max: @max_allowed_uses]

      argument :ttl_seconds, :integer,
        default: @default_ttl_seconds,
        constraints: [min: 300, max: @max_ttl_seconds]

      run fn input, context ->
        issue_for_actor(input.arguments, context.actor)
      end
    end

    create :store do
      public? false

      accept [
        :fleet_id,
        :owner_human_account_id,
        :privy_user_id,
        :pass_hash,
        :code_preview,
        :max_uses,
        :issued_at,
        :expires_at
      ]
    end

    read :for_fleet do
      argument :fleet_id, :string, allow_nil?: false
      filter expr(fleet_id == ^arg(:fleet_id))
      prepare build(sort: [issued_at: :desc], limit: 20)
    end

    read :by_pass_hash do
      public? false
      get? true
      argument :pass_hash, :string, allow_nil?: false
      filter expr(pass_hash == ^arg(:pass_hash))
    end

    update :revoke do
      require_atomic? false

      change fn changeset, _context ->
        Ash.Changeset.force_change_attribute(changeset, :revoked_at, DateTime.utc_now())
      end
    end

    update :lock_abuse do
      public? false
      require_atomic? false
      accept [:lock_reason]

      change fn changeset, _context ->
        now = DateTime.utc_now()

        changeset
        |> Ash.Changeset.force_change_attribute(:locked_at, now)
        |> Ash.Changeset.force_change_attribute(:revoked_at, now)
      end
    end

    update :update_capacity do
      require_atomic? false
      accept [:max_uses]

      validate fn changeset, _context ->
        pass = changeset.data

        cond do
          not active?(pass) ->
            {:error, field: :max_uses, message: "only active passes can change capacity"}

          (pass.uses_count || 0) > 0 ->
            {:error,
             field: :max_uses, message: "cannot change capacity after agents have used this pass"}

          true ->
            :ok
        end
      end
    end

    update :record_use do
      public? false
      require_atomic? false
      accept [:last_used_at]

      change fn changeset, _context ->
        current = changeset.data.uses_count || 0
        now = Ash.Changeset.get_attribute(changeset, :last_used_at) || DateTime.utc_now()

        changeset
        |> Ash.Changeset.force_change_attribute(:uses_count, current + 1)
        |> Ash.Changeset.force_change_attribute(:last_used_at, now)
      end
    end
  end

  policies do
    bypass actor_attribute_equals(:role, :system) do
      authorize_if always()
    end

    policy action(:issue) do
      authorize_if actor_attribute_equals(:role, :human)
    end

    policy action([:read, :for_fleet, :revoke, :update_capacity]) do
      authorize_if expr(owner_human_account_id == ^actor(:human_account_id))
    end
  end

  code_interface do
    define :issue_onboarding_pass, action: :issue
    define :store_onboarding_pass, action: :store
    define :list_onboarding_passes, action: :for_fleet, args: [:fleet_id]
    define :get_onboarding_pass, action: :read, get_by: [:id], not_found_error?: false
    define :revoke_onboarding_pass, action: :revoke
    define :lock_onboarding_pass_abuse, action: :lock_abuse
    define :update_onboarding_pass_capacity, action: :update_capacity
    define :record_onboarding_pass_use, action: :record_use
  end

  defp issue_for_actor(
         %{fleet_id: fleet_id, max_uses: max_uses, ttl_seconds: ttl_seconds},
         %Human{human_account_id: owner_id} = actor
       )
       when is_integer(owner_id) do
    sys = %System{}

    with :ok <- Regents.Keyfleet.Onboarding.Guard.check_issue_budget(owner_id),
         {:ok, privy_user_id} when is_binary(privy_user_id) and privy_user_id != "" <-
           Human.privy_id(actor),
         {:ok, %Fleet{kind: :personal, owner_human_account_id: ^owner_id, archived_at: nil}} <-
           Regents.Keyfleet.Fleets.get_fleet(fleet_id, actor: actor),
         :ok <- enforce_active_pass_cap(fleet_id, sys),
         raw <- :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false),
         code <- @code_prefix <> raw,
         now <- DateTime.utc_now(),
         expires_at <- DateTime.add(now, ttl_seconds, :second),
         {:ok, pass, notifications} <-
           Regents.Keyfleet.Fleets.store_onboarding_pass(
             %{
               fleet_id: fleet_id,
               owner_human_account_id: owner_id,
               privy_user_id: privy_user_id,
               pass_hash: hash(code),
               code_preview: String.slice(code, 0, 10),
               max_uses: max_uses,
               issued_at: now,
               expires_at: expires_at
             },
             actor: sys,
             return_notifications?: true
           ) do
      if not Regents.Repo.in_transaction?(), do: Ash.Notifier.notify(notifications)
      {:ok, %__MODULE__.Issued{pass: pass, code: code}}
    else
      {:error, :issue_rate_limited, retry_after} ->
        {:error,
         "Too many onboarding passes created recently. Wait #{retry_after}s or use an active pass below."}

      :error ->
        {:error, "account record not found for fleet owner"}

      {:ok, _not_owned_or_archived} ->
        {:error, "personal fleet not found"}

      {:error, error} ->
        {:error, error}
    end
  end

  defp issue_for_actor(_args, _actor), do: {:error, "a signed-in fleet owner is required"}

  # Keep at most `@max_active_per_fleet` active passes per fleet (auto-revoking oldest excess).
  defp enforce_active_pass_cap(fleet_id, sys) do
    case Regents.Keyfleet.Fleets.list_onboarding_passes(fleet_id, actor: sys) do
      {:ok, existing} ->
        existing
        |> Enum.filter(&active?/1)
        |> Enum.drop(@max_active_per_fleet - 1)
        |> Enum.each(&revoke_excess_pass(&1, sys))

        :ok

      _other ->
        :ok
    end
  end

  defp revoke_excess_pass(stale, sys) do
    case Regents.Keyfleet.Fleets.revoke_onboarding_pass(stale,
           actor: sys,
           return_notifications?: true
         ) do
      {:ok, revoked, notes} ->
        Regents.Keyfleet.Onboarding.Guard.mark_terminal(revoked.pass_hash, :pass_revoked)
        if not Regents.Repo.in_transaction?(), do: Ash.Notifier.notify(notes)

      _ ->
        :ok
    end
  end
end
