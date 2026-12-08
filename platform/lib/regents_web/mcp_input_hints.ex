defmodule RegentsWeb.McpInputHints do
  @moduledoc """
  Shared, fuzz-safe self-correcting input hints for Hosted MCP tools across all
  Regents products (`Patchbay`, `Keyfleet`, `Autolaunch`, `Techtree`, and core `Regents`).

  Every key preview is strictly bounded in key count and byte length with ASCII control
  characters stripped so hostile or oversized inputs are never reflected verbatim.
  """

  @max_preview_keys 8
  @max_preview_key_bytes 48

  @doc "Returns true when `args` is a non-empty map missing the required `\"input\"` envelope."
  @spec unwrapped_args?(term()) :: boolean()
  def unwrapped_args?(args) when is_map(args),
    do: map_size(args) > 0 and not Map.has_key?(args, "input")

  def unwrapped_args?(_args), do: false

  @doc "Builds a bounded, self-correcting hint telling the caller to wrap top-level keys inside `\"input\"`."
  @spec unwrapped_hint(atom() | String.t(), map()) :: String.t()
  def unwrapped_hint(action, args) when is_map(args) do
    keys = args |> Map.keys() |> preview_key_list()

    ~s[Hosted MCP wraps tool fields inside "input": pass {"input": {#{keys}}} ] <>
      "matching the tool's inputSchema for #{action}."
  end

  @doc "Formats a sorted, sanitized, length-bounded preview of map keys for error hints."
  @spec preview_key_list([term()]) :: String.t()
  def preview_key_list(keys) when is_list(keys) do
    {shown, overflow} =
      keys
      |> Enum.map(&sanitize_key/1)
      |> Enum.sort()
      |> Enum.split(@max_preview_keys)

    case overflow do
      [] -> Enum.join(shown, ", ")
      more -> Enum.join(shown, ", ") <> ", ... (+#{length(more)} more)"
    end
  end

  defp sanitize_key(key) when is_binary(key) do
    key
    |> String.replace(~r/[\x00-\x1f\x7f]/u, "")
    |> String.slice(0, @max_preview_key_bytes)
  end

  defp sanitize_key(key), do: key |> inspect() |> sanitize_key()
end
