defmodule RegentsWeb.Plugs.McpAgent do
  @moduledoc """
  Admits a request to a hosted MCP server (`/mcp`, product-scoped connectors
  under `/mcp/:connector`, or the mixed-auth ChatGPT Patchbay connector at
  `/patchbay/chatgpt/mcp`), and sets the Ash actor before `AshAi.Mcp.Router`
  runs the tool. Cookies are never read, and `RegentsWeb.Plugs.ReadOnly`
  refuses every request on the read-only venue.

  Every request must be `POST <connector path>`, JSON, single JSON-RPC call
  (no batch), with no query string and either no `Origin` or this site's own
  origin.

  On `:required` connectors, requests must present exactly one credential:

  - A SIWA-signed request from a paired agent (`RegentsWeb.Account.PairedAgent`).
  - A Bearer token issued by `Regents.OAuth` for this site's `/mcp` resource.

  The unified connector also admits anonymous calls to the public Keyfleet skill catalog.
  Its other methods retain their credential requirement.

  On product-scoped `:mixed` connectors (`/patchbay/chatgpt/mcp` and `/mcp/keyfleet`), unauthenticated requests
  for `initialize`, `ping`, `tools/list`, and explicit public read-only
  tools proceed as `%{role: :public}`, while identity/write tool calls
  trigger an RFC 9728 OAuth `WWW-Authenticate` challenge.
  """

  @behaviour Plug

  import Plug.Conn

  alias RegentAgentAccess.RateLimit
  alias Regents.Account.Actors.{Agent, ConnectedApp, Human}
  alias Regents.Account.Agents.HostedAddress
  alias Regents.RateLimiter
  alias RegentsWeb.Account.PairedAgent
  alias RegentsWeb.{ClientAddress, McpConnectors, PublicDocuments}

  @address RateLimit.init(
             policy: "mcp_address",
             limit: 120,
             window: 60,
             admit: &RateLimiter.admit/3,
             key: &__MODULE__.address_key/1
           )

  @connected_address RateLimit.init(
                       policy: "mcp_connected_address",
                       limit: 600,
                       window: 60,
                       admit: &RateLimiter.admit/3,
                       key: &__MODULE__.address_key/1
                     )

  @budget RateLimit.init(
            policy: "mcp",
            limit: 120,
            window: 60,
            admit: &RateLimiter.admit/3,
            key: &__MODULE__.account/1
          )

  @impl true
  def init(opts), do: Keyword.get(opts, :connector, :unified)

  @doc """
  Counts the request against its address before the body is read. While the
  connector is on, one with a token waits for token verification unless its
  address has spent its 120/min budget. If the request exits early (for example
  malformed JSON, body too large, or an unknown path) without verifying a token
  or reaching `refuse/4`, the before-send hook still charges the address bucket.
  """
  def limit_address(conn) do
    if waits_for_token?(conn) and not spent?(conn, @address) do
      conn
      |> put_private(:mcp_address_settle, &__MODULE__.settle_unverified_address/1)
      |> register_before_send(&__MODULE__.settle_unverified_address/1)
    else
      RateLimit.call(conn, @address)
    end
  end

  @doc false
  def settle_unverified_address(conn) do
    if conn.private[:mcp_address_settled] do
      conn
    else
      _ = RateLimiter.admit({@address.policy, address_key(conn)}, @address.limit, @address.window)
      put_private(conn, :mcp_address_settled, true)
    end
  end

  defp waits_for_token?(conn),
    do: Regents.OAuth.enabled?() and get_req_header(conn, "authorization") != []

  defp spent?(conn, %{policy: policy, limit: limit, window: window, key: key}),
    do: RateLimiter.spent?({policy, key.(conn)}, limit, window)

  @impl true
  def call(conn, connector) do
    spec = McpConnectors.fetch!(connector)

    conn =
      conn
      |> Ash.PlugHelpers.set_context(%{patchbay_limit_key: ClientAddress.tag(conn)})
      |> register_before_send(&put_resp_header(&1, "cache-control", "private, no-store"))

    cond do
      conn.query_string != "" ->
        refuse(conn, spec, :none, "unsupported_query")

      conn.path_info != spec.path_info ->
        refuse(conn, spec, :none, "not_found")

      conn.method != "POST" ->
        conn |> put_resp_header("allow", "POST") |> refuse(spec, :none, "method_not_allowed")

      not own_origin?(conn) ->
        refuse(conn, spec, :none, "origin_not_allowed")

      not json?(conn) ->
        refuse(conn, spec, :none, "unsupported_media_type")

      is_list(conn.body_params["_json"]) ->
        refuse(conn, spec, :none, "batch_not_supported")

      true ->
        admit_call(conn, spec)
    end
  end

  defp admit_call(
         %{
           body_params: %{"method" => "tools/call", "params" => %{"name" => name}}
         } = conn,
         spec
       )
       when name in ["regents_agent_pair", "pair_identity"] do
    case limit_pair(conn) do
      %{halted: true} = limited -> counted(limited, spec.id, :none)
      admitted -> caller(admitted, spec)
    end
  end

  defp admit_call(conn, spec), do: caller(conn, spec)

  @doc "Shares the pairing code budget between HTTP and hosted MCP."
  def limit_pair(conn) do
    opts =
      RateLimit.init(
        policy: "pair",
        limit: 10,
        window: 60,
        admit: &RateLimiter.admit/3,
        key: &ClientAddress.key/1
      )

    RateLimit.call(conn, opts)
  end

  @doc false
  def address_key(conn) do
    {key, _source} = ClientAddress.key(conn)
    key
  end

  @doc false
  def account(conn), do: conn |> Ash.PlugHelpers.get_actor() |> person()

  defp person(%ConnectedApp{principal: %{subject: subject}}), do: subject
  defp person(%Agent{privy_user_id: nil, wallet_address: wallet}), do: wallet
  defp person(%Agent{privy_user_id: privy_user_id}), do: privy_user_id

  defp caller(conn, spec) do
    case {Siwa.AgentAuthPlug.signed_request?(conn), get_req_header(conn, "authorization")} do
      {true, [_ | _]} -> refuse(conn, spec, :both, "ambiguous_credentials")
      {true, []} -> agent(conn, spec)
      {false, [_ | _] = token} -> connected_app(conn, spec, token)
      {false, []} -> no_one(conn, spec)
    end
  end

  defp own_origin?(conn) do
    case get_req_header(conn, "origin") do
      [] -> true
      [origin] -> origin == PublicDocuments.url("")
      _several -> false
    end
  end

  defp json?(conn) do
    case get_req_header(conn, "content-type") do
      [type] -> match?({:ok, "application", "json", _params}, Plug.Conn.Utils.content_type(type))
      _none_or_several -> false
    end
  end

  defp proof_mode(:unified, %{"method" => method})
       when method in ["initialize", "notifications/initialized", "tools/list"], do: :identity

  defp proof_mode(:unified, %{"method" => "tools/call", "params" => %{"name" => tool}})
       when tool in ["regents_agent_pair", "regents_agent_whoami"], do: :identity

  defp proof_mode(_connector, _params), do: []

  defp agent(conn, spec) do
    conn = PairedAgent.call(conn, proof_mode(spec.id, conn.body_params))

    if conn.halted do
      counted(conn, spec.id, :siwa_request)
    else
      {actor, assigns} = Map.pop!(conn.assigns, :actor)

      %{conn | assigns: assigns}
      |> Ash.PlugHelpers.set_actor(actor)
      |> merge_context(%{waiter: ClientAddress.key(conn)})
      |> spend(@budget)
      |> counted(spec.id, :siwa_request)
    end
  end

  defp connected_app(conn, spec, token) do
    with true <- Regents.OAuth.enabled?(),
         ["Bearer " <> bearer] <- token,
         {:ok, principal} <- RegentOAuth.verify(bearer, RegentOAuth.resource(), scope()) do
      conn
      |> put_private(:mcp_address_settled, true)
      |> Ash.PlugHelpers.set_actor(%ConnectedApp{principal: principal})
      |> spend(@connected_address)
      |> spend(@budget)
      |> as_paired_agent(spec, principal)
      |> counted(spec.id, :site_oauth)
    else
      false -> refuse(conn, spec, :site_oauth, "delegated_access_not_enabled")
      _not_this_sites -> refuse(conn, spec, :site_oauth, &challenge(&1, spec))
    end
  end

  defp spend(%{halted: true} = conn, _budget), do: conn
  defp spend(conn, budget), do: RateLimit.call(conn, budget)

  defp as_paired_agent(%{halted: true} = conn, _spec, _principal), do: conn

  defp as_paired_agent(conn, spec, %{subject: subject} = principal) do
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
      conn
      |> Ash.PlugHelpers.set_actor(agent)
      |> merge_context(%{waiter: {:mcp, subject}})
      |> PairedAgent.recheck_before_response(agent)
    else
      false ->
        conn

      {:ok, %Agent{}} ->
        conn

      {:error, _reason} ->
        refusal(conn, spec, "identity_unavailable")
    end
  end

  defp no_one(conn, %{auth_mode: :mixed} = spec) do
    if auth_required_call?(conn, spec.id) do
      if Regents.OAuth.enabled?(),
        do: refuse(conn, spec, :none, &challenge(&1, spec)),
        else: refuse(conn, spec, :none, "agent_auth_required")
    else
      conn
      |> Ash.PlugHelpers.set_actor(%{role: :public})
      |> merge_context(%{waiter: ClientAddress.key(conn)})
      |> counted(spec.id, :public_mixed)
    end
  end

  defp no_one(conn, spec) do
    if Regents.OAuth.enabled?(),
      do: refuse(conn, spec, :none, &challenge(&1, spec)),
      else: refuse(conn, spec, :none, "agent_auth_required")
  end

  defp merge_context(conn, extra) do
    existing = Ash.PlugHelpers.get_context(conn) || %{}
    Ash.PlugHelpers.set_context(conn, Map.merge(existing, extra))
  end

  defp auth_required_call?(
         %Plug.Conn{body_params: %{"method" => "tools/call", "params" => %{"name" => name}}},
         connector_id
       )
       when is_binary(name),
       do: McpConnectors.auth_required_tool?(connector_id, name)

  defp auth_required_call?(%Plug.Conn{body_params: %{"method" => "server/discover"}}, :docs),
    do: false

  defp auth_required_call?(%Plug.Conn{body_params: %{"method" => method}}, connector)
       when connector in [:docs, :keyfleet, :patchbay_chatgpt],
       do: method not in ~w(initialize notifications/initialized ping tools/list)

  defp auth_required_call?(_conn, _connector_id), do: true

  defp challenge(conn, spec) do
    header =
      if spec.id == :unified do
        RegentOAuth.challenge(Enum.join(RegentOAuth.scopes(), " "))
      else
        metadata_url = RegentOAuth.issuer() <> spec.resource_metadata_path
        scopes = Enum.join(RegentOAuth.scopes(), " ")
        ~s(Bearer resource_metadata="#{metadata_url}", scope="#{scopes}")
      end

    conn
    |> put_resp_header("www-authenticate", header)
    |> refusal(spec, "connection_required")
  end

  defp scope, do: RegentMCPAgents.identity_scope()

  defp refuse(conn, spec, mode, code) when is_binary(code),
    do: refuse(conn, spec, mode, &refusal(&1, spec, code))

  defp refuse(conn, spec, mode, refusal) do
    conn =
      if waits_for_token?(conn) do
        conn |> put_private(:mcp_address_settled, true) |> RateLimit.call(@address)
      else
        conn
      end

    if conn.halted,
      do: counted(conn, spec.id, mode),
      else: conn |> refusal.() |> counted(spec.id, mode)
  end

  defp refusal(conn, spec, code) do
    {status, message, hint} = words(code, spec)

    conn
    |> put_status(status)
    |> Phoenix.Controller.json(%{error: %{code: code, message: message, hint: hint}})
    |> halt()
  end

  defp words("unsupported_query", spec),
    do:
      {400, "The MCP address takes no query string.",
       "Send the same request to #{url(spec)} with nothing after it. #{guide()}"}

  defp words("not_found", spec),
    do:
      {404, "There is nothing at this address.",
       "The hosted MCP server is at #{url(spec)} alone. #{guide()}"}

  defp words("method_not_allowed", spec),
    do:
      {405, "The MCP address takes POST only.",
       "Send each JSON-RPC call as a POST to #{url(spec)}. #{guide()}"}

  defp words("origin_not_allowed", _spec),
    do:
      {403, "A page on another site can't call this server.",
       "Call it from your agent or app, not from a web page on another site. #{guide()}"}

  defp words("unsupported_media_type", _spec),
    do:
      {415, "The MCP address takes a JSON body only.",
       "Send one JSON-RPC call with Content-Type: application/json. #{guide()}"}

  defp words("batch_not_supported", _spec),
    do:
      {400, "Send one call a request.",
       "Send each call in its own request, each signed on its own, then send the request again. #{guide()}"}

  defp words("ambiguous_credentials", _spec),
    do:
      {401, "Send your agent's signature or a connected app's token, not both.",
       "Leave out the Authorization header to call as your agent, or the signature headers to call as the connected app, then send the request again."}

  defp words("delegated_access_not_enabled", _spec),
    do:
      {401, "This site doesn't take a connected app's token yet.",
       "Call as your agent instead: #{sign_in_how()}"}

  defp words("connection_required", spec),
    do:
      {401, "Connect this site, or sign the request as your agent.",
       "Add #{url(spec)} to your app's connectors, such as Claude's or ChatGPT's, and approve it on this site, or #{sign_in_how()}"}

  defp words("identity_unavailable", _spec),
    do:
      {503, "This connection's identity could not be read right now.",
       "Try again in a minute. #{guide()}"}

  defp words("agent_auth_required", _spec),
    do: {401, "This server needs your agent's signature.", sign_in_how()}

  defp url(spec), do: PublicDocuments.url(spec.path)

  defp guide, do: "See #{PublicDocuments.url("/docs")} and #{PublicDocuments.url("/agents.md")}."

  defp sign_in_how,
    do:
      "run regents mcp, which signs each call with your agent's wallet, or sign it yourself as the guide at #{PublicDocuments.url("/agents.md")} sets out, then send the request again."

  defp counted(conn, connector_id, mode) do
    outcome = if conn.halted, do: :refused, else: :accepted

    :telemetry.execute(
      [:regents, :mcp, :auth],
      %{count: 1},
      %{connector: connector_id, mode: mode, outcome: outcome}
    )

    conn
  end
end
