defmodule RegentsWeb.McpToolHints do
  @moduledoc """
  Client hints for hosted tools. Each Ash tool declares its own effect.
  A repeatable write can still be destructive, and any tool can reach outside the site.
  """

  @spec tool_hints(:read | :once | :repeatable | :remove, keyword()) :: keyword()
  def tool_hints(kind, opts \\ []) do
    [
      read_only_hint: kind == :read,
      idempotent_hint: kind in [:read, :repeatable],
      destructive_hint: kind == :remove or opts[:destructive] == true,
      open_world_hint: opts[:open_world] == true
    ]
  end
end
