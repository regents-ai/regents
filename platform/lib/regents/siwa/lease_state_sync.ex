defmodule Regents.Siwa.LeaseStateSync do
  @moduledoc """
  Fetches the live SIWA site trust-policy and denylist snapshot from
  `GET /api/shared/siwa/lease-state`, persists it through the
  `Regents.Siwa.SiteLeasePolicy` Ash resource, and immediately refreshes the
  local ETS read-lease verifier (`Regents.Siwa.LocalReadVerifier`).
  """

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Siwa
  alias Regents.Siwa.LocalReadVerifier

  require Logger

  @timeout_ms 5_000
  @retry_base_ms 250
  @retry_max_ms 2_000
  @max_retries 2

  @doc """
  AshOban scheduled-action entry point (`SiteLeasePolicy` `:sync_all`).
  Returns `:ok` when no server key is configured so dev/test environments
  without `SIWA_SERVER_KEY` remain quiet and fail closed.
  """
  @spec run(Ash.ActionInput.t(), map()) :: :ok | {:error, term()}
  def run(_input, _context) do
    configured_targets() |> sync_targets()
  end

  defp sync_targets([]), do: :ok

  defp sync_targets(targets) do
    Enum.reduce_while(targets, :ok, &sync_one_target/2)
  end

  defp sync_one_target(target, :ok) do
    case sync_target(target) do
      {:ok, _record} -> {:cont, :ok}
      {:error, reason} -> {:halt, {:error, reason}}
    end
  end

  @doc """
  Syncs one `{url, server_key}` target (injectable `:http_get` option for tests).
  """
  @spec sync_target(map(), keyword()) :: {:ok, Ash.Resource.record()} | {:error, term()}
  def sync_target(%{url: base_url, server_key: server_key}, opts \\ [])
      when is_binary(base_url) and is_binary(server_key) do
    http_get = Keyword.get(opts, :http_get, &default_http_get/2)
    endpoint = String.trim_trailing(base_url, "/") <> "/api/shared/siwa/lease-state"

    with {:ok, %{"data" => data}} when is_map(data) <- http_get.(endpoint, server_key),
         {:ok, attrs} <- build_attrs(data),
         {:ok, record} <- Siwa.upsert_site_lease_policy(attrs, actor: %SystemActor{}) do
      LocalReadVerifier.put_policy_snapshot(record)

      if Process.whereis(Regents.PubSub) do
        Phoenix.PubSub.broadcast(
          Regents.PubSub,
          LocalReadVerifier.policy_topic(),
          {:siwa_policy_snapshot, record}
        )
      end

      {:ok, record}
    else
      {:error, reason} = err ->
        Logger.warning("SIWA lease-state sync failed: #{RegentHttp.format_error(reason)}")
        err

      other ->
        Logger.warning("SIWA lease-state sync returned unexpected payload: #{inspect(other)}")
        {:error, :unexpected_lease_state_response}
    end
  end

  defp configured_targets do
    siwa_cfg = Application.get_env(:regent_agents, :siwa, [])
    base_url = Keyword.get(siwa_cfg, :url)

    server_key =
      Keyword.get(siwa_cfg, :server_key) ||
        System.get_env("SIWA_SERVER_KEY")

    if is_binary(base_url) and base_url != "" and is_binary(server_key) and server_key != "" do
      [%{url: base_url, server_key: server_key}]
    else
      []
    end
  end

  defp default_http_get(url, server_key) do
    case RegentHttp.get(url, default_http_opts(server_key)) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        {:ok, body}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc false
  @spec default_http_opts(String.t()) :: keyword()
  def default_http_opts(server_key) when is_binary(server_key) do
    [
      headers: [
        {"authorization", "Bearer " <> server_key},
        {"accept", "application/json"}
      ],
      receive_timeout: @timeout_ms,
      retry: RegentHttp.transient_retry(base_ms: @retry_base_ms, max_ms: @retry_max_ms),
      max_retries: @max_retries,
      retry_log_level: false
    ]
  end

  defp build_attrs(data) do
    policies = Map.get(data, "policies") || %{}

    with audience when is_binary(audience) and audience != "" <- data["audience"],
         site_id when is_binary(site_id) and site_id != "" <- data["siteId"],
         policy_version when is_binary(policy_version) and policy_version != "" <-
           data["policyVersion"],
         {:ok, synced_at} <- parse_synced_at(data["syncedAt"]) do
      lease_seconds =
        case data["leaseSeconds"] do
          n when is_integer(n) and n > 0 -> min(n, 60)
          _ -> 60
        end

      {:ok,
       %{
         audience: audience,
         site_id: site_id,
         policy_version: policy_version,
         require_pq_hybrid: policies["requirePqHybrid"] == true,
         require_agent_book: policies["requireAgentBook"] == true,
         require_erc8004: policies["requireErc8004"] == true,
         blocked_subjects: List.wrap(data["blockedSubjects"]),
         blocked_humans: List.wrap(data["blockedHumans"]),
         origins: List.wrap(data["origins"]),
         lease_seconds: lease_seconds,
         synced_at: synced_at
       }}
    else
      _ -> {:error, :invalid_lease_state_payload}
    end
  end

  defp parse_synced_at(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, _offset} -> {:ok, dt}
      _ -> {:ok, DateTime.utc_now()}
    end
  end

  defp parse_synced_at(_), do: {:ok, DateTime.utc_now()}
end
