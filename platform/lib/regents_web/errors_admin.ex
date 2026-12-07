defmodule RegentsWeb.ErrorsAdmin do
  @moduledoc """
  Keeps the saved errors at /admin/errors, the messages left for the team at
  /admin/messages and the agent pictures at /admin/pictures for the site's
  admins: a signed-in account the site's `:admins` setting names
  (config/config.exs). Anyone else gets the site's ordinary not-found page, so
  the page's existence is not shown either.

  As a plug it checks the request. Its LiveView hook checks the socket the
  page connects with, then re-reads the sign-in on every navigation and press,
  so a sign-in that ends or lapses cannot keep acting on the page. The page acts
  as `Regents.Account.Actors.Admin`, which `Regents.Checks.Admin` checks again in each
  policy.
  """

  @behaviour Plug

  import Phoenix.LiveView, only: [attach_hook: 4, connected?: 1, get_connect_info: 2, redirect: 2]
  import Plug.Conn

  alias Regents.Account.Accounts.SessionAuthority

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, :pilot_founder) do
    if Regents.pilot_founder?(conn.assigns[:admin]),
      do: conn,
      else: raise(Phoenix.Router.NoRouteError, conn: conn, router: RegentsWeb.Router)
  end

  def call(conn, _opts) do
    case request_admin(conn, &Regents.admin?/1) do
      nil ->
        raise Phoenix.Router.NoRouteError, conn: conn, router: RegentsWeb.Router

      account ->
        assign(conn, :admin, %Regents.Account.Actors.Admin{privy_user_id: account.privy_user_id})
    end
  end

  def on_mount(:dashboard, params, session, socket) do
    with {:cont, socket} <- on_mount(:default, params, session, socket) do
      {:cont,
       socket
       |> Phoenix.LiveView.put_private(:dashboard_path, "/admin/errors")
       |> Phoenix.Component.assign(
         page_title: "Errors",
         page_description: "Reported application errors."
       )}
    end
  end

  def on_mount(:default, _params, session, socket),
    do: mount_staff(session, socket, &Regents.admin?/1)

  def on_mount(:pilot_founder, _params, session, socket),
    do: mount_staff(session, socket, &Regents.pilot_founder?/1)

  defp mount_staff(session, socket, permitted?) do
    session = if connected?(socket), do: get_connect_info(socket, :session), else: session

    case admin(session, permitted?) do
      nil ->
        {:halt, redirect(socket, to: "/")}

      {lineage, account} ->
        recheck = fn socket -> recheck(socket, lineage, account.id, permitted?) end

        {:cont,
         socket
         |> Phoenix.Component.assign(:admin, %Regents.Account.Actors.Admin{
           privy_user_id: account.privy_user_id
         })
         |> attach_hook(:errors_admin_params, :handle_params, fn _params, _uri, socket ->
           recheck.(socket)
         end)
         |> attach_hook(:pilot_payment_notice, :handle_info, fn
           {:pilot_payment_verified, _id}, socket -> recheck.(socket)
           {:pilot_order_updated, _id}, socket -> recheck.(socket)
           _message, socket -> {:cont, socket}
         end)
         |> attach_hook(:errors_admin_event, :handle_event, fn _event, _params, socket ->
           recheck.(socket)
         end)}
    end
  end

  defp request_admin(
         %{assigns: %{current_lineage: lineage, current_human_account: account}},
         permitted?
       ) do
    if is_binary(lineage) and permitted?.(account), do: account
  end

  defp request_admin(conn, permitted?) do
    case admin(get_session(conn), permitted?) do
      {_lineage, account} -> account
      nil -> nil
    end
  end

  defp admin(session, permitted?) do
    case session |> SessionAuthority.claim() |> SessionAuthority.resolve() do
      {lineage, account} when is_binary(lineage) ->
        if permitted?.(account), do: {lineage, account}

      _signed_out ->
        nil
    end
  end

  defp recheck(socket, lineage, account_id, permitted?) do
    if permitted?.(SessionAuthority.leased_account(lineage, account_id)),
      do: {:cont, socket},
      else: {:halt, redirect(socket, to: "/")}
  end
end
