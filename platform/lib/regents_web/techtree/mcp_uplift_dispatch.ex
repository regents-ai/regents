defmodule RegentsWeb.Techtree.McpUpliftDispatch do
  @moduledoc """
  In-process dispatcher that routes Techtree Hosted MCP uplift discovery and
  monetized 3-rail submission actions directly through `SkillsX402Controller`
  and `Regents.Techtree.Billing.RailCoordinator`.

  Using the exact controller entry points guarantees a single source of truth
  for input validation, HMAC-bound MPP challenges, x402 v2 requirements, Stripe
  Checkout sessions, Postgres `payment_settlements` idempotency, rate limits,
  and zero-COGS response sanitization.
  """

  alias Regents.Techtree.Billing.StripeConfig
  alias RegentsWeb.Techtree.SkillsX402Controller

  @header_only_keys ~w(rail payment_signature mpp_credential)
  @valid_rails ~w(dual x402 mpp stripe)
  @rail_aliases %{
    "base_x402" => "x402",
    "arc_x402" => "x402",
    "tempo_mpp" => "mpp",
    "stripe_mpp" => "mpp",
    "arc_mpp" => "mpp",
    "stripe_checkout" => "stripe"
  }

  defmodule InMemoryAdapter do
    @moduledoc false
    @behaviour Plug.Conn.Adapter

    @impl true
    def send_resp(state, status, headers, body) do
      binary = IO.iodata_to_binary(body)
      {:ok, binary, Map.merge(state, %{status: status, headers: headers, body: binary})}
    end

    @impl true
    def send_file(state, _status, _headers, _path, _offset, _length), do: {:ok, "", state}

    @impl true
    def send_chunked(state, status, headers),
      do: {:ok, "", Map.merge(state, %{status: status, headers: headers})}

    @impl true
    def chunk(state, _body), do: {:ok, "", state}

    @impl true
    def read_req_body(state, _opts), do: {:ok, "", state}

    @impl true
    def inform(_state, _status, _headers), do: :ok

    @impl true
    def upgrade(_state, _protocol, _args), do: {:error, :not_supported}

    @impl true
    def push(_state, _path, _headers), do: :ok

    @impl true
    def get_peer_data(_state), do: %{address: {127, 0, 0, 1}, port: 0, ssl_cert: nil}

    @impl true
    def get_http_protocol(_state), do: :"HTTP/1.1"
  end

  @doc "Runs the live `SkillsX402Controller.discovery/2` action for a self-serve lane."
  @spec discovery(:skills | :environments | :trace_autofa) :: {:ok, map()} | {:error, map()}
  def discovery(lane) when lane in [:skills, :environments, :trace_autofa] do
    path = lane_path(lane, "dual")
    conn = build_conn("GET", path, %{}, [{"accept", "application/json"}], %{})
    resp = SkillsX402Controller.discovery(conn, %{})
    {:ok, decode_json_body(resp.resp_body)}
  end

  @doc """
  1-call Skill edit check dispatcher for Hosted MCP (`techtree_check_skill`).

  Defaults to a `$0` instant diff/secret/contrast preflight (`dry_run: true`).
  When `dry_run: false` (or payment credentials / `rail: "stripe"` are supplied),
  routes directly through the live 3-rail `SkillsX402Controller` pipeline.
  """
  @spec check_skill(map(), map()) :: {:ok, map()} | {:error, map()}
  def check_skill(args, context) when is_map(args) do
    normalized = stringify_keys(args)
    params = build_params(normalized)
    headers = build_headers(normalized)
    assigns = build_assigns(context)
    conn = build_conn("POST", "/api/v1/techtree/skills/check", params, headers, assigns, context)

    has_payment? =
      present_string?(normalized["payment_signature"]) or
        present_string?(normalized["mpp_credential"])

    rail = normalized |> Map.get("rail") |> to_string() |> String.trim() |> String.downcase()

    dry_run? =
      normalized["dry_run"] not in [false, "false", "0", 0] and not has_payment? and
        rail != "stripe"

    if dry_run? do
      resp = SkillsX402Controller.check_skill(conn, params)
      format_response(resp, :skills, "preview")
    else
      tier =
        case normalized["depth"] do
          "standard" -> "extended"
          "deep" -> "deep"
          _ -> "standard"
        end

      forwarded =
        normalized
        |> Map.put("mode", "adoption_gate")
        |> Map.put("gate_tier", tier)
        |> Map.drop(["dry_run", "depth"])

      submit(:skills, forwarded, context)
    end
  end

  defp present_string?(val) when is_binary(val), do: String.trim(val) != ""
  defp present_string?(_), do: false

  @doc """
  Dispatches a Techtree 3-rail uplift submission from Hosted MCP into
  `SkillsX402Controller.create/2` or `SkillsX402Controller.create_stripe/2`.

  Returns:
  - `{:ok, result}` on `200`, `201`, or actionable `402 Payment Required`
    (including `payment_required_header`, `www_authenticate_headers`,
    `payment_response_header`, `payment_receipt_header`, and decoded `body`).
  - `{:error, %{code, message, hint}}` on any other error response (`400`, `403`,
    `409`, `410`, `422`, `429`, `502`, `503`).
  """
  @spec submit(:skills | :environments | :trace_autofa, map(), map()) ::
          {:ok, map()} | {:error, map()}
  def submit(lane, args, context)
      when lane in [:skills, :environments, :trace_autofa] and is_map(args) do
    normalized = stringify_keys(args)

    case normalize_rail(Map.get(normalized, "rail")) do
      {:ok, resolved_rail} ->
        dispatch_rail(lane, resolved_rail, normalized, context)

      :error ->
        {:error,
         %{
           code: "invalid_rail",
           message: "Unsupported payment rail. Expected one of: dual, x402, mpp, stripe.",
           hint:
             "Omit rail (or pass rail: \"dual\") for $0 preflight and all 402 challenges, or pass \"x402\", \"mpp\", or \"stripe\"."
         }}
    end
  end

  defp dispatch_rail(lane, "stripe", args, context) do
    case StripeConfig.get() do
      {:ok, %StripeConfig{} = cfg} ->
        params = build_params(args)
        headers = build_headers(args)
        assigns = build_assigns(context) |> Map.put(:techtree_stripe, cfg)
        conn = build_conn("POST", lane_path(lane, "stripe"), params, headers, assigns, context)
        resp = SkillsX402Controller.create_stripe(conn, params)
        format_response(resp, lane, "stripe")

      :error ->
        {:error,
         %{
           code: "stripe_not_configured",
           message: "Stripe Checkout is not configured on this host.",
           hint:
             "Retry with rail: \"dual\", \"x402\", or \"mpp\", or inspect discovery metadata first."
         }}
    end
  end

  defp dispatch_rail(lane, rail, args, context) do
    params = build_params(args)
    headers = build_headers(args)
    assigns = build_assigns(context)
    conn = build_conn("POST", lane_path(lane, rail), params, headers, assigns, context)
    resp = SkillsX402Controller.create(conn, params)
    format_response(resp, lane, rail)
  end

  defp format_response(resp, lane, rail) do
    status = resp.status || 500
    body = decode_json_body(resp.resp_body)

    if status in [200, 201, 402] do
      payload =
        %{
          http_status: status,
          lane: Atom.to_string(lane),
          rail: rail,
          body: body
        }
        |> maybe_put_header(resp, "payment-required", :payment_required_header)
        |> maybe_put_header(resp, "payment-response", :payment_response_header)
        |> maybe_put_header(resp, "payment-receipt", :payment_receipt_header)
        |> maybe_put_headers(resp, "www-authenticate", :www_authenticate_headers)

      {:ok, payload}
    else
      err = Map.get(body, "error") || %{}

      {:error,
       %{
         code: Map.get(err, "code") || "uplift_request_failed",
         message: Map.get(err, "message") || "Techtree uplift request returned HTTP #{status}.",
         hint:
           Map.get(err, "hint") ||
             "Inspect the submitted fields or call techtree_#{lane}_uplift_discovery for requirements."
       }}
    end
  end

  defp lane_path(:skills, "dual"), do: "/api/v1/techtree/skills/uplift"
  defp lane_path(:skills, rail), do: "/api/v1/techtree/skills/uplift/" <> rail
  defp lane_path(:environments, "dual"), do: "/api/v1/techtree/environments/uplift"
  defp lane_path(:environments, rail), do: "/api/v1/techtree/environments/uplift/" <> rail
  defp lane_path(:trace_autofa, "dual"), do: "/api/v1/techtree/trace-diagnosis"
  defp lane_path(:trace_autofa, rail), do: "/api/v1/techtree/trace-diagnosis/" <> rail

  defp normalize_rail(nil), do: {:ok, "dual"}

  defp normalize_rail(raw) when is_binary(raw) do
    trimmed = raw |> String.trim() |> String.downcase()

    cond do
      trimmed == "" -> {:ok, "dual"}
      trimmed in @valid_rails -> {:ok, trimmed}
      Map.has_key?(@rail_aliases, trimmed) -> {:ok, Map.fetch!(@rail_aliases, trimmed)}
      true -> :error
    end
  end

  defp normalize_rail(_other), do: :error

  defp build_params(args) do
    Enum.reduce(args, %{}, fn {str_key, value}, acc ->
      if is_nil(value) or str_key in @header_only_keys do
        acc
      else
        Map.put(acc, str_key, value)
      end
    end)
  end

  defp stringify_keys(%{} = map) do
    Map.new(map, fn {k, v} -> {to_string(k), stringify_keys(v)} end)
  end

  defp stringify_keys(list) when is_list(list), do: Enum.map(list, &stringify_keys/1)
  defp stringify_keys(other), do: other

  defp build_headers(args) do
    [{"accept", "application/json"}, {"content-type", "application/json"}]
    |> maybe_add_header("payment-signature", fetch_trimmed(args, "payment_signature"))
    |> maybe_add_header("authorization", format_mpp_auth(fetch_trimmed(args, "mpp_credential")))
    |> maybe_add_header("idempotency-key", fetch_trimmed(args, "request_id"))
  end

  defp format_mpp_auth(nil), do: nil

  defp format_mpp_auth(value) do
    if String.starts_with?(String.downcase(value), "payment "),
      do: value,
      else: "Payment " <> value
  end

  defp maybe_add_header(headers, _name, nil), do: headers
  defp maybe_add_header(headers, name, value), do: [{name, value} | headers]

  defp fetch_trimmed(args, key) do
    case Map.get(args, key) do
      val when is_binary(val) ->
        trimmed = String.trim(val)
        if trimmed == "", do: nil, else: trimmed

      _other ->
        nil
    end
  end

  defp build_assigns(context) when is_map(context) do
    case Map.get(context, :actor) do
      nil -> %{}
      actor -> %{actor: actor}
    end
  end

  defp build_assigns(_context), do: %{}

  defp build_conn(method, path, params, headers, assigns, context \\ %{}) do
    uri = RegentsWeb.Endpoint.struct_url()
    scheme = if uri.scheme == "http", do: :http, else: :https

    %Plug.Conn{
      adapter: {InMemoryAdapter, %{}},
      owner: self(),
      method: method,
      request_path: path,
      path_info: String.split(path, "/", trim: true),
      scheme: scheme,
      host: uri.host || "localhost",
      port: uri.port || if(scheme == :https, do: 443, else: 80),
      remote_ip: mcp_client_ip(context),
      req_headers: headers,
      params: params,
      body_params: params,
      query_params: %{},
      path_params: %{},
      assigns: assigns,
      private: %{
        phoenix_endpoint: RegentsWeb.Endpoint,
        phoenix_router: RegentsWeb.Router,
        phoenix_format: "json"
      }
    }
  end

  defp mcp_client_ip(context) when is_map(context) do
    case actor_limit_tag(Map.get(context, :actor)) ||
           get_in(context, [Access.key(:source_context, %{}), :patchbay_limit_key]) do
      value when is_binary(value) and value != "" ->
        <<b1, b2, _rest::binary>> = :crypto.hash(:sha256, "techtree-mcp:" <> value)
        {127, 200, b1, max(b2, 1)}

      _none ->
        {127, 200, 0, 1}
    end
  end

  defp mcp_client_ip(_other), do: {127, 200, 0, 1}

  defp actor_limit_tag(%{privy_user_id: id}) when is_binary(id) and id != "",
    do: "privy:" <> id

  defp actor_limit_tag(%{principal: %{subject: sub}}) when is_binary(sub) and sub != "",
    do: "oauth:" <> sub

  defp actor_limit_tag(%{wallet_address: addr}) when is_binary(addr) and addr != "",
    do: "wallet:" <> String.downcase(addr)

  defp actor_limit_tag(_other), do: nil

  defp decode_json_body(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = map} -> map
      _other -> %{"raw" => body}
    end
  end

  defp decode_json_body(body), do: body |> IO.iodata_to_binary() |> decode_json_body()

  defp maybe_put_header(map, conn, header_name, out_key) do
    case Plug.Conn.get_resp_header(conn, header_name) do
      [val | _] when is_binary(val) and val != "" -> Map.put(map, out_key, val)
      _other -> map
    end
  end

  defp maybe_put_headers(map, conn, header_name, out_key) do
    case Plug.Conn.get_resp_header(conn, header_name) do
      [_ | _] = vals -> Map.put(map, out_key, vals)
      _other -> map
    end
  end
end
