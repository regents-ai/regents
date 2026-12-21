defmodule Regents.Techtree.Factory.OrderWebhookWorker do
  @moduledoc """
  Oban worker that posts a signed JSON webhook when a self-serve Techtree Uplift
  order with `runbook.webhook_url` reaches a terminal state (`delivered`,
  `failed`, `cancelled`, `refused`, or `expired`).

  Enforces strict SSRF protections both at intake (`validate_url/1`) and again
  immediately before outbound delivery (public HTTPS only, no credentials in
  URL, no loopback/RFC1918/link-local/metadata IPs, redirects disabled).
  """

  use Oban.Worker,
    queue: :techtree_billing,
    max_attempts: 5,
    unique: [
      period: 3_600,
      keys: [:order_id, :state],
      states: [:available, :scheduled, :executing, :retryable]
    ]

  require Logger

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @status_token_salt "techtree_x402_order_status"

  @terminal_states [:delivered, :failed, :cancelled, :refused, :expired]
  @max_url_length 2048
  @forbidden_hosts ~w(localhost ip6-localhost ip6-loopback metadata.google.internal metadata)

  @doc "Validates an optional buyer-supplied callback URL for terminal order notifications."
  @spec validate_url(term()) :: {:ok, String.t() | nil} | {:error, atom(), String.t(), String.t()}
  def validate_url(nil), do: {:ok, nil}
  def validate_url(""), do: {:ok, nil}

  def validate_url(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    cond do
      trimmed == "" ->
        {:ok, nil}

      String.length(trimmed) > @max_url_length ->
        {:error, :invalid_webhook_url, "webhook_url exceeds #{@max_url_length} characters.",
         "Pass a public https:// callback URL up to #{@max_url_length} characters."}

      true ->
        validate_parsed_uri(URI.parse(trimmed), trimmed)
    end
  end

  def validate_url(_other) do
    {:error, :invalid_webhook_url, "webhook_url must be a public https:// URL string.",
     "Pass a public https:// webhook URL or omit webhook_url."}
  end

  @doc "Enqueues a terminal webhook callback if `order` carries a valid `runbook.webhook_url`."
  @spec enqueue_if_applicable(Order.t()) :: :ok
  def enqueue_if_applicable(%Order{id: id, state: state, runbook: %{webhook_url: url}})
      when state in @terminal_states and is_binary(url) and url != "" do
    _ =
      %{"order_id" => id, "state" => Atom.to_string(state)}
      |> new()
      |> Oban.insert()

    :ok
  end

  def enqueue_if_applicable(_order), do: :ok

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => order_id, "state" => expected_state}}) do
    with {:ok, %Order{} = order} <- Factory.get_bridge_order(order_id, actor: %SystemActor{}),
         url when is_binary(url) and url != "" <- order.runbook && order.runbook.webhook_url,
         {:ok, validated_url} <- validate_url(url),
         :ok <- verify_public_dns(validated_url) do
      deliver_webhook(order, expected_state, validated_url)
    else
      nil ->
        :ok

      {:error, :not_found} ->
        :ok

      {:error, code, _msg, _hint} ->
        Logger.warning("Skipping unsafe Techtree webhook for order #{order_id}: #{code}")
        {:discard, code}

      {:error, :private_network_target} ->
        Logger.warning("Blocked private-network webhook target for order #{order_id}")
        {:discard, :private_network_target}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp deliver_webhook(%Order{} = order, expected_state, url) do
    origin = public_origin()
    token = sign_order_status_token(order)
    api_base = lane_api_base(order.offer)

    body_map = %{
      event: "techtree.order.#{expected_state}",
      order_id: order.id,
      offer: order.offer,
      lane: Atom.to_string(order.lane),
      state: Atom.to_string(order.state),
      verdict: order.staged_verdict,
      delivered_sha256: order.staged_sha256,
      tracking_url: "#{origin}/techtree/track/#{order.id}",
      status_url: "#{origin}#{api_base}/#{order.id}",
      package_download_url:
        if(order.state == :delivered,
          do: "#{origin}#{api_base}/#{order.id}/package",
          else: nil
        ),
      output_fileverse_url: order.output_fileverse_url,
      sent_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    }

    raw_json = Jason.encode!(body_map)

    sig =
      :crypto.mac(:hmac, :sha256, token, raw_json)
      |> Base.encode16(case: :lower)

    req_opts = [
      url: url,
      body: raw_json,
      redirect: false,
      retry: false,
      connect_options: [timeout: 5_000],
      receive_timeout: 10_000,
      headers: [
        {"content-type", "application/json"},
        {"user-agent", "RegentsTechtreeWebhook/1.0"},
        {"x-techtree-event", "techtree.order.#{expected_state}"},
        {"x-techtree-order-id", order.id},
        {"x-techtree-webhook-signature", "sha256=" <> sig}
      ]
    ]

    case Req.post(req_opts) do
      {:ok, %{status: status}} when status in 200..299 ->
        :ok

      {:ok, %{status: status}} when status in [400, 401, 403, 404, 410] ->
        {:discard, {:client_rejected, status}}

      {:ok, %{status: status}} ->
        {:error, {:webhook_http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp validate_parsed_uri(%URI{scheme: "https", host: host, userinfo: nil}, trimmed)
       when is_binary(host) and host != "" do
    down = String.downcase(host)

    cond do
      down in @forbidden_hosts ->
        reject_private_url()

      String.ends_with?(down, ".local") or String.ends_with?(down, ".internal") or
          String.ends_with?(down, ".localhost") ->
        reject_private_url()

      not String.contains?(down, ".") ->
        reject_private_url()

      ip_literal?(down) ->
        reject_private_url()

      true ->
        {:ok, trimmed}
    end
  end

  defp validate_parsed_uri(_, _) do
    {:error, :invalid_webhook_url,
     "webhook_url must use https:// with a public hostname and no embedded credentials.",
     "Pass a public https:// callback URL or omit webhook_url."}
  end

  defp reject_private_url do
    {:error, :invalid_webhook_url,
     "webhook_url must point to a public internet hostname (private, loopback, and raw IP targets are blocked).",
     "Provide a public HTTPS webhook endpoint."}
  end

  defp ip_literal?(host) do
    trimmed = host |> String.trim_leading("[") |> String.trim_trailing("]")
    match?({:ok, _}, :inet.parse_address(String.to_charlist(trimmed)))
  end

  defp verify_public_dns(url) do
    host = url |> URI.parse() |> Map.fetch!(:host) |> String.to_charlist()

    addrs =
      Enum.flat_map([:inet, :inet6], fn family ->
        case :inet.getaddrs(host, family) do
          {:ok, list} -> list
          _ -> []
        end
      end)

    cond do
      addrs == [] -> {:error, :dns_unresolvable}
      Enum.any?(addrs, &private_ip?/1) -> {:error, :private_network_target}
      true -> :ok
    end
  end

  defp private_ip?({10, _, _, _}), do: true
  defp private_ip?({127, _, _, _}), do: true
  defp private_ip?({0, _, _, _}), do: true
  defp private_ip?({169, 254, _, _}), do: true
  defp private_ip?({172, b, _, _}) when b in 16..31, do: true
  defp private_ip?({192, 168, _, _}), do: true
  defp private_ip?({100, b, _, _}) when b in 64..127, do: true
  defp private_ip?({224, _, _, _}), do: true
  defp private_ip?({255, 255, 255, 255}), do: true
  defp private_ip?({0, 0, 0, 0, 0, 0, 0, 0}), do: true
  defp private_ip?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp private_ip?({a, _, _, _, _, _, _, _}) when Bitwise.band(a, 0xFE00) == 0xFC00, do: true
  defp private_ip?({a, _, _, _, _, _, _, _}) when Bitwise.band(a, 0xFFC0) == 0xFE80, do: true
  defp private_ip?({a, _, _, _, _, _, _, _}) when Bitwise.band(a, 0xFF00) == 0xFF00, do: true

  defp private_ip?({0, 0, 0, 0, 0, 0xFFFF, hi, lo}) do
    private_ip?(
      {Bitwise.bsr(hi, 8), Bitwise.band(hi, 255), Bitwise.bsr(lo, 8), Bitwise.band(lo, 255)}
    )
  end

  defp private_ip?(_), do: false

  defp public_origin do
    endpoint_cfg = Application.get_env(:regents, :"Elixir.RegentsWeb.Endpoint", [])
    url_cfg = Keyword.get(endpoint_cfg, :url, [])
    scheme = Keyword.get(url_cfg, :scheme, "https")
    host = Keyword.get(url_cfg, :host) || System.get_env("PHX_HOST") || "regents.sh"
    port = Keyword.get(url_cfg, :port)

    case {scheme, port} do
      {"https", 443} -> "https://#{host}"
      {"https", nil} -> "https://#{host}"
      {"http", 80} -> "http://#{host}"
      {"http", nil} -> "http://#{host}"
      {s, p} -> "#{s}://#{host}:#{p}"
    end
  end

  defp sign_order_status_token(%Order{id: id, payer_wallet: payer})
       when is_binary(payer) and payer != "" do
    secret =
      Application.get_env(:regents, :"Elixir.RegentsWeb.Endpoint", [])
      |> Keyword.get(:secret_key_base, id)

    Phoenix.Token.sign(secret, @status_token_salt, %{order_id: id, payer_wallet: payer})
  end

  defp sign_order_status_token(%Order{id: id, stripe_checkout_session_id: sid}) do
    subject = if is_binary(sid) and sid != "", do: "stripe:" <> sid, else: "order:" <> id

    secret =
      Application.get_env(:regents, :"Elixir.RegentsWeb.Endpoint", [])
      |> Keyword.get(:secret_key_base, id)

    Phoenix.Token.sign(secret, @status_token_salt, %{order_id: id, subject: subject})
  end

  defp lane_api_base("environments-uplift-v1"), do: "/api/v1/techtree/environments/uplift"
  defp lane_api_base("personal-agent-bench-v1"), do: "/api/v1/techtree/agent-bench"
  defp lane_api_base("trace-autofa-v1"), do: "/api/v1/techtree/trace-diagnosis"
  defp lane_api_base("codebase-rl-v1"), do: "/api/v1/techtree/codebase-rl"
  defp lane_api_base(_other), do: "/api/v1/techtree/skills/uplift"
end
