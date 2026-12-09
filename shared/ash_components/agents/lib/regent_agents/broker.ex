defmodule RegentAgents.Broker do
  @moduledoc """
  Sends a signed agent request to the SIWA service to be verified, for this
  site's audience, from `config :regent_agents, siwa: [url: ..., audience: ...]`.
  """
  @behaviour Siwa.AgentAuthPlug.Client

  @impl true
  def verify_http_request(payload, audience: audience) do
    if valid_utf8_term?(payload) do
      case {configured_string(Keyword.get(config(), :url)), configured_string(audience)} do
        {{:ok, base_url}, {:ok, configured_audience}} ->
          Siwa.AgentAuthPlug.BrokerClient.verify_http_request(payload,
            http: __MODULE__,
            base_url: base_url,
            audience: configured_audience,
            connect_timeout_ms: 2_000,
            receive_timeout_ms: 5_000
          )

        _unconfigured ->
          {:error, :siwa_not_configured}
      end
    else
      {:error, %{reason: :malformed_utf8, source: :siwa_plug}}
    end
  end

  @doc false
  @spec valid_utf8_term?(term()) :: boolean()
  def valid_utf8_term?(value) when is_binary(value), do: String.valid?(value)

  def valid_utf8_term?(value) when is_map(value) do
    Enum.all?(value, fn {k, v} -> valid_utf8_term?(k) and valid_utf8_term?(v) end)
  end

  def valid_utf8_term?(value) when is_list(value), do: Enum.all?(value, &valid_utf8_term?/1)
  def valid_utf8_term?(_value), do: true

  @doc "This site's SIWA audience."
  @spec audience() :: String.t() | nil
  def audience, do: Keyword.get(config(), :audience)

  # Every request to the SIWA service goes through here. Verification spends
  # replay state and the activity read carries this site's key, so neither
  # retries nor follows a redirect.
  @doc false
  def request(options) do
    options
    |> Keyword.merge(Application.get_env(:regent_agents, :req_options, []))
    |> Keyword.merge(retry: false, redirect: false)
    |> Req.request()
  end

  defp configured_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> :error
      trimmed -> {:ok, trimmed}
    end
  end

  defp configured_string(_value), do: :error

  defp config, do: Application.get_env(:regent_agents, :siwa, [])
end
