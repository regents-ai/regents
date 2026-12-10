defmodule RegentsWeb.Autolaunch.LaunchBuilderLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias RegentsWeb.Autolaunch.Components.CreateForm
  alias RegentsWeb.Autolaunch.LaunchBuilder.{Memestock, Revstake}

  def mount(params, _session, socket) do
    mode = mode_from_socket(socket)
    {:ok, socket} = init_mode(mode, params, socket)
    {:ok, assign(socket, :launch_mode, mode)}
  end

  def handle_params(params, _uri, socket) do
    mode = mode_from_socket(socket)

    if socket.assigns[:launch_mode] == mode do
      {:noreply, socket}
    else
      socket =
        socket
        |> cancel_async(:market)
        |> cancel_async(:treasury_check)
        |> cancel_async(:launches_paused)
        |> cancel_async(:regent_rate)

      {:ok, socket} = init_mode(mode, params, socket)
      {:noreply, assign(socket, :launch_mode, mode)}
    end
  end

  def handle_event(event, params, %{assigns: %{launch_mode: :revstake}} = socket),
    do: Revstake.handle_event(event, params, socket)

  def handle_event(event, params, socket),
    do: Memestock.handle_event(event, params, socket)

  def handle_info(msg, %{assigns: %{launch_mode: :revstake}} = socket),
    do: Revstake.handle_info(msg, socket)

  def handle_info(msg, socket),
    do: Memestock.handle_info(msg, socket)

  def handle_async(:market, res, %{assigns: %{launch_mode: :memestock}} = socket),
    do: Memestock.handle_async(:market, res, socket)

  def handle_async(:treasury_check, res, %{assigns: %{launch_mode: :revstake}} = socket),
    do: Revstake.handle_async(:treasury_check, res, socket)

  def handle_async(:launches_paused, res, socket),
    do: CreateForm.handle_paused_async(res, socket)

  def handle_async(_, _, socket), do: {:noreply, socket}

  def render(%{launch_mode: :revstake} = assigns), do: Revstake.render(assigns)
  def render(assigns), do: Memestock.render(assigns)

  defp mode_from_socket(%{assigns: %{live_action: :revstake}}), do: :revstake
  defp mode_from_socket(_), do: :memestock

  defp init_mode(:revstake, params, socket), do: Revstake.init(params, socket)
  defp init_mode(:memestock, params, socket), do: Memestock.init(params, socket)
end
