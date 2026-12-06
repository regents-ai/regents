defmodule RegentsWeb.Autolaunch.Live.Agents do
  @moduledoc false
  import Phoenix.LiveView, only: [attach_hook: 4, connected?: 1]

  def on_mount(:agents, _params, _session, socket) do
    {:cont,
     socket
     |> listen()
     |> attach_hook(:agents_changed, :handle_info, fn
       :agents_changed, socket -> {:halt, socket}
       _message, socket -> {:cont, socket}
     end)}
  end

  defp listen(socket) do
    with true <- connected?(socket),
         {:human, account} <- socket.assigns.access_context.principal do
      Phoenix.PubSub.subscribe(Regents.PubSub, RegentAgents.topic(account.privy_user_id))
    end

    socket
  end
end
