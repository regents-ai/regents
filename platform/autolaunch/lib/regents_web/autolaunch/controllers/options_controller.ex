defmodule RegentsWeb.Autolaunch.OptionsController do
  @moduledoc false
  use RegentsWeb, :controller

  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Options
  alias Regents.Autolaunch.Options.Config
  alias RegentsWeb.Autolaunch.ApiError

  @markets_query %{
    "chain_id" => :integer,
    "token_address" => :string,
    "side" => :string,
    "expiry_s" => :integer,
    "venue" => :string,
    "include_retired" => :boolean,
    "cursor" => :string,
    "limit" => :integer
  }

  @positions_query %{
    "wallet" => :string,
    "venue" => :string,
    "include_retired" => :boolean
  }

  @preview_keys ~w(
    intent underlying amount strike_usdc_per_underlying chain_id underlying_decimals
    expiry_s exercise_deadline_s redemption_fee_bps venue indication_per_collateral_unit
    gross_premium_usdc multiplier
  )

  @degraded_statuses [:stale, :unavailable, "stale", "unavailable"]

  def markets(conn, params) do
    with_enabled(conn, fn -> run_markets(conn, params) end)
  end

  def preview(conn, _params) do
    with_enabled(conn, fn -> run_preview(conn, conn.body_params) end)
  end

  def my_positions(conn, params) do
    with_enabled(conn, fn -> run_my_positions(conn, params) end)
  end

  def agent_positions(conn, params) do
    with_enabled(conn, fn -> run_positions(conn, params, conn.assigns.actor) end)
  end

  defp run_markets(conn, params) do
    case parse_query(params, @markets_query) do
      {:ok, parsed} ->
        send_markets(conn, Options.options_markets(parsed, actor: public_or_actor(conn)))

      {:error, message, field} ->
        invalid_request(conn, message, field)
    end
  end

  defp run_preview(conn, body) when is_map(body) and not is_struct(body) do
    case Enum.find(Map.keys(body), &(&1 not in @preview_keys)) do
      nil ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> send_result(Options.options_preview(body, actor: public_or_actor(conn)))

      unknown ->
        invalid_request(conn, "Unknown body field.", field_name(unknown))
    end
  end

  defp run_preview(conn, _body),
    do: invalid_request(conn, "Request body must be a JSON object.")

  defp run_my_positions(%{assigns: %{current_human_account: %{id: id}}} = conn, params),
    do: run_positions(conn, params, %Human{human_account_id: id})

  defp run_my_positions(conn, _params) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> ApiError.send(
      :unauthorized,
      "authentication_required",
      "Nobody is signed in on this site in this browser."
    )
  end

  defp run_positions(conn, params, actor) do
    case parse_query(params, @positions_query) do
      {:ok, parsed} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> send_result(Options.options_positions(parsed, actor: actor))

      {:error, message, field} ->
        invalid_request(conn, message, field)
    end
  end

  defp with_enabled(conn, fun) do
    if Config.enabled?() do
      fun.()
    else
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_status(:not_found)
      |> json(%{
        error: %{
          code: "options_disabled",
          message: "Autolaunch Options is currently disabled.",
          hint: "Check /autolaunch/capabilities.json for available features.",
          retryable: false
        }
      })
    end
  end

  defp send_markets(conn, {:ok, result}) do
    conn
    |> put_resp_header("cache-control", markets_cache_control(result))
    |> json(%{data: result})
  end

  defp send_markets(conn, {:error, error}), do: send_error(conn, error)

  defp send_result(conn, {:ok, result}), do: json(conn, %{data: result})
  defp send_result(conn, {:error, error}), do: send_error(conn, error)

  defp send_error(conn, error) do
    err = Options.extract_error(error)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(err.status)
    |> json(%{
      error: %{
        code: err.code,
        message: err.message,
        hint: err.hint,
        field: err.field,
        retryable: err.retryable,
        source_time: err.source_time
      }
    })
  end

  defp invalid_request(conn, message, field \\ nil) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(:unprocessable_entity)
    |> json(%{
      error: %{
        code: "invalid_request",
        message: message,
        hint: "Check the accepted fields and types in /autolaunch/openapi.json.",
        field: field,
        retryable: false,
        source_time: nil
      }
    })
  end

  defp markets_cache_control(%{partial: true}), do: "no-store"

  defp markets_cache_control(result) when is_map(result) do
    # A new HTTP cache lifetime would extend an upstream indication's age.
    live_prices = Enum.any?(result.markets, &(&1[:indicative_bid] || &1[:indicative_ask]))
    if live_prices or degraded_venues?(result.venues), do: "no-store", else: "public, max-age=15"
  end

  defp degraded_venues?(venues) when is_map(venues),
    do: venues |> Map.values() |> Enum.any?(&degraded_venue?/1)

  defp degraded_venues?(venues) when is_list(venues),
    do: Enum.any?(venues, &degraded_venue?/1)

  defp degraded_venues?(_venues), do: false

  defp degraded_venue?(%{status: status}), do: status in @degraded_statuses
  defp degraded_venue?(%{"status" => status}), do: status in @degraded_statuses
  defp degraded_venue?(status), do: status in @degraded_statuses

  defp parse_query(params, spec) when is_map(params) and not is_struct(params) do
    params |> Map.to_list() |> parse_entries(spec, %{})
  end

  defp parse_query(_params, _spec),
    do: {:error, "Query parameters must be key-value pairs.", nil}

  defp parse_entries([], _spec, acc), do: {:ok, acc}

  defp parse_entries([{key, raw} | rest], spec, acc) do
    with {:ok, kind} <- fetch_kind(spec, key),
         {:ok, value} <- parse_value(kind, raw, key) do
      parse_entries(rest, spec, Map.put(acc, key, value))
    end
  end

  defp fetch_kind(spec, key) do
    case Map.fetch(spec, key) do
      {:ok, kind} -> {:ok, kind}
      :error -> {:error, "Unknown parameter.", field_name(key)}
    end
  end

  defp parse_value(:string, value, _key) when is_binary(value), do: {:ok, value}
  defp parse_value(:string, _value, key), do: {:error, "#{key} must be a string.", key}

  defp parse_value(:integer, value, key) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> {:ok, int}
      _other -> {:error, "#{key} must be an integer.", key}
    end
  end

  defp parse_value(:integer, _value, key), do: {:error, "#{key} must be an integer.", key}

  defp parse_value(:boolean, "true", _key), do: {:ok, true}
  defp parse_value(:boolean, "false", _key), do: {:ok, false}

  defp parse_value(:boolean, _value, key),
    do: {:error, "#{key} must be true or false.", key}

  defp field_name(key) when is_binary(key), do: key
  defp field_name(_key), do: nil

  defp public_or_actor(conn),
    do: conn.assigns[:agent] || conn.assigns[:human] || %{role: :public}
end
