defmodule RegentsWeb.Autolaunch.LaunchBuilderLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias RegentsWeb.Autolaunch.BreakUiFixtures
  alias RegentsWeb.Autolaunch.Components.CreateForm
  alias RegentsWeb.Autolaunch.LaunchBuilder.{Memestock, Revstake}

  def mount(params, _session, socket) do
    mode = mode_from_socket(socket)
    break_mode = BreakUiFixtures.resolve_mode(params)
    {:ok, socket} = init_mode(mode, params, socket)

    socket =
      socket
      |> assign(launch_mode: mode, break_ui_mode: break_mode)
      |> maybe_apply_break_ui(mode, break_mode)

    {:ok, socket}
  end

  def handle_params(params, _uri, socket) do
    mode = mode_from_socket(socket)
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if socket.assigns[:launch_mode] == mode do
      socket =
        if BreakUiFixtures.active?(break_mode) and break_mode != socket.assigns[:break_ui_mode] do
          socket
          |> assign(:break_ui_mode, break_mode)
          |> maybe_apply_break_ui(mode, break_mode)
        else
          socket
        end

      {:noreply, socket}
    else
      socket =
        socket
        |> cancel_async(:market)
        |> cancel_async(:treasury_check)
        |> cancel_async(:launches_paused)
        |> cancel_async(:regent_rate)

      {:ok, socket} = init_mode(mode, params, socket)

      {:noreply,
       socket
       |> assign(launch_mode: mode, break_ui_mode: break_mode)
       |> maybe_apply_break_ui(mode, break_mode)}
    end
  end

  defp maybe_apply_break_ui(socket, mode, break_mode) do
    if BreakUiFixtures.active?(break_mode) do
      socket
      |> cancel_async(:market)
      |> cancel_async(:treasury_check)
      |> assign(BreakUiFixtures.launch_builder(mode, break_mode))
    else
      socket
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
