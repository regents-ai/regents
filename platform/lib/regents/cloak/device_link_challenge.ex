defmodule Regents.Cloak.DeviceLinkChallenge do
  @moduledoc """
  AshPostgres resource for PKCE S256 + Ed25519 Cloak device-link challenges.

  All state transitions (`:approve`, `:deny`, `:consume`) enforce single-use and
  expiry (`expires_at > now()`) atomically in SQL without background expiry sweeps.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Cloak.Changes.{MaybeSetDeviceLabel, NormalizeTailscaleOrigin}
  alias Regents.Cloak.{Crypto, TailscaleOrigin}
  alias Regents.Cloak.Validations.{NotExpired, StatusEquals}

  @targets ["cloak_desktop", "regents_web"]
  @platforms ["macos", "windows", "linux", "web", "ios", "android"]
  @default_ttl_seconds 300

  postgres do
    table "cloak_device_link_challenges"
    repo(Regents.Repo)

    custom_indexes do
      index([:approved_by_human_account_id])
      index([:expires_at])
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :link_id, :string do
      allow_nil? false
      public? true
      constraints min_length: 8, max_length: 128
    end

    attribute :short_code, :string do
      allow_nil? false
      public? true
      constraints min_length: 4, max_length: 32
    end

    attribute :target, :string do
      allow_nil? false
      default "cloak_desktop"
      public? true
      constraints min_length: 1, max_length: 32
    end

    attribute :origin, :string do
      allow_nil? false
      default "https://regents.sh"
      public? true
      constraints min_length: 1, max_length: 256
    end

    attribute :device_label, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :platform, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 32
    end

    attribute :cloak_version, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 64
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

    attribute :pkce_challenge_s256, :string do
      allow_nil? false
      public? true
      constraints min_length: 43, max_length: 43
    end

    attribute :requested_scopes, {:array, :string} do
      allow_nil? false
      default []
      public? true
      constraints max_length: 16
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

    attribute :status, :string do
      allow_nil? false
      default "pending"
      public? true
      constraints min_length: 1, max_length: 32
    end

    attribute :expires_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :approved_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    attribute :consumed_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    attribute :approved_by_human_account_id, :integer do
      allow_nil? true
      public? true
    end

    attribute :linked_device_id, :uuid do
      allow_nil? true
      public? true
    end

    timestamps()
  end

  identities do
    identity :unique_link_id, [:link_id]
    identity :unique_short_code, [:short_code]
  end

  actions do
    read :read do
      primary? true
    end

    create :start do
      accept [
        :target,
        :origin,
        :device_label,
        :platform,
        :cloak_version,
        :device_signing_pub_key_b64_url,
        :device_box_pub_key_b64_url,
        :pkce_challenge_s256,
        :requested_scopes,
        :tailscale_origin,
        :fingerprint
      ]

      argument :ttl_seconds, :integer,
        allow_nil?: false,
        default: @default_ttl_seconds,
        constraints: [min: 30, max: 600]

      argument :expires_at_override, :utc_datetime_usec, allow_nil?: true

      validate one_of(:target, @targets)
      validate one_of(:platform, @platforms)
      validate TailscaleOrigin
      validate &validate_start_crypto/2
      validate &validate_origin/2
      validate &validate_scopes/2

      change NormalizeTailscaleOrigin

      change fn changeset, _context ->
        now = DateTime.utc_now()
        ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds)

        expires_at =
          Ash.Changeset.get_argument(changeset, :expires_at_override) ||
            DateTime.add(now, ttl, :second)

        changeset
        |> Ash.Changeset.force_change_attribute(:link_id, Crypto.generate_link_id())
        |> Ash.Changeset.force_change_attribute(:short_code, Crypto.generate_short_code())
        |> Ash.Changeset.force_change_attribute(:status, "pending")
        |> Ash.Changeset.force_change_attribute(:expires_at, expires_at)
      end
    end

    read :get_by_link_id do
      get? true
      argument :link_id, :string, allow_nil?: false
      filter expr(link_id == ^arg(:link_id))
    end

    read :get_by_short_code do
      get? true
      argument :short_code, :string, allow_nil?: false

      prepare fn query, _context ->
        normalized = query.arguments.short_code |> String.trim() |> String.upcase()
        Ash.Query.set_argument(query, :short_code, normalized)
      end

      filter expr(short_code == ^arg(:short_code))
    end

    update :approve do
      accept []

      argument :linked_device_id, :uuid, allow_nil?: false

      argument :device_label, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 120]

      validate {StatusEquals, expected: "pending", message: "challenge_already_used"}
      validate {NotExpired, allow_nil?: false, message: "challenge_expired"}

      change set_attribute(:status, "approved")
      change set_attribute(:approved_at, &DateTime.utc_now/0)
      change set_attribute(:approved_by_human_account_id, actor(:human_account_id))
      change set_attribute(:linked_device_id, arg(:linked_device_id))
      change MaybeSetDeviceLabel
    end

    update :deny do
      accept []

      validate {StatusEquals, expected: "pending", message: "challenge_already_used"}
      validate {NotExpired, allow_nil?: false, message: "challenge_expired"}

      change set_attribute(:status, "denied")
      change set_attribute(:approved_by_human_account_id, actor(:human_account_id))
    end

    update :consume do
      accept []

      validate {StatusEquals, expected: "approved", message: "challenge_not_approved"}
      validate {NotExpired, allow_nil?: false, message: "challenge_expired"}

      change set_attribute(:status, "consumed")
      change set_attribute(:consumed_at, &DateTime.utc_now/0)
    end
  end

  policies do
    policy action([:start, :consume]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    policy action([:read, :get_by_link_id, :get_by_short_code]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)

      authorize_if expr(
                     status == "pending" or
                       approved_by_human_account_id == ^actor(:human_account_id)
                   )
    end

    policy action([:approve, :deny]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end
  end

  code_interface do
    define :start_device_link_challenge, action: :start

    define :get_device_link_by_link_id,
      action: :get_by_link_id,
      args: [:link_id],
      not_found_error?: false

    define :get_device_link_by_short_code,
      action: :get_by_short_code,
      args: [:short_code],
      not_found_error?: false

    define :approve_device_link_challenge,
      action: :approve,
      args: [:linked_device_id]

    define :deny_device_link_challenge, action: :deny
    define :consume_device_link_challenge, action: :consume
  end

  @doc "Computes the effective public status, reporting `\"expired\"` once `expires_at` passes."
  @spec effective_status(t(), DateTime.t()) :: String.t()
  def effective_status(
        %__MODULE__{status: status, expires_at: expires_at},
        now \\ DateTime.utc_now()
      ) do
    if status in ["pending", "approved"] and DateTime.compare(expires_at, now) != :gt do
      "expired"
    else
      status
    end
  end

  @doc "Serializes a challenge into the canonical JSON API payload."
  @spec present(t(), DateTime.t()) :: map()
  def present(%__MODULE__{} = challenge, now \\ DateTime.utc_now()) do
    %{
      challengeId: challenge.link_id,
      linkId: challenge.link_id,
      shortCode: challenge.short_code,
      target: challenge.target,
      origin: challenge.origin,
      deviceLabel: challenge.device_label,
      deviceName: challenge.device_label,
      platform: challenge.platform,
      tailscaleOrigin: challenge.tailscale_origin,
      requestedScopes: challenge.requested_scopes,
      status: effective_status(challenge, now),
      expiresAt: DateTime.to_iso8601(challenge.expires_at),
      expiresAtUnix: DateTime.to_unix(challenge.expires_at),
      approvedAt:
        if(challenge.approved_at, do: DateTime.to_iso8601(challenge.approved_at), else: nil)
    }
  end

  defp validate_start_crypto(changeset, _context) do
    target = Ash.Changeset.get_attribute(changeset, :target)
    pkce = Ash.Changeset.get_attribute(changeset, :pkce_challenge_s256)
    signing_pub = Ash.Changeset.get_attribute(changeset, :device_signing_pub_key_b64_url)
    box_pub = Ash.Changeset.get_attribute(changeset, :device_box_pub_key_b64_url)

    with :ok <- validate_pkce(pkce),
         :ok <- validate_pub_key(target, signing_pub, :device_signing_pub_key_b64_url, "Ed25519") do
      validate_pub_key(target, box_pub, :device_box_pub_key_b64_url, "X25519")
    end
  end

  defp validate_pkce(pkce) do
    if Crypto.valid_pkce_challenge?(pkce) do
      :ok
    else
      {:error, field: :pkce_challenge_s256, message: "must be a 43-char base64url S256 digest"}
    end
  end

  defp validate_pub_key("cloak_desktop", key, field, alg) do
    if Crypto.valid_b64_url_bytes?(key, 32) do
      :ok
    else
      {:error,
       field: field, message: "must be a 32-byte base64url #{alg} public key for cloak_desktop"}
    end
  end

  defp validate_pub_key(_target, nil, _field, _alg), do: :ok

  defp validate_pub_key(_target, key, field, _alg) do
    if Crypto.valid_b64_url_bytes?(key, 32) do
      :ok
    else
      {:error, field: field, message: "must be a 32-byte base64url public key"}
    end
  end

  defp validate_origin(changeset, _context) do
    origin = Ash.Changeset.get_attribute(changeset, :origin)

    case URI.parse(to_string(origin)) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        :ok

      _ ->
        {:error, field: :origin, message: "must be a valid http or https URL"}
    end
  end

  defp validate_scopes(changeset, _context) do
    scopes = Ash.Changeset.get_attribute(changeset, :requested_scopes) || []

    if Enum.all?(scopes, &(is_binary(&1) and byte_size(&1) in 1..64)) do
      :ok
    else
      {:error, field: :requested_scopes, message: "must contain non-empty scope strings"}
    end
  end
end
