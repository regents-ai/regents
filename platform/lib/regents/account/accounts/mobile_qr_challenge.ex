defmodule Regents.Account.Accounts.MobileQrChallenge do
  @moduledoc """
  ETS-backed Ash resource for iPhone & Android biometric QR sign-in and
  device-link challenges (`regents_web` and `cloak_mac`).

  Two challenge modes are supported:
  - `:device_link` — owner-bound to `human_account_id` at creation time. Only
    the owning `Human` can read or confirm it.
  - `:web_sign_in` — issued for an anonymous desktop browser signing into
    `regents.sh/account` via the Regents mobile app. Bound to a secret
    browser-only `claim_digest` (never embedded in the QR code) so only the
    requesting browser can poll and complete the session once an authenticated
    mobile `Human` confirms with biometrics (`biometric_verified: true`).

  Security invariants:
  - Fail-closed Ash policies: agents, connected apps, and anonymous callers can
    never read or confirm challenges.
  - Strict single-use confirmation (`:already_used`) and single-use session
    claim (`:already_claimed`).
  - Strict expiry (`:expired`) with automatic ETS pruning of stale challenges.
  - Biometric gate: approving always requires `biometric_verified: true`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Account.Accounts,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.Actors.{Human, System}

  @targets [:regents_web, :cloak_mac]
  @modes [:device_link, :web_sign_in]
  @statuses [:pending, :approved, :denied, :expired]
  @decisions [:approve, :deny]
  @default_ttl_seconds 300
  @prune_grace_seconds 900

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
      allow_nil? true
      public? false
    end

    attribute :approved_human_account_id, :integer do
      allow_nil? true
      public? false
    end

    attribute :mode, :atom do
      allow_nil? false
      default :device_link
      public? true
      constraints one_of: @modes
    end

    attribute :claim_digest, :binary do
      allow_nil? true
      public? false
      sensitive? true
    end

    attribute :claimed_at, :utc_datetime_usec do
      allow_nil? true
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
        validate_origin(Ash.Changeset.get_argument(changeset, :origin))
      end

      change fn
        changeset, %{actor: %Human{human_account_id: account_id}} ->
          prune_stale_entries()
          now = DateTime.utc_now()
          ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds)

          changeset
          |> Ash.Changeset.force_change_attribute(:challenge_id, generate_challenge_id())
          |> Ash.Changeset.force_change_attribute(:human_account_id, account_id)
          |> Ash.Changeset.force_change_attribute(:mode, :device_link)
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

    create :issue_web_login do
      accept [:device_name, :location_hint]

      argument :origin, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 256]
      argument :claim_digest, :binary, allow_nil?: false
      argument :human_account_id, :integer, allow_nil?: true

      argument :ttl_seconds, :integer,
        allow_nil?: false,
        default: @default_ttl_seconds,
        constraints: [min: 30, max: 600]

      validate fn changeset, _context ->
        with :ok <- validate_origin(Ash.Changeset.get_argument(changeset, :origin)),
             digest when is_binary(digest) and byte_size(digest) == 32 <-
               Ash.Changeset.get_argument(changeset, :claim_digest) do
          :ok
        else
          {:error, _} = err -> err
          _ -> {:error, field: :claim_digest, message: "must be a 32-byte digest"}
        end
      end

      change fn
        changeset, %{actor: %System{}} ->
          prune_stale_entries()
          now = DateTime.utc_now()
          ttl = Ash.Changeset.get_argument(changeset, :ttl_seconds)
          account_id = Ash.Changeset.get_argument(changeset, :human_account_id)
          mode = if is_integer(account_id), do: :device_link, else: :web_sign_in

          changeset
          |> Ash.Changeset.force_change_attribute(:challenge_id, generate_challenge_id())
          |> Ash.Changeset.force_change_attribute(:human_account_id, account_id)
          |> Ash.Changeset.force_change_attribute(:mode, mode)
          |> Ash.Changeset.force_change_attribute(
            :claim_digest,
            Ash.Changeset.get_argument(changeset, :claim_digest)
          )
          |> Ash.Changeset.force_change_attribute(:target, :regents_web)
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

    read :by_id_for_system do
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

      change fn changeset, context ->
        decision = Ash.Changeset.get_argument(changeset, :decision)
        biometric = Ash.Changeset.get_argument(changeset, :biometric_verified)
        device_name = Ash.Changeset.get_argument(changeset, :device_name)
        now = DateTime.utc_now()

        actor_id =
          case context.actor do
            %Human{human_account_id: id} -> id
            _ -> nil
          end

        next_status = if decision == :approve, do: :approved, else: :denied
        approved_at = if decision == :approve, do: now, else: nil

        changeset =
          changeset
          |> Ash.Changeset.force_change_attribute(:status, next_status)
          |> Ash.Changeset.force_change_attribute(:biometric_verified, biometric)
          |> Ash.Changeset.force_change_attribute(:approved_at, approved_at)
          |> maybe_bind_actor(actor_id)

        if is_binary(device_name) and String.trim(device_name) != "" do
          Ash.Changeset.force_change_attribute(changeset, :device_name, String.trim(device_name))
        else
          changeset
        end
      end
    end

    update :claim do
      accept []
      require_atomic? false

      validate fn changeset, _context ->
        current = changeset.data

        cond do
          not is_nil(current.claimed_at) ->
            {:error, field: :claimed_at, message: "challenge_already_claimed"}

          current.status != :approved ->
            {:error, field: :status, message: "challenge_not_approved"}

          current.biometric_verified != true ->
            {:error, field: :biometric_verified, message: "biometric_verification_required"}

          is_nil(current.approved_human_account_id) ->
            {:error, field: :approved_human_account_id, message: "challenge_not_approved"}

          DateTime.compare(current.expires_at, DateTime.utc_now()) != :gt ->
            {:error, field: :expires_at, message: "challenge_expired"}

          true ->
            :ok
        end
      end

      change fn changeset, _context ->
        Ash.Changeset.force_change_attribute(changeset, :claimed_at, DateTime.utc_now())
      end
    end
  end

  policies do
    policy action(:issue) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:issue_web_login, :by_id_for_system, :claim]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end

    policy action([:by_id, :confirm]) do
      forbid_unless actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)

      authorize_if expr(
                     human_account_id == ^actor(:human_account_id) or
                       approved_human_account_id == ^actor(:human_account_id) or
                       (is_nil(human_account_id) and mode == :web_sign_in and status == :pending)
                   )
    end
  end

  code_interface do
    define :issue_mobile_qr_challenge, action: :issue, args: [:target, :origin]

    define :issue_web_mobile_qr_challenge,
      action: :issue_web_login,
      args: [:origin, :claim_digest]

    define :get_mobile_qr_challenge,
      action: :by_id,
      args: [:challenge_id],
      not_found_error?: false

    define :get_mobile_qr_challenge_for_system,
      action: :by_id_for_system,
      args: [:challenge_id],
      not_found_error?: false

    define :confirm_mobile_qr_challenge, action: :confirm, args: [:decision, :biometric_verified]

    define :claim_mobile_qr_challenge, action: :claim
  end

  @doc """
  Serializes a challenge into the canonical mobile JSON contract, computing
  `"expired"` if `expires_at` has elapsed while still pending.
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

  defp generate_challenge_id do
    "qr_" <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
  end

  defp validate_origin(origin) do
    case URI.parse(to_string(origin)) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        :ok

      _ ->
        {:error, field: :origin, message: "must be a valid http or https URL"}
    end
  end

  defp maybe_bind_actor(changeset, account_id) when is_integer(account_id) do
    changeset =
      Ash.Changeset.force_change_attribute(changeset, :approved_human_account_id, account_id)

    if is_nil(changeset.data.human_account_id) do
      Ash.Changeset.force_change_attribute(changeset, :human_account_id, account_id)
    else
      changeset
    end
  end

  defp maybe_bind_actor(changeset, _account_id), do: changeset

  defp prune_stale_entries do
    if :ets.whereis(:regents_mobile_qr_challenges) != :undefined do
      cutoff = DateTime.add(DateTime.utc_now(), -@prune_grace_seconds, :second)

      :regents_mobile_qr_challenges
      |> :ets.foldl([], &collect_stale_key(&1, cutoff, &2))
      |> Enum.each(&:ets.delete(:regents_mobile_qr_challenges, &1))
    end
  rescue
    _ -> :ok
  end

  defp collect_stale_key({key, %{expires_at: %DateTime{} = exp}}, cutoff, acc) do
    if DateTime.compare(exp, cutoff) == :lt, do: [key | acc], else: acc
  end

  defp collect_stale_key(_entry, _cutoff, acc), do: acc
end
