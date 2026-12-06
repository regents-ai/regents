defmodule RegentsWeb.Plugs.AgentCaller do
  @moduledoc """
  Shared SIWA and OAuth 2.1 caller classification, paired-agent resolution,
  and RFC 9728 `WWW-Authenticate` challenge formatting for `McpAgent` and
  `A2AAuth`.
  """

  import Plug.Conn, only: [get_req_header: 2]

  alias Regents.Account.Actors.{Agent, ConnectedApp, Human}
  alias Regents.Account.Agents.HostedAddress
  alias RegentsWeb.Account.PairedAgent

  @type credential_kind :: :ambiguous | :siwa | {:authorization, [String.t()]} | :none

  @doc "Classifies a request's SIWA signature headers and `Authorization` header."
  @spec classify(Plug.Conn.t()) :: credential_kind()
  def classify(conn) do
    case {Siwa.AgentAuthPlug.signed_request?(conn), get_req_header(conn, "authorization")} do
      {true, [_ | _]} -> :ambiguous
      {true, []} -> :siwa
      {false, [_ | _] = header} -> {:authorization, header}
      {false, []} -> :none
    end
  end

  @doc "Verifies a SIWA-signed request through `PairedAgent` and pops its `:actor` assign."
  @spec verify_siwa(Plug.Conn.t(), term()) ::
          {:ok, Plug.Conn.t(), Agent.t()} | {:halted, Plug.Conn.t()}
  def verify_siwa(conn, mode \\ []) do
    conn = PairedAgent.call(conn, mode)

    if conn.halted do
      {:halted, conn}
    else
      {actor, assigns} = Map.pop!(conn.assigns, :actor)
      {:ok, %{conn | assigns: assigns}, actor}
    end
  end

  @doc "Verifies a Regents OAuth Bearer header for this site's protected resource."
  @spec verify_oauth([String.t()]) :: {:ok, map()} | {:error, :oauth_disabled | :invalid_token}
  def verify_oauth(auth_header) do
    with true <- Regents.OAuth.enabled?(),
         ["Bearer " <> bearer] <- auth_header,
         {:ok, principal} <-
           RegentOAuth.verify(bearer, RegentOAuth.resource(), RegentMCPAgents.identity_scope()) do
      {:ok, principal}
    else
      false -> {:error, :oauth_disabled}
      _invalid -> {:error, :invalid_token}
    end
  end

  @doc """
  Upgrades a verified OAuth principal to its paired `%Agent{}` with a
  before-send pairing recheck, falls back to `%ConnectedApp{}` when not paired
  or lacking the agent scope, and fails closed with `:identity_unavailable` on
  `HostedAddress` or `Agent.with_pairing` errors.
  """
  @spec resolve_oauth_actor(Plug.Conn.t(), map()) ::
          {:ok, Plug.Conn.t(), Agent.t() | ConnectedApp.t()}
          | {:error, :identity_unavailable}
  def resolve_oauth_actor(conn, %{subject: subject} = principal) do
    with true <- Regents.OAuth.agent_scope() in principal.scopes,
         {:ok, address} <- HostedAddress.read(principal),
         {:ok, %Agent{pairing: %Human{}, privy_user_id: ^subject} = agent} <-
           Agent.with_pairing(%Agent{
             wallet_address: address,
             chain_id: 8453,
             verification_method: :connected_app,
             audience: "regents",
             connection: principal
           }) do
      {:ok, PairedAgent.recheck_before_response(conn, agent), agent}
    else
      false -> {:ok, conn, %ConnectedApp{principal: principal}}
      {:ok, %Agent{}} -> {:ok, conn, %ConnectedApp{principal: principal}}
      {:error, _reason} -> {:error, :identity_unavailable}
    end
  end

  @doc """
  Formats an RFC 9728 `WWW-Authenticate` header for the root protected resource
  (`:default`) or a specific `resource_metadata_path`.
  """
  @spec www_authenticate(:default | String.t()) :: String.t()
  def www_authenticate(:default) do
    RegentOAuth.challenge(Enum.join(RegentOAuth.scopes(), " "))
  end

  def www_authenticate(resource_metadata_path) when is_binary(resource_metadata_path) do
    metadata_url = RegentOAuth.issuer() <> resource_metadata_path
    scopes = Enum.join(RegentOAuth.scopes(), " ")
    ~s(Bearer resource_metadata="#{metadata_url}", scope="#{scopes}")
  end
end
