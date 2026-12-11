defmodule RegentsWeb.Account.MobileQrController do
  @moduledoc """
  Browser-facing Mobile QR sign-in and device-link flow for `/account` and the
  `/qr-auth` camera-scan fallback page.

  - `POST /auth/mobile-qr/challenges`: rate-limited, CSRF-protected endpoint
    that creates a short-lived `MobileQrChallenge` bound to a browser-only
    `claimToken` (hashed with SHA-256) and returns the canonical `https://regents.sh/qr-auth`
    URL accepted by Regents iOS and Android universal QR scanners.
  - `GET /auth/mobile-qr/challenges/:challenge_id`: polls challenge status after
    constant-time verification of `x-mobile-qr-claim`.
  - `POST /auth/mobile-qr/complete`: atomically consumes an approved,
    biometric-verified challenge and establishes a `SessionAuthority` browser
    session (for signed-out sign-in) or confirms device linking (for signed-in
    browsers).
  - `GET /qr-auth`: renders a clean handoff page with a `regentsmobile://` deep
    link when a visitor scans the QR code with the stock phone Camera app.
  """

  use RegentsWeb, :controller

  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.{MobileQrChallenge, SessionAuthority}
  alias Regents.Account.Actors.System
  alias Regents.RateLimiter
  alias RegentsWeb.ClientAddress

  @issue_limit 20
  @issue_window_seconds 60
  @challenge_id_pattern ~r/\A[A-Za-z0-9_-]{6,128}\z/

  def create(conn, _params) do
    conn = put_resp_header(conn, "cache-control", "private, no-store")
    {client_key, _source} = ClientAddress.key(conn)

    case RateLimiter.admit({:mobile_qr_issue, client_key}, @issue_limit, @issue_window_seconds) do
      {:ok, _budget} ->
        issue_browser_challenge(conn)

      {:error, :rate_limited, _budget} ->
        conn
        |> put_resp_header("retry-after", to_string(@issue_window_seconds))
        |> error("rate_limited")
    end
  end

  def show(conn, %{"challenge_id" => challenge_id}) do
    conn = put_resp_header(conn, "cache-control", "private, no-store")
    claim_token = conn |> get_req_header("x-mobile-qr-claim") |> List.first()

    case load_verified_browser_challenge(challenge_id, claim_token) do
      {:ok, challenge} ->
        json(conn, %{
          challenge: MobileQrChallenge.present(challenge),
          mode: Atom.to_string(challenge.mode),
          claimed: not is_nil(challenge.claimed_at)
        })

      :error ->
        error(conn, "challenge_not_found")
    end
  end

  def complete(conn, %{"challengeId" => challenge_id, "claimToken" => claim_token}) do
    conn = put_resp_header(conn, "cache-control", "private, no-store")

    with {:ok, challenge} <- load_verified_browser_challenge(challenge_id, claim_token),
         :ok <- verify_device_link_owner(conn, challenge),
         {:ok, claimed} <- Accounts.claim_mobile_qr_challenge(challenge, actor: %System{}) do
      finish_claimed_challenge(conn, claimed)
    else
      :error ->
        error(conn, "challenge_not_found")

      {:error, :owner_mismatch} ->
        error(conn, "forbidden")

      {:error, %Ash.Error.Invalid{errors: errors}} ->
        classify_claim_error(conn, errors)

      {:error, _reason} ->
        error(conn, "qr_auth_unavailable")
    end
  end

  def complete(conn, _params) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> error("invalid_complete_request")
  end

  def landing(conn, params) do
    challenge_id = valid_challenge_id(params["challengeId"] || params["id"])
    origin = RegentsWeb.Endpoint.url()

    deep_link =
      if challenge_id do
        "regentsmobile://qr-auth?" <>
          URI.encode_query(%{
            challengeId: challenge_id,
            origin: URI.parse(origin).host || "regents.sh",
            target: "regents_web"
          })
      end

    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> assign(:page_title, "Mobile QR Sign-In")
    |> assign(:page_description, "Approve your regents.sh browser sign-in in Regents Mobile.")
    |> assign(:challenge_id, challenge_id)
    |> assign(:deep_link, deep_link)
    |> put_view(RegentsWeb.Account.MobileQrHTML)
    |> render(:landing)
  end

  defp issue_browser_challenge(conn) do
    claim_token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    claim_digest = :crypto.hash(:sha256, claim_token)
    origin = RegentsWeb.Endpoint.url()
    device_name = browser_device_name(conn)

    account_id =
      case conn.assigns[:current_human_account] do
        %{id: id} when is_integer(id) -> id
        _ -> nil
      end

    attrs = %{
      human_account_id: account_id,
      device_name: device_name,
      ttl_seconds: 300
    }

    case Accounts.issue_web_mobile_qr_challenge(origin, claim_digest, attrs, actor: %System{}) do
      {:ok, challenge} ->
        qr_url = build_qr_url(origin, challenge)

        conn
        |> put_status(:created)
        |> json(%{
          challenge: MobileQrChallenge.present(challenge),
          claimToken: claim_token,
          qrUrl: qr_url,
          mode: Atom.to_string(challenge.mode)
        })

      {:error, _reason} ->
        error(conn, "qr_auth_unavailable")
    end
  end

  defp load_verified_browser_challenge(challenge_id, claim_token)
       when is_binary(challenge_id) and is_binary(claim_token) and claim_token != "" do
    with true <- Regex.match?(@challenge_id_pattern, challenge_id),
         {:ok, %MobileQrChallenge{claim_digest: digest} = challenge}
         when is_binary(digest) and byte_size(digest) == 32 <-
           Accounts.get_mobile_qr_challenge_for_system(challenge_id, actor: %System{}),
         true <- Plug.Crypto.secure_compare(digest, :crypto.hash(:sha256, claim_token)) do
      {:ok, challenge}
    else
      _ -> :error
    end
  end

  defp load_verified_browser_challenge(_challenge_id, _claim_token), do: :error

  defp verify_device_link_owner(conn, %MobileQrChallenge{
         mode: :device_link,
         approved_human_account_id: approved_id
       }) do
    case conn.assigns[:current_human_account] do
      %{id: current_id} when is_integer(current_id) and current_id == approved_id -> :ok
      _ -> {:error, :owner_mismatch}
    end
  end

  defp verify_device_link_owner(_conn, _challenge), do: :ok

  defp finish_claimed_challenge(conn, %MobileQrChallenge{mode: :device_link} = claimed) do
    json(conn, %{
      ok: true,
      mode: "device_link",
      linked: true,
      challenge: MobileQrChallenge.present(claimed)
    })
  end

  defp finish_claimed_challenge(conn, %MobileQrChallenge{
         mode: :web_sign_in,
         approved_human_account_id: account_id
       }) do
    case Accounts.get_human_account(account_id, actor: %System{}) do
      {:ok, %{} = account} -> bind_browser_session(conn, account)
      _ -> error(conn, "account_not_found")
    end
  end

  defp bind_browser_session(conn, account) do
    case SessionAuthority.sign_in(session_claim(conn), account.id) do
      {:ok, _transition, claim} ->
        conn
        |> rotate_session(claim)
        |> json(%{
          ok: true,
          mode: "web_sign_in",
          signedIn: true,
          redirectTo: "/account"
        })

      {:switch, topic} ->
        conn = conn |> configure_session(drop: true) |> error("account_switch_required")
        broadcast_disconnect(topic)
        conn

      {:error, :superseded} ->
        error(conn, "session_superseded")

      {:error, :reset} ->
        conn |> configure_session(drop: true) |> error("session_reset_required")
    end
  end

  defp session_claim(conn), do: conn |> get_session() |> SessionAuthority.claim()

  defp rotate_session(conn, claim) do
    Plug.CSRFProtection.delete_csrf_token()

    conn =
      conn
      |> configure_session(renew: true)
      |> clear_session()

    conn =
      claim
      |> SessionAuthority.session()
      |> Enum.reduce(conn, fn {key, value}, acc -> put_session(acc, key, value) end)

    Plug.CSRFProtection.get_csrf_token()
    put_session(conn, "_csrf_token", Plug.CSRFProtection.dump_state())
  end

  defp broadcast_disconnect(nil), do: :ok
  defp broadcast_disconnect(topic), do: RegentsWeb.Endpoint.broadcast(topic, "disconnect", %{})

  defp build_qr_url(origin, %MobileQrChallenge{} = challenge) do
    query =
      [
        {"challengeId", challenge.challenge_id},
        {"target", Atom.to_string(challenge.target)},
        {"origin", origin},
        {"deviceName", challenge.device_name || "regents.sh Browser"},
        {"expiresAt", DateTime.to_iso8601(challenge.expires_at)}
      ]
      |> URI.encode_query()

    String.trim_trailing(origin, "/") <> "/qr-auth?" <> query
  end

  @browsers [
    {"Edge", ["edg/"]},
    {"Firefox", ["firefox/"]},
    {"Chrome", ["chrome/", "crios/"]},
    {"Safari", ["safari/"]}
  ]

  @operating_systems [
    {"macOS", ["mac os x", "macintosh"]},
    {"Windows", ["windows"]},
    {"iOS", ["iphone", "ipad"]},
    {"Android", ["android"]},
    {"Linux", ["linux"]}
  ]

  defp browser_device_name(conn) do
    ua = conn |> get_req_header("user-agent") |> List.first("") |> String.downcase()
    "#{match_ua(ua, @browsers, "Browser")} on #{match_ua(ua, @operating_systems, "Desktop")}"
  end

  defp match_ua(ua, entries, fallback) do
    Enum.find_value(entries, fallback, fn {label, needles} ->
      if Enum.any?(needles, &String.contains?(ua, &1)), do: label
    end)
  end

  defp valid_challenge_id(value) when is_binary(value) do
    trimmed = String.trim(value)
    if Regex.match?(@challenge_id_pattern, trimmed), do: trimmed, else: nil
  end

  defp valid_challenge_id(_), do: nil

  defp classify_claim_error(conn, errors) do
    messages = Enum.map(errors, &Map.get(&1, :message))

    cond do
      "challenge_expired" in messages -> error(conn, "challenge_expired")
      "challenge_already_claimed" in messages -> error(conn, "challenge_already_used")
      "challenge_not_approved" in messages -> error(conn, "challenge_not_approved")
      true -> error(conn, "qr_auth_unavailable")
    end
  end

  @errors %{
    "rate_limited" =>
      {429, "Too many QR sign-in codes requested.",
       "Wait a moment, then generate a fresh QR code."},
    "challenge_not_found" =>
      {404, "This QR sign-in challenge could not be found.", "Generate a fresh QR code."},
    "challenge_not_approved" =>
      {409, "Waiting for approval on your phone.", "Confirm with biometrics on Regents Mobile."},
    "challenge_already_used" =>
      {409, "This QR sign-in code was already used.", "Generate a fresh QR code."},
    "challenge_expired" => {410, "This QR sign-in code expired.", "Generate a fresh QR code."},
    "forbidden" =>
      {403, "This approval belongs to a different account.",
       "Approve with the same Regents account signed in here."},
    "invalid_complete_request" =>
      {400, "Missing QR challenge completion details.", "Refresh the QR code and try again."},
    "account_not_found" =>
      {404, "No Regents account was found for that approval.",
       "Sign in on regents.sh with Privy first."},
    "account_switch_required" =>
      {409, "This browser is signed in to another account.", "Reload the page, then try again."},
    "session_superseded" =>
      {409, "This browser session changed in another tab.", "Reload the page, then try again."},
    "session_reset_required" =>
      {409, "This browser session ended.", "Reload the page, then try again."},
    "qr_auth_unavailable" =>
      {503, "Mobile QR sign-in isn't available right now.", "Try again in a moment."}
  }

  defp error(conn, code) do
    {status, message, hint} = Map.fetch!(@errors, code)
    conn |> put_status(status) |> json(%{error: %{code: code, message: message, hint: hint}})
  end
end

defmodule RegentsWeb.Account.MobileQrHTML do
  @moduledoc false

  use RegentsWeb, :html

  def landing(assigns) do
    ~H"""
    <main class="rg-utility mobile-qr-landing">
      <section class="account-panel mobile-qr-landing__card" aria-labelledby="mobile-qr-landing-title">
        <p class="mobile-qr-landing__eyebrow">Regents Mobile · Sign-In QR</p>
        <h1 id="mobile-qr-landing-title">Approve sign-in in Regents Mobile</h1>
        <p :if={@deep_link} class="mobile-qr-landing__copy">
          Open this sign-in challenge in the Regents iPhone or Android app to verify with Face ID or
          biometrics. Your keys stay on your phone.
        </p>
        <p :if={!@deep_link} class="mobile-qr-landing__copy">
          Scan a fresh Mobile QR code from <a href="/account">regents.sh/account</a> using the
          scanner inside the Regents iPhone or Android app.
        </p>
        <div class="mobile-qr-landing__actions">
          <a :if={@deep_link} class="rg-button rg-button--primary" href={@deep_link}>
            Open in Regents Mobile
          </a>
          <a class="rg-button rg-button--secondary" href="/account">Back to Account</a>
          <a class="rg-button rg-button--quiet" href="/mobile">Get Regents Mobile</a>
        </div>
      </section>
    </main>
    """
  end
end
