defmodule Regents.SiwaControl do
  @moduledoc """
  The sign-in service's control API (`/api/control/v1` at the address in
  `config :regent_agents, :siwa`), which keeps a person's SIWA company, its cap,
  its billing period and the agents counted in it, its sites, each production
  site's proof that its origins are its own, each site's server keys, and the
  company's subscription and invoices, which Stripe holds. This site keeps no
  copy of them: the SIWA console (`RegentsWeb.Siwa.ConsoleLive`) reads them here
  every time.

  The person is proven to the service by trading their Privy sign-in for a
  control token (`session/1`), which lasts fifteen minutes and is kept only on
  this machine (`Regents.SiwaControl.Tokens`). Every other call takes that token.

  Each call answers `{:ok, data}`, the service's own data with its own keys;
  `{:error, %Refusal{}}`, the service's refusal with its status, code, message,
  hint and the reasons for each field it refused; or `{:error, :unavailable}`
  when the service did not answer or answered something else. No call is sent
  twice, so a change the service may already have made is never repeated, and
  nothing a call carries reaches a log or an error.

  A billing period's `usage` keeps its fee exact: the service sends `feeCents`
  as a string with one decimal place, and it comes from here as a `Decimal`.
  """

  defmodule Refusal do
    @moduledoc "A refusal from the control API, as the service gave it."
    @type t :: %__MODULE__{
            status: pos_integer(),
            code: String.t(),
            message: String.t(),
            hint: String.t() | nil,
            retry_after: pos_integer() | nil,
            fields: %{optional(String.t()) => [String.t()]}
          }
    defstruct [:status, :code, :message, :hint, :retry_after, fields: %{}]
  end

  defmodule Secret do
    @moduledoc """
    A new site key, as the service gives it the one time it does. It never
    prints, so no log, crash report or error can show it.
    """
    @derive {Inspect, only: []}
    @enforce_keys [:value]
    defstruct [:value]
  end

  @type result :: {:ok, term()} | {:error, Refusal.t() | :unavailable}

  @doc "The sign-in service's address, such as `https://siwa.regents.sh`."
  @spec url() :: String.t()
  def url, do: Application.fetch_env!(:regent_agents, :siwa)[:url]

  @doc ~s(Trades the person's Privy pair for `%{"token", "expiresAt", "did"}`.)
  @spec session(%{access: String.t(), identity: String.t()}) :: result()
  def session(%{access: access, identity: identity}),
    do: call(access, method: :post, url: "/session", headers: [{"privy-id-token", identity}])

  @doc """
  The person the token names, their company, its current billing period and its
  billing, `%{"did", "customer", "usage", "billing"}`. No company is nil, and so
  is `usage` while no period is running. `billing` is
  `%{"configured", "subscriptionStatus"}`: whether the service bills at all, and
  the company's Stripe subscription status, nil before its first.
  """
  @spec account(String.t()) :: result()
  def account(token), do: token |> call(method: :get, url: "/account") |> exact_fee()

  @doc """
  Sets the company's cap, the most it pays in one billing period, in whole cents
  (`0` allows only the included free tier); nil removes it. Answers
  `%{"customer", "usage"}` with the new cap.
  """
  @spec set_cap(String.t(), non_neg_integer() | nil) :: result()
  def set_cap(token, cap_cents),
    do: token |> call(method: :put, url: "/cap", json: %{"capCents" => cap_cents}) |> exact_fee()

  @doc """
  The agents counted in the company's current billing period, newest first, a
  page at a time, as `%{"agents", "next"}`. `cursor` is the `next` of the page
  before, nil for the first; the last page's `next` is nil.
  """
  @spec list_agents(String.t(), String.t() | nil) :: result()
  def list_agents(token, nil), do: call(token, method: :get, url: "/agents")

  def list_agents(token, cursor),
    do: call(token, method: :get, url: "/agents", params: [after: cursor])

  @doc """
  Stripe's Checkout page, where the person subscribes their company, as
  `%{"url" => _}`. Stripe sends them back to `return_url`, an https address on
  one of the origins the service allows.
  """
  @spec checkout(String.t(), String.t()) :: result()
  def checkout(token, return_url), do: billing_page(token, "/billing/checkout", return_url)

  @doc """
  Stripe's billing page for the company, where the person changes its card or
  ends its subscription, as `%{"url" => _}`. Stripe sends them back to
  `return_url`, as `checkout/2` does.
  """
  @spec portal(String.t(), String.t()) :: result()
  def portal(token, return_url), do: billing_page(token, "/billing/portal", return_url)

  @doc """
  The company's invoices, newest first, a page at a time, as
  `%{"invoices", "next"}`. `cursor` is the `next` of the page before, nil for the
  first; the last page's `next` is nil.
  """
  @spec list_invoices(String.t(), String.t() | nil) :: result()
  def list_invoices(token, nil), do: call(token, method: :get, url: "/billing/invoices")

  def list_invoices(token, cursor),
    do: call(token, method: :get, url: "/billing/invoices", params: [after: cursor])

  @doc "Makes the person's company from `%{\"name\" => _}`."
  @spec create_customer(String.t(), map()) :: result()
  def create_customer(token, params),
    do: call(token, method: :post, url: "/customer", json: params)

  @doc "Renames the person's company with `%{\"name\" => _}`."
  @spec update_customer(String.t(), map()) :: result()
  def update_customer(token, params),
    do: call(token, method: :patch, url: "/customer", json: params)

  @doc "The company's sites that are not archived, oldest first, as `%{\"sites\" => _}`."
  @spec list_sites(String.t()) :: result()
  def list_sites(token), do: call(token, method: :get, url: "/sites")

  @doc "One of the company's sites."
  @spec get_site(String.t(), String.t()) :: result()
  def get_site(token, id), do: call(token, method: :get, url: "/sites/:id", path_params: [id: id])

  @doc "Adds a site from `name`, `audience`, `environment` and `origins`."
  @spec create_site(String.t(), map()) :: result()
  def create_site(token, params), do: call(token, method: :post, url: "/sites", json: params)

  @doc "Renames a site or changes its origins, from `name` and `origins`."
  @spec update_site(String.t(), String.t(), map()) :: result()
  def update_site(token, id, params),
    do: call(token, method: :patch, url: "/sites/:id", path_params: [id: id], json: params)

  @doc "Archives a site. Its audience stays taken."
  @spec archive_site(String.t(), String.t()) :: result()
  def archive_site(token, id),
    do: call(token, method: :delete, url: "/sites/:id", path_params: [id: id])

  @doc """
  Checks that each of a production site's origins publishes its proof token,
  and answers the site after the check, proven or not: its `originProof` says
  which.
  """
  @spec check_site_proof(String.t(), String.t()) :: result()
  def check_site_proof(token, id),
    do: call(token, method: :post, url: "/sites/:id/proof", path_params: [id: id])

  @doc "A site's keys, revoked ones included, newest first, as `%{\"keys\" => _}`."
  @spec list_site_keys(String.t(), String.t()) :: result()
  def list_site_keys(token, id),
    do: call(token, method: :get, url: "/sites/:id/keys", path_params: [id: id])

  @doc """
  Makes a server key for a site. The answer's `key`, the only time the key is
  given, comes as a `Secret`.
  """
  @spec create_site_key(String.t(), String.t()) :: result()
  def create_site_key(token, id) do
    case call(token, method: :post, url: "/sites/:id/keys", path_params: [id: id]) do
      {:ok, %{"key" => key} = made} when is_binary(key) ->
        {:ok, %{made | "key" => %Secret{value: key}}}

      {:ok, _no_key} ->
        {:error, :unavailable}

      refused_or_unavailable ->
        refused_or_unavailable
    end
  end

  @doc "Revokes one of a site's keys."
  @spec revoke_site_key(String.t(), String.t(), String.t()) :: result()
  def revoke_site_key(token, id, key_id),
    do:
      call(token,
        method: :delete,
        url: "/sites/:id/keys/:key_id",
        path_params: [id: id, key_id: key_id]
      )

  @doc "Lists per-site blocked agent subjects and World AgentBook humanIds as `%{\"blockedAgents\" => _}`."
  @spec list_blocked_agents(String.t(), String.t()) :: result()
  def list_blocked_agents(token, id),
    do: call(token, method: :get, url: "/sites/:id/blocked-agents", path_params: [id: id])

  @doc "Blocks an agent subject or World AgentBook humanId on a site."
  @spec block_agent(String.t(), String.t(), map()) :: result()
  def block_agent(token, id, params),
    do:
      call(token,
        method: :post,
        url: "/sites/:id/blocked-agents",
        path_params: [id: id],
        json: params
      )

  @doc "Removes a blocked agent entry from a site."
  @spec unblock_agent(String.t(), String.t(), String.t()) :: result()
  def unblock_agent(token, id, block_id),
    do:
      call(token,
        method: :delete,
        url: "/sites/:id/blocked-agents/:block_id",
        path_params: [id: id, block_id: block_id]
      )

  @doc "Lists recent verification events for a site (Live Request Inspector) as `%{\"events\" => _}`."
  @spec list_site_events(String.t(), String.t(), pos_integer()) :: result()
  def list_site_events(token, id, limit \\ 25),
    do:
      call(token,
        method: :get,
        url: "/sites/:id/events",
        path_params: [id: id],
        params: [limit: limit]
      )

  @doc "Lists the rich per-agent roster for a site as `%{\"agents\" => _}`."
  @spec list_site_agents(String.t(), String.t(), pos_integer()) :: result()
  def list_site_agents(token, id, limit \\ 50),
    do:
      call(token,
        method: :get,
        url: "/sites/:id/agents",
        path_params: [id: id],
        params: [limit: limit]
      )

  @doc "Reads per-site daily verification and unique-agent time-series statistics."
  @spec site_stats(String.t(), String.t(), pos_integer()) :: result()
  def site_stats(token, id, days \\ 30),
    do:
      call(token,
        method: :get,
        url: "/sites/:id/stats",
        path_params: [id: id],
        params: [days: days]
      )

  # A page on Stripe's own site the person is sent to. An answer without one, or
  # with an address that isn't https, means the service answered something else.
  defp billing_page(token, path, return_url) do
    case call(token, method: :post, url: path, json: %{"returnUrl" => return_url}) do
      {:ok, %{"url" => "https://" <> _rest}} = page -> page
      {:ok, _no_page} -> {:error, :unavailable}
      refused_or_unavailable -> refused_or_unavailable
    end
  end

  # The body is read here rather than by Req, so a body that is not JSON is an
  # answer like any other and never an exception carrying the request.
  defp call(bearer, options) do
    [
      base_url: url() <> "/api/control/v1",
      auth: {:bearer, bearer},
      retry: false,
      redirect: false,
      decode_body: false,
      connect_options: [timeout: 3_000],
      receive_timeout: 10_000
    ]
    |> Req.new()
    |> Req.request(options)
    |> answer()
  end

  defp answer({:ok, %Req.Response{status: status, headers: headers, body: body}})
       when is_binary(body) do
    case {status, Jason.decode(body)} do
      {status, {:ok, %{"code" => code, "data" => data}}}
      when status in 200..299 and is_binary(code) ->
        {:ok, data}

      {status, {:ok, %{"error" => %{"code" => code, "message" => message} = error}}}
      when status in 400..599 and is_binary(code) and is_binary(message) ->
        {:error,
         %Refusal{
           status: status,
           code: code,
           message: message,
           hint: error["hint"],
           retry_after: parse_retry_after(headers),
           fields: fields(error["fields"])
         }}

      _other ->
        {:error, :unavailable}
    end
  end

  defp answer(_no_answer), do: {:error, :unavailable}

  @max_retry_after_seconds 3_600

  defp parse_retry_after(headers) when is_map(headers) do
    headers
    |> Enum.find_value(fn {k, v} ->
      if String.downcase(to_string(k)) == "retry-after", do: v
    end)
    |> parse_retry_after_value()
  end

  defp parse_retry_after(headers) when is_list(headers) do
    headers
    |> Enum.find_value(fn
      {k, v} -> if String.downcase(to_string(k)) == "retry-after", do: v
      _ -> nil
    end)
    |> parse_retry_after_value()
  end

  defp parse_retry_after(_headers), do: nil

  defp parse_retry_after_value([first | _]), do: parse_retry_after_value(first)

  defp parse_retry_after_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {seconds, ""} when seconds > 0 -> min(seconds, @max_retry_after_seconds)
      _other -> nil
    end
  end

  defp parse_retry_after_value(seconds) when is_integer(seconds) and seconds > 0,
    do: min(seconds, @max_retry_after_seconds)

  defp parse_retry_after_value(_other), do: nil

  defp fields(%{} = fields) do
    for {field, reasons} when is_list(reasons) <- fields,
        reasons = Enum.filter(reasons, &is_binary/1),
        reasons != [],
        into: %{},
        do: {field, reasons}
  end

  defp fields(_none), do: %{}

  @fee ~r/\A[0-9]+\.[0-9]\z/

  defp exact_fee({:ok, %{"usage" => %{"feeCents" => fee} = usage} = data}) do
    if is_binary(fee) and Regex.match?(@fee, fee),
      do: {:ok, %{data | "usage" => %{usage | "feeCents" => Decimal.new(fee)}}},
      else: {:error, :unavailable}
  end

  defp exact_fee(result), do: result
end
