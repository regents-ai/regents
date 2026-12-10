defmodule RegentsWeb.Live.Session do
  @moduledoc false

  import Phoenix.LiveView,
    only: [attach_hook: 4, connected?: 1, get_connect_info: 2, redirect: 2]

  alias Regents.Account.{AccessContext, Ens, Formation}
  alias Regents.Account.Accounts.SessionAuthority

  @public_root "/"

  @doc """
  What the render knew, signed into the static LiveView token.

  `Phoenix.LiveView.Static.sign_token/2` signs with `Phoenix.Token`, which is
  integrity-only and readable by anyone holding the markup, so this carries the
  lineage-stable topic rather than the lineage itself: a digest that names the
  browser session without being able to authenticate as it. The route travels
  with it because a connected mount cannot otherwise learn it — `connect_info`
  `:uri` is the transport's own `/live/websocket` address and `socket.host_uri`
  carries no path, so only `handle_params` sees the page route, and that is too
  late to refuse a mount.

  Phoenix LiveView 1.2.7 hands `mount/3` `Map.merge(handshake_session,
  static_token_session)`, so these keys are the render's own and can never stand
  in for the authority the socket connected with.

  The client tag travels the same way: a socket's own peer is Fly's proxy, so
  only the render knows which client address its readings of Base count against.
  """
  def render_context(conn) do
    conn.assigns.current_lineage
    |> rendered_topic()
    |> Map.put("render_route", local_route(conn.request_path, conn.query_string))
    |> Map.put("client_tag", RegentsWeb.ClientAddress.tag(conn))
    |> Map.put("visit", conn.assigns.visit)
    |> Map.put("product", conn.assigns.product)
    |> Map.put("arrival", conn.assigns[:arrival])
    |> Map.put("gpc", conn.assigns.gpc)
    |> Map.put("session_refused", conn.assigns[:session_refused] == true)
    |> Map.put("visitor_os", detect_visitor_os(conn))
  end

  defp detect_visitor_os(conn) do
    platform =
      conn
      |> Plug.Conn.get_req_header("sec-ch-ua-platform")
      |> List.first()
      |> to_string()
      |> String.trim()
      |> String.trim("\"")
      |> String.downcase()

    os_from_platform(platform) || os_from_user_agent(conn)
  end

  defp os_from_platform("windows"), do: "windows"
  defp os_from_platform("android"), do: "android"
  defp os_from_platform(p) when p in ["ios", "ipados"], do: "ios"
  defp os_from_platform(p) when p in ["linux", "chrome os", "chromeos"], do: "linux"
  defp os_from_platform("macos"), do: "mac"
  defp os_from_platform(_), do: nil

  defp os_from_user_agent(conn) do
    ua =
      conn
      |> Plug.Conn.get_req_header("user-agent")
      |> List.first()
      |> to_string()
      |> String.downcase()

    cond do
      Enum.any?(["iphone", "ipad", "ipod"], &String.contains?(ua, &1)) -> "ios"
      String.contains?(ua, "android") -> "android"
      String.contains?(ua, "windows") -> "windows"
      Enum.any?(["linux", "x11", "cros"], &String.contains?(ua, &1)) -> "linux"
      true -> "mac"
    end
  end

  @doc """
  Who the page was rendered for, as the bar's account control shows it, for a page
  that only shows it and holds no session of its own (the home page).
  """
  def account_control(session), do: session |> disconnected_account() |> account_control_for()

  @doc """
  Builds the bar's account control from an already-resolved human account
  (`conn.assigns.current_human_account`) without re-reading `SessionAuthority`.
  """
  def account_control_for(account) do
    access_context = access_context(account)
    AccessContext.account_control(access_context, load_regent(access_context))
  end

  def on_mount(:load_human, _params, session, socket) do
    signed_out_reason = if session["session_refused"], do: :expired, else: :signed_out

    socket =
      Phoenix.Component.assign(socket,
        session_lease: nil,
        signed_out_reason: signed_out_reason
      )

    if connected?(socket) do
      handshake = get_connect_info(socket, :session)

      socket
      |> Phoenix.Component.assign(sign_in_wallets: sign_in_wallets(handshake))
      |> connected(session, handshake)
    else
      {:cont,
       socket
       |> Phoenix.Component.assign(sign_in_wallets: sign_in_wallets(session))
       |> assign_principal(disconnected_account(session))}
    end
  end

  # Which wallets the sign-in named the Regents wallet and the person's own
  # (`Regents.Account.Accounts.VerifiedSession.wallet_labels/1`), read from the same
  # cookie as the claim; the account itself only ever comes from the claim's row.
  defp sign_in_wallets(%{"wallets" => %{} = wallets}), do: wallets
  defp sign_in_wallets(_session), do: %{}

  # The cookie the socket connected with is the only authority, and a mount that
  # cannot honour it is refused there and then rather than left to a later hook.
  # An exactly current claim drives the socket when the page was rendered for its
  # lineage; when it was not, one full request for the same route realigns them.
  # Anything else — a claim-shaped handshake that will not parse, one the
  # authority refuses, or none at all under a page that named a lineage — lands
  # on the public root, which is outside the product shell and so cannot raise
  # the same rejection again.
  defp connected(socket, %{"render_topic" => rendered} = static, handshake),
    do: admit(socket, rendered, static["render_route"], SessionAuthority.claim(handshake))

  defp connected(socket, static, handshake) do
    if SessionAuthority.claim_shaped?(handshake),
      do: admit(socket, nil, static["render_route"], SessionAuthority.claim(handshake)),
      else: {:cont, assign_principal(socket, nil)}
  end

  defp admit(socket, _rendered, _route, nil), do: {:halt, redirect(socket, to: @public_root)}

  defp admit(socket, rendered, route, %{lineage: lineage} = claim) do
    with {^lineage, account} <- SessionAuthority.resolve(claim),
         true <-
           rendered == SessionAuthority.topic(lineage) or (is_nil(rendered) and is_nil(account)) do
      {:cont, hold(socket, lineage, account)}
    else
      {nil, nil} -> {:halt, redirect(socket, to: @public_root)}
      _other_session -> {:halt, redirect(socket, to: route)}
    end
  end

  defp hold(socket, _lineage, nil), do: assign_principal(socket, nil)

  # The lease holds no generation, because a same-account refresh advances it
  # beneath a live socket. Lineage, account binding, revocation and the
  # account's own provider evidence are re-read every time, and the principal is
  # rebuilt from that read rather than from the struct the mount captured. A
  # lapsed lease withdraws the principal, so nothing downstream can still
  # present it as authority, and a page that stays open says the sign-in ended
  # (`signed_out_reason: :expired`) rather than that no one signed in.
  #
  # Every message and every background result is re-read the same way before
  # the page sees it, because a notification or a read can arrive after the
  # sign-in has outlived its lifetime with no navigation or event between. A
  # lapsed lease then drops it and the page renders signed out. The wallet's ENS
  # name and picture arrive from Ethereum after sign-in has already finished, so
  # that message re-reads the account and the view hears it afterwards.
  # Components receive the lease as `session_lease` and check it on their own
  # events and results (`check_component_lease/2`); one that finds it lapsed
  # asks the page to withdraw the principal here.
  defp hold(socket, lineage, account) do
    lease = %{lineage: lineage, account_id: account.id}
    topic = SessionAuthority.topic(lineage)
    Phoenix.PubSub.subscribe(Regents.PubSub, Ens.topic(account.id))
    Phoenix.PubSub.subscribe(Regents.PubSub, topic)

    socket
    |> assign_principal(account)
    |> Phoenix.Component.assign(session_lease: lease)
    |> recheck_navigation(lease)
    |> attach_hook(:session_authority_event, :handle_event, fn _event, _params, socket ->
      recheck(socket, lease, & &1)
    end)
    |> attach_hook(:session_authority_info, :handle_info, fn
      %Phoenix.Socket.Broadcast{topic: ^topic, event: "disconnect"}, socket ->
        {:halt, lapse(socket)}

      {SessionAuthority, :revoked}, socket ->
        {:halt, lapse(socket)}

      {__MODULE__, :component_lease_lapsed}, socket ->
        {_cont_or_halt, socket} = recheck(socket, lease, & &1)
        {:halt, socket}

      {:ens_lookup_finished, _account_id}, socket ->
        {_cont_or_halt, socket} = recheck(socket, lease, & &1)
        {:halt, socket}

      _message, socket ->
        recheck(socket, lease, & &1)
    end)
    |> attach_hook(:session_authority_async, :handle_async, fn _name, _result, socket ->
      recheck(socket, lease, & &1)
    end)
  end

  # A view drawn inside a plain page (`live_render(@conn, …)`), such as the
  # Agent Message form, is not mounted at the router and never navigates.
  defp recheck_navigation(%{router: nil} = socket, _lease), do: socket

  defp recheck_navigation(socket, lease) do
    attach_hook(socket, :session_authority_params, :handle_params, fn _params, _uri, socket ->
      recheck(socket, lease, &redirect(&1, to: @public_root))
    end)
  end

  @doc """
  A LiveComponent's events and background results never reach the page's own
  hooks, so every component that acts calls this from `mount/1`, and its page
  passes it the page's `session_lease` as `lease`. Each event and each result
  first re-reads that lease, as the page does for its own. A current lease
  hands `take_account`, the component's own function (the one its `update/2`
  uses too), the account as it reads now, and the component rebuilds from it
  the wallets and actor it acts with, so nothing acts on a wallet list or actor
  captured earlier. A lapsed lease refuses the event with an empty reply, so a
  wallet step it was asked for is not sent, or drops the result unseen, and
  tells the page, which withdraws the principal and renders signed out. A page
  with no signed-in session passes a nil lease and its components act on what
  the page gave them.
  """
  def check_component_lease(socket, take_account) do
    socket
    |> attach_hook(:session_authority_event, :handle_event, fn _event, _params, socket ->
      case component_account(socket) do
        :lapsed -> {:halt, %{}, socket}
        account -> {:cont, take(socket, take_account, account)}
      end
    end)
    |> attach_hook(:session_authority_async, :handle_async, fn _name, _result, socket ->
      case component_account(socket) do
        :lapsed -> {:halt, socket}
        account -> {:cont, take(socket, take_account, account)}
      end
    end)
  end

  defp component_account(%{assigns: %{lease: nil}}), do: :signed_out
  defp component_account(%{assigns: %{lease: lease}}), do: resolve_component_lease(lease)
  defp component_account(%{assigns: %{session_lease: nil}}), do: :signed_out
  defp component_account(%{assigns: %{session_lease: lease}}), do: resolve_component_lease(lease)
  defp component_account(_socket), do: :signed_out

  defp resolve_component_lease(lease) do
    case leased(lease) do
      nil ->
        send(self(), {__MODULE__, :component_lease_lapsed})
        :lapsed

      account ->
        account
    end
  end

  defp take(socket, _take_account, :signed_out), do: socket
  defp take(socket, take_account, account), do: take_account.(socket, account)

  defp recheck(socket, lease, lapsed) do
    case leased(lease) do
      nil ->
        {:halt,
         socket
         |> lapse()
         |> lapsed.()}

      account ->
        if same_account?(socket, account) do
          {:cont, socket}
        else
          {:cont, assign_principal(socket, account, reload_regent?: false)}
        end
    end
  end

  def transact(%{assigns: %{session_lease: %{lineage: lineage, account_id: id}}}, write),
    do: SessionAuthority.transact_lease(lineage, id, fn _account -> write.() end)

  def transact(_socket, _write), do: {:error, :session_lease_required}

  def fresh(%{lineage: lineage, account_id: id}, write) do
    case SessionAuthority.leased_account(lineage, id) do
      %{} = account -> write.(account)
      nil -> {:error, :session_unavailable}
    end
  end

  def fresh(_lease, _write), do: {:error, :session_lease_required}

  def lapse(socket) do
    socket
    |> assign_principal(nil)
    |> Phoenix.Component.assign(session_lease: nil, signed_out_reason: :expired)
  end

  defp leased(%{lineage: lineage, account_id: account_id}),
    do: SessionAuthority.leased_account(lineage, account_id)

  defp rendered_topic(nil), do: %{}
  defp rendered_topic(lineage), do: %{"render_topic" => SessionAuthority.topic(lineage)}

  defp disconnected_account(session) do
    {_lineage, account} = session |> SessionAuthority.claim() |> SessionAuthority.resolve()
    account
  end

  defp local_route(path, ""), do: path
  defp local_route(path, query), do: path <> "?" <> query

  defp assign_principal(socket, account, opts \\ []) do
    access_context = access_context(account)

    regent =
      cond do
        is_nil(account) ->
          nil

        Keyword.get(opts, :reload_regent?, true) ->
          load_regent(access_context)

        true ->
          Map.get(socket.assigns, :current_regent)
      end

    Phoenix.Component.assign(socket,
      access_context: access_context,
      account_control: AccessContext.account_control(access_context, regent),
      current_regent: regent
    )
  end

  defp same_account?(
         %{assigns: %{access_context: %AccessContext{principal: {:human, current}}}},
         account
       ),
       do: current == account

  defp same_account?(_socket, _account), do: false

  defp access_context(nil), do: AccessContext.anonymous()
  defp access_context(account), do: AccessContext.human(account)

  defp load_regent(%AccessContext{principal: {:human, _account}} = access_context) do
    case Formation.get_my_regent(scope: access_context) do
      {:ok, regent} -> regent
      _no_regent -> nil
    end
  end

  defp load_regent(_access_context), do: nil
end
