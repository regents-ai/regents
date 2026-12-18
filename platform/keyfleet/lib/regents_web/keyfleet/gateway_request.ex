defmodule RegentsWeb.Keyfleet.GatewayRequest do
  @moduledoc "Shared request handling on the private notebook and Git hosts."
  import Plug.Conn
  @behaviour Siwa.AgentAuthPlug.Hooks

  @impl true
  defdelegate before_verify(conn, headers), to: RegentAgents.HTTP.Hooks

  # The store and an open notebook depend on the verified wallet and receipt lifetime.
  # Keep Keyfleet's envelope requirements before resolving the Regents pairing.
  @impl true
  def accept(conn, data, context) do
    with %{
           "walletAddress" => wallet,
           "keyId" => wallet,
           "chainId" => chain,
           "principal" => %{"wallet_address" => wallet, "chain_id" => chain},
           "verificationMethod" => method,
           "receiptExpiresAt" => expiry,
           "requiredHeaders" => headers,
           "requiredCoveredComponents" => required,
           "coveredComponents" => covered
         }
         when method in ~w(eoa_recovery erc1271 erc6492) and is_binary(expiry) and
                is_list(headers) and is_list(required) and is_list(covered) <- data,
         {:ok, _, _} <- DateTime.from_iso8601(expiry) do
      RegentAgents.HTTP.Hooks.accept(conn, data, context)
    else
      _ -> {:error, %{source: :regent_agents, reason: :invalid_principal}}
    end
  end

  @impl true
  def deny(conn, failure) do
    {status, code} =
      case failure do
        %{reason: reason} when reason in [:agent_not_paired, :person_not_here] ->
          {403, "agent_not_paired"}

        %{reason: :agent_unavailable} ->
          {503, "pairing_unavailable"}

        %{reason: :siwa_request_failed} ->
          {503, "siwa_request_failed"}

        %{siwa_status: status} when status in 400..599 ->
          {status, "unauthorized"}

        _ ->
          {401, "unauthorized"}
      end

    if conn.host == Regents.Keyfleet.Code.config()[:host] do
      %{error: error} = RegentsWeb.Keyfleet.Refusal.body(code)

      conn
      |> put_resp_content_type("text/plain")
      |> send_resp(status, error.message <> "\n" <> error.hint <> "\n")
      |> halt()
    else
      conn |> RegentsWeb.Keyfleet.Refusal.json(status, code) |> halt()
    end
  end

  def limit(conn) do
    policy =
      RegentAgentAccess.RateLimit.init(
        policy: "keyfleet",
        limit: 120,
        window: 60,
        admit: &Regents.RateLimiter.admit/3,
        key: &RegentsWeb.ClientAddress.key/1
      )

    RegentAgentAccess.RateLimit.call(conn, policy)
  end

  def authenticate(conn, opts) do
    conn
    |> put_private(:paired_agent_proof, Keyword.merge(opts, query: :signed, hooks: __MODULE__))
    |> RegentsWeb.Account.PairedAgent.call(:paired)
  end

  @doc """
  Whether `conn` is signed: it carries `x-siwa-signature` or
  `x-siwa-signature-input`. Any other signed header alone, a `content-digest`
  included, leaves a request unsigned.
  """
  def signed?(conn) do
    signature = [Siwa.Contract.signature_header(), Siwa.Contract.signature_input_header()]
    Enum.any?(conn.req_headers, fn {name, _value} -> name in signature end)
  end

  @doc """
  Reads a body with the shared SIWA reader, which keeps the exact bytes in
  `conn.assigns.raw_body`, for a signature to be checked against them or for
  a call to be decoded only once its caller is known
  (`RegentsWeb.Keyfleet.Plugs.NotebookGateway`): `{:ok, body, conn}` for a body of at
  most `limit` bytes however it arrives, `{:more, partial, conn}` for a longer
  one, or `{:error, reason}`.

  A read asks for one byte past `limit`. A body sent in chunks that fills a
  read exactly comes back unfinished, so a read of `limit` bytes can't tell a
  body of exactly the limit from a longer one. Over HTTP/2 one frame can carry
  more than a read asks for, which the shared reader refuses by raising: that
  body is longer too, and `partial` is empty.
  """
  def read_signed(conn, options, limit) do
    case Siwa.AgentAuthPlug.read_body(conn, options, limit + 1) do
      {:ok, body, conn} when byte_size(body) > limit -> {:more, body, conn}
      read -> read
    end
  rescue
    Plug.Parsers.RequestTooLargeError -> {:more, "", conn}
  end
end
