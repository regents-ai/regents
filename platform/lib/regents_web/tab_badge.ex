defmodule RegentsWeb.TabBadge do
  @moduledoc """
  Pushes dynamic unread notification updates (`(1) Keyfleet · App`, etc.)
  to the active browser tab via LiveView events handled by `tab_notifications.ts`.
  """

  import Phoenix.LiveView, only: [connected?: 1, push_event: 3]

  @doc "Sets an explicit persistent unread notification count (`0` clears)."
  @spec set_unread(Phoenix.LiveView.Socket.t(), non_neg_integer()) :: Phoenix.LiveView.Socket.t()
  def set_unread(socket, count) when is_integer(count) do
    if connected?(socket),
      do: push_event(socket, "tab_unread", %{count: max(count, 0)}),
      else: socket
  end

  @doc """
  Signals a new unread notification for this tab. Increments the `(N) ` prefix
  automatically when the tab is in the background (or unconditionally when
  `force: true` is given).
  """
  @spec notify(Phoenix.LiveView.Socket.t(), keyword()) :: Phoenix.LiveView.Socket.t()
  def notify(socket, opts \\ []) do
    if connected?(socket) do
      payload =
        %{delta: max(Keyword.get(opts, :delta, 1), 1)}
        |> maybe_put(:reason, Keyword.get(opts, :reason))
        |> maybe_put(:force, if(Keyword.get(opts, :force, false), do: true))

      push_event(socket, "tab_notify", payload)
    else
      socket
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
