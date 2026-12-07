defmodule Regents.Account.Accounts.MobileQrChallenge do
  @moduledoc """
  ETS-backed Ash resource for iPhone Face ID hardware-passkey QR device-link
  challenges (`regents_web` and `cloak_mac`).

  Security invariants:
  - Strictly owner-bound to `human_account_id` derived from the verified
    `Regents.Account.Actors.Human` actor (never client-supplied).
  - Strictly fail-closed Ash policies: only the owning `Human` can issue, read,
    or confirm a challenge; agents, connected apps, anonymous callers, and other
    humans are forbidden.
  - Strictly single-use: confirming a non-pending challenge fails with
    `:already_used`.
  - Strictly expiring: confirming after `expires_at` fails with `:expired`.
  - Biometric gate: approving requires `biometric_verified: true`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Account.Accounts,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.Human

  @targets [:regents_web, :cloak_mac]
  @statuses [:pending, :approved, :denied, :expired]
  @decisions [:approve, :deny]
  @default_ttl_seconds 300

  ets do
    table :regents_mobile_qr_challenges
    private? false
  end

  attributes do
    attribute :challenge_id, :string do
      primary_key? true
      allow_nil? false
      public? true
      constraints min_length: 6, max_length: 128
    end

    attribute :human_account_id, :integer do
      allow_nil? false
      public? false
    end

    attribute :target, :atom do
      allow_nil? false
      public? true
      constraints one_of: @targets
    end

    attribute :origin, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 256
    end

    attribute :device_name, :string do
      allow_nil? true
      public? true
      constraints max_length: 80
    end

    attribute :location_hint, :string do
      allow_nil? true
      public? true
      constraints max_length: 120
    end

    attribute :status, :atom do
      allow_nil? false
      default :pending
      public? true
      constraints one_of: @statuses
    end

    attribute :biometric_verified, :boolean do
      allow_nil? false
      default false
      public? true
    end

    attribute :expires_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :approved_at, :utc_datetime_usec do
      allow_nil? true
      public? true
    end

    attribute :created_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end
  end

  actions do
    create :issue do
      accept [:device_name, :location_hint]

      argument :target, :atom, allow_nil?: false, constraints: [one_of: @targets]
      argument :origin, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 256]

      argument :ttl_seconds, :integer,
        allow_nil?: false,
        default: @default_ttl_seconds,
        constraints: [min: 30, max: 600]

      validate fn changeset, _context ->
        origin = Ash.Changeset.get_argument(changeset, :origin)

        case URI.parse(to_string(origin)) do
          %URI{scheme: scheme, host: host}
          when scheme in ["http", "https"] and is_binary(host) and host != "" ->
            :ok

          _ ->
            {:error, field: :origin, message: "must be a valid http or https URL"}
        end
      end

      change fn
        changeset, %{actor: %Human{human_account_id: account_id}} ->
          now = DateTime.utc_now()
          ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds)
          challenge_id = "qr_" <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)

          changeset
          |> Ash.Changeset.force_change_attribute(:challenge_id, challenge_id)
          |> Ash.Changeset.force_change_attribute(:human_account_id, account_id)
          |> Ash.Changeset.force_change_attribute(
            :target,
            Ash.Changeset.get_argument(changeset, :target)
          )
          |> Ash.Changeset.force_change_attribute(
            :origin,
            String.trim(Ash.Changeset.get_argument(changeset, :origin))
          )
          |> Ash.Changeset.force_change_attribute(:status, :pending)
          |> Ash.Changeset.force_change_attribute(:biometric_verified, false)
          |> Ash.Changeset.force_change_attribute(:created_at, now)
          |> Ash.Changeset.force_change_attribute(:expires_at, DateTime.add(now, ttl, :second))

        changeset, _context ->
          changeset
      end
    end

    read :by_id do
      get? true
      argument :challenge_id, :string, allow_nil?: false
      filter expr(challenge_id == ^arg(:challenge_id))
    end

    update :confirm do
      accept []
      require_atomic? false

      argument :decision, :atom, allow_nil?: false, constraints: [one_of: @decisions]
      argument :biometric_verified, :boolean, allow_nil?: false

      argument :device_name, :string,
        allow_nil?: true,
        constraints: [min_length: 1, max_length: 80]

      validate fn changeset, _context ->
        decision = Ash.Changeset.get_argument(changeset, :decision)
        biometric = Ash.Changeset.get_argument(changeset, :biometric_verified)
        current = changeset.data

        cond do
          decision == :approve and biometric != true ->
            {:error, field: :biometric_verified, message: "biometric_verification_required"}

          current.status != :pending ->
            {:error, field: :status, message: "challenge_already_used"}

          DateTime.compare(current.expires_at, DateTime.utc_now()) != :gt ->
            {:error, field: :expires_at, message: "challenge_expired"}

          true ->
            :ok
        end
      end

      change fn changeset, _context ->
        decision = Ash.Changeset.get_argument(changeset, :decision)
        biometric = Ash.Changeset.get_argument(changeset, :biometric_verified)
        device_name = Ash.Changeset.get_argument(changeset, :device_name)
        now = DateTime.utc_now()

        next_status = if decision == :approve, do: :approved, else: :denied
        approved_at = if decision == :approve, do: now, else: nil

        changeset =
          changeset
          |> Ash.Changeset.force_change_attribute(:status, next_status)
          |> Ash.Changeset.force_change_attribute(:biometric_verified, biometric)
          |> Ash.Changeset.force_change_attribute(:approved_at, approved_at)

        if is_binary(device_name) and String.trim(device_name) != "" do
          Ash.Changeset.force_change_attribute(changeset, :device_name, String.trim(device_name))
        else
          changeset
        end
      end
    end
  end

  policies do
    policy action(:issue) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:by_id, :confirm]) do
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  code_interface do
    define :issue_mobile_qr_challenge, action: :issue, args: [:target, :origin]

    define :get_mobile_qr_challenge,
      action: :by_id,
      args: [:challenge_id],
      not_found_error?: false

    define :confirm_mobile_qr_challenge, action: :confirm, args: [:decision, :biometric_verified]
  end

  @doc """
  Serializes a challenge into the canonical mobile JSON contract, computing
  `"expired"` if `expires_at` has passed while still pending.
  """
  @spec present(t(), DateTime.t()) :: map()
  def present(%__MODULE__{} = challenge, now \\ DateTime.utc_now()) do
    effective_status =
      if challenge.status == :pending and DateTime.compare(challenge.expires_at, now) != :gt do
        "expired"
      else
        Atom.to_string(challenge.status)
      end

    %{
      challengeId: challenge.challenge_id,
      target: Atom.to_string(challenge.target),
      origin: challenge.origin,
      deviceName: challenge.device_name,
      locationHint: challenge.location_hint,
      expiresAt: DateTime.to_iso8601(challenge.expires_at),
      status: effective_status,
      approvedAt:
        if(challenge.approved_at, do: DateTime.to_iso8601(challenge.approved_at), else: nil)
    }
  end
end
