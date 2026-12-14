defmodule Regents.Techtree.SkillCheck do
  @moduledoc """
  The Skill Check results `/techtree/skill-check` shows: the bundled example
  (`example/0`, a copy of the check's own example in
  `priv/techtree/public/skill-check/comparison.json`) and a result file kept on
  GitHub (`open/1`).

  `open/1` fetches only an `https` address on `raw.githubusercontent.com` or
  `gist.githubusercontent.com`, with no user part and the default port, through
  `RegentHttp.Public`: one request, no redirects, no retry, at most 5 seconds
  and 1 MB. Anything else is never requested.
  """

  alias Regents.Techtree.SkillCheck.Result

  @hosts ["raw.githubusercontent.com", "gist.githubusercontent.com"]
  @max_bytes 1_000_000
  @timeout_ms 5_000

  @example_path Application.app_dir(:regents, "priv/techtree/public/skill-check/comparison.json")
  @external_resource @example_path
  {:ok, example} = @example_path |> File.read!() |> Jason.decode!() |> Result.parse()
  @example example

  @doc "The bundled example result."
  @spec example() :: Result.t()
  def example, do: @example

  @doc """
  The result kept at `src` with the host it came from; `:not_opened` when the
  address is not allowed or the file could not be fetched, `:not_a_result` when
  it opened but is not a result this page can read.
  """
  @spec open(String.t()) :: {:ok, Result.t(), String.t()} | {:error, :not_opened | :not_a_result}
  def open(src) when is_binary(src) do
    trimmed = String.trim(src)

    with {:ok, host} <- host(trimmed),
         {:ok, body} <- fetch(trimmed) do
      case read(body) do
        {:ok, result} -> {:ok, result, host}
        :error -> {:error, :not_a_result}
      end
    end
  end

  defp host(src) do
    case URI.new(src) do
      {:ok, %URI{scheme: "https", host: host, userinfo: nil, port: 443, path: path}}
      when host in @hosts and is_binary(path) and path != "" and path != "/" ->
        {:ok, host}

      _other ->
        {:error, :not_opened}
    end
  end

  defp fetch(src) do
    case RegentHttp.Public.get(src, max_bytes: @max_bytes, timeout: @timeout_ms) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      _other -> {:error, :not_opened}
    end
  end

  defp read(body) do
    case Jason.decode(body) do
      {:ok, data} -> Result.parse(data)
      {:error, _error} -> :error
    end
  end
end
