defmodule RegentsWeb.Live.LaunchGateHook do
  @moduledoc """
  Keeps product LiveViews closed while the launch gate is closed. It covers
  mounts that reach the socket without a fresh request: reconnects and live
  navigation from a page loaded before the gate closed.

  The mount check alone would let a page opened while the gate was open keep
  moving between the routes it covers, since those moves patch the running
  LiveView instead of asking for a new page, so every navigation is checked too.
  """

  use RegentsWeb, :verified_routes

  import Phoenix.LiveView, only: [attach_hook: 4, redirect: 2]

  alias RegentsWeb.Plugs.LaunchGate

  # Pages anyone may read while the gate is closed, and use as they read them.
  @public_pages [
    :blog,
    :blog_post,
    :agent_start,
    :paper_pro_daily,
    :paper_pro_daily_map,
    :paper_pro_daily_paper,
    :literature,
    :about,
    :contact,
    :pricing,
    :docs,
    :docs_page,
    :docs_subpage,
    :docs_section_page,
    :cloak,
    :cloak_download_hub,
    :cloak_install,
    :siwa,
    :siwa_security,
    :siwa_pq,
    :siwa_overview,
    :siwa_sites,
    :siwa_site,
    :siwa_billing,
    :siwa_settings
  ]

  def on_mount(:default, _params, _session, socket) do
    with {:cont, socket} <- app_gate(socket) do
      {:cont,
       socket
       |> attach_hook(:launch_gate, :handle_params, &gate_navigation/3)
       |> attach_hook(:launch_gate_events, :handle_event, &gate_event/3)}
    end
  end

  defp gate_navigation(_params, _uri, socket), do: app_gate(socket)

  defp gate_event(_event, _params, socket) do
    if open?(socket), do: {:cont, socket}, else: {:halt, %{}, socket}
  end

  defp app_gate(socket) do
    if open?(socket),
      do: {:cont, socket},
      else: {:halt, redirect(socket, to: ~p"/")}
  end

  defp open?(socket),
    do:
      LaunchGate.app_surfaces_enabled?() or
        (socket.view == RegentsWeb.ShellLive and socket.assigns.live_action in @public_pages)
end
