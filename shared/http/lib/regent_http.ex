defmodule RegentHttp do
  @moduledoc """
  Shared Req HTTP client conventions for Regent Elixir apps.

  Every request gets a default receive timeout and connect timeout, emits a
  `[:regent_http, :request]` telemetry event, and error formatting redacts
  bearer tokens, Stripe-style secret keys, Anthropic API keys, and authorization
  header values.
  """

  @default_receive_timeout 15_000
  @default_connect_options [timeout: 5_000]
  @default_retry_base_ms 30_000
  @default_max_retry_after_ms 120_000

  @doc """
  Parses an HTTP `Retry-After` header (integer seconds or HTTP-date) into
  milliseconds, clamped to `[0, max_ms]`. Returns `nil` when absent or
  malformed without raising.
  """
  @spec retry_after_ms(Req.Response.t(), keyword()) :: non_neg_integer() | nil
  def retry_after_ms(%Req.Response{} = response, opts \\ []) do
    max_ms = Keyword.get(opts, :max_ms, @default_max_retry_after_ms)

    case Req.Response.get_header(response, "retry-after") do
      [value | _] -> parse_retry_after_ms(String.trim(value), max_ms)
      [] -> nil
    end
  end

  @doc """
  Builds a 2-arity `Req` `:retry` function for transient failures (`408`, `429`,
  `500`, `502`, `503`, `504`, and transport `:timeout` / `:econnrefused` /
  `:closed`). Honors `Retry-After` on `429`/`503` (clamped to `:max_ms`) and
  falls back to linear backoff `(retry_count + 1) * base_ms`.

  Options:
  - `:base_ms` — fallback retry base delay in ms (default `30_000`)
  - `:max_ms` — maximum honored `Retry-After` delay in ms (default `120_000`)
  - `:on_rate_limit` — optional 1-arity callback invoked with `delay_ms` on `429`/`503`
  """
  @spec transient_retry(keyword()) :: (Req.Request.t(), Req.Response.t() | Exception.t() ->
                                         {:delay, non_neg_integer()} | false)
  def transient_retry(opts \\ []) do
    config = %{
      base_ms: Keyword.get(opts, :base_ms, @default_retry_base_ms),
      max_ms: Keyword.get(opts, :max_ms, @default_max_retry_after_ms),
      on_rate_limit: Keyword.get(opts, :on_rate_limit)
    }

    &retry_decision(&1, &2, config)
  end

  @doc """
  Performs an HTTP request with the shared timeout defaults.

  Accepts the same options as `Req.request/1`. `:receive_timeout` and
  `:connect_options` are filled in when absent.
  """
  @spec request(keyword()) :: {:ok, Req.Response.t()} | {:error, term()}
  def request(opts) when is_list(opts) do
    started_at = System.monotonic_time()
    normalized_opts = normalize_opts(opts)

    result =
      with {:ok, _started} <- Application.ensure_all_started(:req) do
        Req.request(normalized_opts)
      end

    :telemetry.execute(
      [:regent_http, :request],
      %{duration: System.monotonic_time() - started_at},
      %{
        method: normalized_opts[:method],
        host: request_host(normalized_opts[:url]),
        result: result_status(result)
      }
    )

    result
  end

  @doc "GET `url` via `request/1`."
  @spec get(String.t() | URI.t(), keyword()) :: {:ok, Req.Response.t()} | {:error, term()}
  def get(url, opts \\ []), do: request([method: :get, url: url] ++ opts)

  @doc "POST to `url` via `request/1`."
  @spec post(String.t() | URI.t(), keyword()) :: {:ok, Req.Response.t()} | {:error, term()}
  def post(url, opts \\ []), do: request([method: :post, url: url] ++ opts)

  @doc """
  Renders an error as a log-safe string with secrets redacted.
  """
  @spec format_error(term()) :: String.t()
  def format_error(%{__exception__: true} = error), do: error |> Exception.message() |> redact()
  def format_error({_kind, message}) when is_binary(message), do: redact(message)
  def format_error(error), do: error |> inspect() |> redact()

  @doc """
  Redacts bearer tokens, Stripe-style keys, Anthropic keys, and api-key/authorization header
  values from a binary. Non-binaries pass through unchanged.
  """
  @spec redact(term()) :: term()
  def redact(value) when is_binary(value) do
    value
    |> String.replace(~r/Bearer\s+[A-Za-z0-9._~+\/=-]+/i, "Bearer [redacted]")
    |> String.replace(~r/(sk|pk|rk)_(live|test)_[A-Za-z0-9_]+/, "\\1_\\2_[redacted]")
    |> String.replace(~r/sk-ant-[A-Za-z0-9_-]+/, "sk-ant-[redacted]")
    |> String.replace(~r/(x-api-key["':\s=>]+)[^,\]\}\s]+/i, "\\1[redacted]")
    |> String.replace(~r/(authorization["':\s=>]+)[^,\]\}]+/i, "\\1[redacted]")
  end

  def redact(value), do: value

  defp normalize_opts(opts) do
    opts
    |> Keyword.put_new(:receive_timeout, @default_receive_timeout)
    |> Keyword.put_new(:connect_options, @default_connect_options)
  end

  defp request_host(%URI{host: host}), do: host

  defp request_host(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) -> host
      _uri -> "unknown"
    end
  end

  defp request_host(_url), do: "unknown"

  defp result_status({:ok, %{status: status}}), do: status
  defp result_status({:error, _reason}), do: :error

  defp retry_decision(request, %Req.Response{status: status} = response, config)
       when status in [429, 503] do
    delay =
      retry_after_ms(response, max_ms: config.max_ms) || fallback_delay(request, config.base_ms)

    if is_function(config.on_rate_limit, 1), do: config.on_rate_limit.(delay)
    {:delay, delay}
  end

  defp retry_decision(request, %Req.Response{status: status}, config)
       when status in [408, 500, 502, 504] do
    {:delay, fallback_delay(request, config.base_ms)}
  end

  defp retry_decision(request, %Req.TransportError{reason: reason}, config)
       when reason in [:timeout, :econnrefused, :closed] do
    {:delay, fallback_delay(request, config.base_ms)}
  end

  defp retry_decision(_request, _other, _config), do: false

  defp fallback_delay(request, base_ms) do
    retry_count = Req.Request.get_private(request, :req_retry_count, 0)
    (retry_count + 1) * base_ms
  end

  defp parse_retry_after_ms(value, max_ms) do
    case Integer.parse(value) do
      {seconds, ""} when seconds >= 0 ->
        min(:timer.seconds(seconds), max_ms)

      _not_integer ->
        parse_http_date_ms(value, max_ms)
    end
  end

  defp parse_http_date_ms(value, max_ms) do
    value
    |> Req.Utils.parse_http_date!()
    |> DateTime.diff(DateTime.utc_now(), :millisecond)
    |> max(0)
    |> min(max_ms)
  rescue
    ArgumentError -> nil
  end
end
