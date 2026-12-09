defmodule Regents.Cloak.LinkedDevice do
  @moduledoc """
  AshPostgres resource representing a Cloak Desktop or linked client device
  authorized for a signed-in human's account.

  Stores only the SHA-256 hash of the bearer `deviceSessionToken` (never raw
  secrets), enforces strict `https://*.ts.net` validation on `tailscale_origin`,
  and tracks desktop keyboard presence for mobile push suppression.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.Human
  alias Regents.Cloak.Changes.{NormalizeTailscaleOrigin, UpdateDevicePresence}
  alias Regents.Cloak.{Crypto, TailscaleOrigin}
  alias Regents.Cloak.Validations.DeviceNotRevoked

  @platforms ["macos", "windows", "linux", "web", "ios", "android"]
  @desktop_platforms ["macos", "windows", "linux"]
  @keyboard_active_window_seconds 45

  postgres do
    table "cloak_linked_devices"
    repo(Regents.Repo)

    custom_indexes do
      index([:human_account_id, :revoked_at])
      index([:privy_user_id])
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :device_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 8, max_length: 64
    end

    attribute :human_account_id, :integer do
      allow_nil? false
      public? true
    end

    attribute :privy_user_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 160
    end

    attribute :platform, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 32
    end

    attribute :label, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :device_signing_pub_key_b64_url, :string do
      allow_nil? true
      public? true
      constraints max_length: 128
    end

    attribute :device_box_pub_key_b64_url, :string do
      allow_nil? true
      public? true
      constraints max_length: 128
    end

    attribute :tailscale_origin, :string do
      allow_nil? true
      public? true
      constraints max_length: 264
    end

    attribute :fingerprint, :string do
      allow_nil? true
      public? true
      constraints max_length: 128
    end

    attribute :session_token_hash, :string do
      allow_nil? false
      sensitive? true
      public? false
      constraints min_length: 16, max_length: 128
    end

    attribute :session_expires_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :revoked_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    attribute :last_seen_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :active_at_keyboard_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    attribute :primary_smart_account, :string do
      allow_nil? true
      public? true
      constraints max_length: 64
    end

    timestamps()
  end

  identities do
    identity :unique_device_id, [:device_id]
    identity :unique_session_token_hash, [:session_token_hash]
  end

  actions do
    read :read do
      primary? true
    end

    create :register do
      accept [
        :privy_user_id,
        :platform,
        :label,
        :device_signing_pub_key_b64_url,
        :device_box_pub_key_b64_url,
        :tailscale_origin,
        :fingerprint,
        :session_token_hash,
        :session_expires_at,
        :primary_smart_account
      ]

      validate one_of(:platform, @platforms)
      validate TailscaleOrigin
      change NormalizeTailscaleOrigin

      change fn
        changeset, %{actor: %Human{human_account_id: account_id}} ->
          now = DateTime.utc_now()

          changeset
          |> Ash.Changeset.force_change_attribute(:device_id, Crypto.generate_device_id())
          |> Ash.Changeset.force_change_attribute(:human_account_id, account_id)
          |> Ash.Changeset.force_change_attribute(:last_seen_at, now)

        changeset, _context ->
          changeset
      end
    end

    read :by_token_hash do
      get? true
      argument :session_token_hash, :string, allow_nil?: false

      filter expr(
               session_token_hash == ^arg(:session_token_hash) and
                 is_nil(revoked_at) and
                 session_expires_at > now()
             )
    end

    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    read :by_device_id do
      get? true
      argument :device_id, :string, allow_nil?: false
      filter expr(device_id == ^arg(:device_id) and is_nil(revoked_at))
    end

    read :list_for_human do
      filter expr(human_account_id == ^actor(:human_account_id) and is_nil(revoked_at))
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end

    update :activate_session do
      accept []

      argument :session_token_hash, :string, allow_nil?: false
      argument :session_expires_at, :utc_datetime_usec, allow_nil?: false

      validate DeviceNotRevoked

      change set_attribute(:session_token_hash, arg(:session_token_hash))
      change set_attribute(:session_expires_at, arg(:session_expires_at))
      change set_attribute(:last_seen_at, &DateTime.utc_now/0)
    end

    update :update_presence do
      accept [:tailscale_origin, :fingerprint]
      argument :active_at_keyboard, :boolean, allow_nil?: false

      validate DeviceNotRevoked
      validate one_of(:platform, @platforms)
      validate TailscaleOrigin

      change NormalizeTailscaleOrigin
      change UpdateDevicePresence
    end

    update :revoke do
      accept []
      change set_attribute(:revoked_at, &DateTime.utc_now/0)
    end
  end

  policies do
    policy action(:register) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:by_token_hash, :activate_session]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    policy action([:read, :by_id]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action([:by_device_id, :list_for_human, :update_presence, :revoke]) do
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  code_interface do
    define :register_linked_device, action: :register

    define :get_linked_device_by_token_hash,
      action: :by_token_hash,
      args: [:session_token_hash],
      not_found_error?: false

    define :get_linked_device_by_id,
      action: :by_id,
      args: [:id],
      not_found_error?: false

    define :get_linked_device_by_device_id,
      action: :by_device_id,
      args: [:device_id],
      not_found_error?: false

    define :list_linked_devices_for_human, action: :list_for_human

    define :activate_linked_device_session,
      action: :activate_session,
      args: [:session_token_hash, :session_expires_at]

    define :update_linked_device_presence,
      action: :update_presence,
      args: [:active_at_keyboard]

    define :revoke_linked_device, action: :revoke
  end

  @doc "Platforms considered Cloak Desktop machines."
  @spec desktop_platforms() :: [String.t()]
  def desktop_platforms, do: @desktop_platforms

  @doc "Returns true when `device` reported keyboard activity within the last 45 seconds."
  @spec active_at_keyboard?(t(), DateTime.t()) :: boolean()
  def active_at_keyboard?(device, now \\ DateTime.utc_now())

  def active_at_keyboard?(
        %__MODULE__{revoked_at: nil, active_at_keyboard_at: %DateTime{} = at},
        now
      ) do
    cutoff = DateTime.add(now, -@keyboard_active_window_seconds, :second)
    DateTime.compare(at, cutoff) in [:gt, :eq]
  end

  def active_at_keyboard?(_device, _now), do: false

  @doc "Returns true when any active desktop device was active at the keyboard in the last 45s."
  @spec desktop_active_at_keyboard?([t()], DateTime.t()) :: boolean()
  def desktop_active_at_keyboard?(devices, now \\ DateTime.utc_now()) when is_list(devices) do
    Enum.any?(devices, fn device ->
      device.platform in @desktop_platforms and active_at_keyboard?(device, now)
    end)
  end

  @doc "Serializes a linked device for `/account/summary` and `/directory`."
  @spec present_summary(t(), DateTime.t()) :: map()
  def present_summary(%__MODULE__{} = device, now \\ DateTime.utc_now()) do
    %{
      deviceId: device.device_id,
      platform: device.platform,
      label: device.label,
      boxPubKeyB64Url: device.device_box_pub_key_b64_url,
      tailscaleOrigin: device.tailscale_origin,
      fingerprint: device.fingerprint,
      lastSeenAtUnix: DateTime.to_unix(device.last_seen_at),
      activeAtKeyboard: active_at_keyboard?(device, now)
    }
  end

  @doc "Serializes a linked device into the unified mobile account `pairedDevices` entry."
  @spec present_mobile_paired(t(), DateTime.t()) :: map()
  def present_mobile_paired(%__MODULE__{} = device, now \\ DateTime.utc_now()) do
    %{
      id: device.device_id,
      deviceId: device.device_id,
      name: device.label,
      label: device.label,
      kind: mobile_device_kind(device.platform),
      platform: device.platform,
      tailscaleOrigin: device.tailscale_origin,
      fingerprint: device.fingerprint,
      activeAtKeyboard: active_at_keyboard?(device, now),
      lastSeenAt: DateTime.to_iso8601(device.last_seen_at),
      pairedAt: DateTime.to_iso8601(device.inserted_at)
    }
  end

  defp mobile_device_kind(platform) when platform in @desktop_platforms, do: "cloak_mac"
  defp mobile_device_kind(platform) when platform in ["ios", "android"], do: "iphone"
  defp mobile_device_kind(_platform), do: "web"
end
