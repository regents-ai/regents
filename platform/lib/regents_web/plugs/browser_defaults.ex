defmodule RegentsWeb.Plugs.BrowserDefaults do
  @moduledoc """
  Shared browser pipeline setup used by `:browser`, `:patchbay_browser`, and
  `:techtree_browser`: session fetch and authority enforcement, live flash,
  article-admin check, theme, root layout, `:site_product` and `:current_path`
  assigns, and `LaunchGate`.
  """

  @behaviour Plug

  import Phoenix.Controller, only: [put_root_layout: 2]
  import Phoenix.LiveView.Router, only: [fetch_live_flash: 2]
  import Plug.Conn

  alias RegentsWeb.Account.PrivySessionController
  alias RegentsWeb.Plugs.{BrowserPreferences, LaunchGate, RequireArticleAdmin, Theme}

  @impl Plug
  def init(opts), do: Keyword.fetch!(opts, :product)

  @impl Plug
  def call(conn, product) do
    conn
    |> fetch_session()
    |> PrivySessionController.enforce_authority()
    |> fetch_live_flash([])
    |> run_if_open(&RequireArticleAdmin.call(&1, []))
    |> run_if_open(&Theme.call(&1, []))
    |> run_if_open(&BrowserPreferences.call(&1, []))
    |> run_if_open(&put_root_layout(&1, html: {RegentsWeb.Layouts, :root}))
    |> run_if_open(&assign(&1, :site_product, product))
    |> run_if_open(&assign(&1, :current_path, &1.request_path))
    |> run_if_open(&LaunchGate.call(&1, []))
  end

  defp run_if_open(%Plug.Conn{halted: true} = conn, _step), do: conn
  defp run_if_open(conn, step), do: step.(conn)
end
