defmodule Regents.Autolaunch.Stocks.GeckoTerminal do
  @moduledoc false
  @api "https://api.geckoterminal.com/api/v2"

  @networks %{
    8453 => {"base", "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"},
    4663 => {"robinhood", "0x5fc5360d0400a0fd4f2af552add042d716f1d168"}
  }

  def chain_ids, do: Map.keys(@networks)
  def network(chain_id), do: Map.fetch!(@networks, chain_id)

  def pair(%{"relationships" => relationships}) do
    ~w(base_token quote_token)
    |> Enum.map(fn side ->
      relationships |> get_in([side, "data", "id"]) |> to_string() |> String.downcase()
    end)
    |> Enum.sort()
  end

  def pair(_pool), do: nil

  def get(path) do
    read(path,
      retry: :transient,
      retry_delay: &(&1 * 30_000 + 30_000),
      max_retries: 2,
      retry_log_level: false
    )
  end

  def get_once(path), do: read(path, retry: false)

  defp read(path, retry) do
    case Req.get(
           @api <> path,
           [
             headers: [accept: "application/json"],
             redirect: false,
             connect_options: [timeout: 5_000],
             receive_timeout: 15_000
           ] ++ retry
         ) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:status, status}}
      {:error, exception} -> {:error, Exception.message(exception)}
    end
  end
end
