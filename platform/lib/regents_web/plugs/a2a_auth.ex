defmodule RegentsWeb.Plugs.A2AAuth do
  @moduledoc """
  Authenticates callers to the A2A v1.0 endpoints (`/a2a/v1` and sub-routes).

  - Unauthenticated requests are admitted with an IP-scoped public caller
    (`authenticated?: false`, `actor: %{role: :public}`) so public A2A skills
    work out of the box while tasks stay isolated per caller.
  - Requests carrying SIWA headers are verified through
    `RegentsWeb.Account.PairedAgent`.
  - Requests carrying an `Authorization: Bearer ...` header are verified
    through `RegentOAuth` (upgraded to the paired `%Agent{}` when paired).
  - Malformed, expired, or ambiguous credentials are strictly refused (`401`)
    with an RFC 9728 `WWW-Authenticate` header pointing at
    `/.well-known/oauth-protected-resource/a2a/v1`.
  """

  @behaviour Plug

  import Plug.Conn

  alias Regents.Account.Actors.Agent
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Plugs.AgentCaller

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn = register_before_send(conn, &put_resp_header(&1, "cache-control", "private, no-store"))

    case AgentCaller.classify(conn) do
      :ambiguous ->
        refuse(conn, 401, "ambiguous_credentials", "Send SIWA headers or Bearer token, not both.")

      :siwa ->
        verify_siwa(conn)

      {:authorization, header} ->
        verify_bearer(conn, header)

      :none ->
        owner_key = "anon:" <> anonymous_key(conn)

        assign(conn, :a2a_caller, %{
          actor: %{role: :public},
          task_actor: %{a2a_owner_key: owner_key},
          authenticated?: false,
          owner_key: owner_key
        })
    end
  end

  @doc "Builds the RFC 9728 `WWW-Authenticate` challenge header for `/a2a/v1`."
  @spec challenge_header() :: String.t()
  def challenge_header do
    if Regents.OAuth.enabled?() do
      AgentCaller.www_authenticate("/.well-known/oauth-protected-resource/a2a/v1")
    else
      ~s(SIWA realm="regents")
    end
  end

  defp verify_siwa(conn) do
    case AgentCaller.verify_siwa(conn) do
      {:halted, conn} ->
        conn

      {:ok, conn, actor} ->
        owner_key = siwa_owner_key(actor)

        assign(conn, :a2a_caller, %{
          actor: actor,
          task_actor: %{a2a_owner_key: owner_key},
          authenticated?: true,
          owner_key: owner_key
        })
    end
  end

  defp verify_bearer(conn, header) do
    with {:ok, principal} <- AgentCaller.verify_oauth(header),
         {:ok, conn, actor} <- AgentCaller.resolve_oauth_actor(conn, principal) do
      owner_key = "acct:" <> principal.subject

      assign(conn, :a2a_caller, %{
        actor: actor,
        task_actor: %{a2a_owner_key: owner_key},
        authenticated?: true,
        owner_key: owner_key
      })
    else
      {:error, :identity_unavailable} ->
        refuse(
          conn,
          503,
          "identity_unavailable",
          "This connection's identity could not be read right now."
        )

      {:error, _invalid} ->
        conn
        |> put_resp_header("www-authenticate", challenge_header())
        |> refuse(401, "unauthorized", "Valid Regents OAuth Bearer token or SIWA proof required.")
    end
  end

  defp siwa_owner_key(%Agent{privy_user_id: subject}) when is_binary(subject),
    do: "acct:" <> subject

  defp siwa_owner_key(%Agent{wallet_address: wallet}) when is_binary(wallet),
    do: "wallet:" <> String.downcase(wallet)

  defp anonymous_key(conn), do: ClientAddress.tag(conn)

  defp refuse(conn, status, code, message) do
    conn
    |> put_status(status)
    |> Phoenix.Controller.json(%{error: %{code: code, message: message}})
    |> halt()
  end
end
