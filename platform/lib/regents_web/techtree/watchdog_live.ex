defmodule RegentsWeb.Techtree.WatchdogLive do
  @moduledoc """
  The signed-in sites page of Security's monitoring: a person adds the sites they own and the
  addresses on them, sees each site's proof state, gets the exact record or file
  to publish, and presses Check to prove ownership. Only public addresses are
  kept in this slice. Everything is read and changed as the signed-in person, so
  the list is always their own, and the page reloads when a background check
  finishes (`Regents.Techtree.Watchdog.Host` publishes on the person's topic).
  """

  use RegentsWeb, :live_view

  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Watchdog
  alias Regents.Techtree.Watchdog.{Host, Limits, Ownership}
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Read
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format, Layouts}

  # How long a removed site stays, hidden, before the list drops it: until the
  # list's spring (LAYOUTS.bounce in hooks/motion/moments.ts) has settled, which
  # anime.js puts at 920ms. Dropping it sooner restarts the spring mid-glide.
  @leave_ms 920
  @hosts_page_size 15
  @routes_preview_limit 5

  @impl true
  def mount(params, _session, socket) do
    mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    if BreakUi.enabled?() and mode != :demo do
      {:ok,
       socket
       |> assign(
         page_title: "Watchdog",
         access_context: BreakUiFixtures.dev_access_context(socket),
         break_ui_mode: mode,
         subscribed_topic: nil,
         hosts_page: 1,
         expanded_host_routes: MapSet.new()
       )
       |> assign(BreakUiFixtures.watchdog_assigns(mode))}
    else
      topic = subscribe(socket)

      {:ok,
       socket
       |> assign(
         page_title: "Watchdog",
         notice: nil,
         field_errors: %{},
         subscribed_topic: topic,
         hosts_read: %Read{},
         routes_read: %Read{},
         leaving: [],
         hosts_page: 1,
         expanded_host_routes: MapSet.new()
       )
       |> attach_hook(:watchdog_unheard, :after_render, &unheard/1)
       |> load_initial_list()}
    end
  end

  @impl true
  def handle_event("watchdog_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :hosts_page, Format.parse_page(page))}
  end

  def handle_event("toggle_host_routes", %{"host_id" => host_id}, socket) do
    key = to_string(host_id)
    expanded = socket.assigns[:expanded_host_routes] || MapSet.new()

    updated =
      if MapSet.member?(expanded, key),
        do: MapSet.delete(expanded, key),
        else: MapSet.put(expanded, key)

    {:noreply, assign(socket, :expanded_host_routes, updated)}
  end

  def handle_event("refresh_sites", _params, socket) do
    if BreakUi.enabled?() and socket.assigns[:break_ui_mode] not in [nil, :demo] do
      {:noreply, assign(socket, BreakUiFixtures.watchdog_assigns(socket.assigns.break_ui_mode))}
    else
      {:noreply, load_list(socket)}
    end
  end

  def handle_event(event, params, socket) do
    if Regents.read_only?() do
      {:noreply,
       inform(
         socket,
         :info,
         "This site is read-only right now, so Watchdog sites cannot be changed."
       )}
    else
      handle_write_event(event, params, socket)
    end
  end

  defp handle_write_event("add_site", %{"origin" => origin, "ownership_method" => method}, socket) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, method} <- parse_method(method),
         {:ok, _host} <- Watchdog.add_host(origin, %{ownership_method: method}, actor: actor) do
      {:noreply,
       socket
       |> inform(:success, "Site added. Publish its proof, then press Check.")
       |> load_list()}
    else
      {:error, error} ->
        {:noreply, refuse(socket, "watchdog-origin", error, "That site couldn't be added.")}

      nil ->
        {:noreply, socket}
    end
  end

  defp handle_write_event("check_site", %{"id" => id}, socket) do
    update_host(
      socket,
      id,
      &Watchdog.request_host_verification/2,
      "Checking the proof now…",
      :info
    )
  end

  # The removed site stays on the page, hidden, so the list's motion (MotionList)
  # can fade it out while the sites under it close the gap; then the list is read
  # again. It is inert meanwhile, so nothing in it takes a press or the keyboard.
  defp handle_write_event("remove_site", %{"id" => id}, socket) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, host} <- Watchdog.get_host(id, actor: actor),
         :ok <- Watchdog.remove_host(host, actor: actor) do
      Process.send_after(self(), :removed, @leave_ms)

      {:noreply,
       socket
       |> inform(:success, "Site removed.")
       |> update(:leaving, &[host.id | &1])}
    else
      {:error, error} -> {:noreply, inform_error(socket, error, "That couldn't be done.")}
      nil -> {:noreply, socket}
    end
  end

  defp handle_write_event("add_address", %{"host_id" => host_id, "url" => url}, socket) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, _route} <- Watchdog.add_route(host_id, %{url: url}, actor: actor) do
      {:noreply, socket |> inform(:success, "Address added.") |> load_list()}
    else
      {:error, error} ->
        {:noreply,
         refuse(socket, "watchdog-url-#{host_id}", error, "That address couldn't be added.")}

      nil ->
        {:noreply, socket}
    end
  end

  defp handle_write_event("pause_address", %{"id" => id}, socket) do
    update_route(socket, id, &Watchdog.pause_route/2, "Address turned off.", :success)
  end

  defp handle_write_event("resume_address", %{"id" => id}, socket) do
    update_route(socket, id, &Watchdog.resume_route/2, "Address turned on.", :success)
  end

  defp handle_write_event("remove_address", %{"id" => id}, socket) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, route} <- Watchdog.get_route(id, actor: actor),
         :ok <- Watchdog.remove_route(route, actor: actor) do
      {:noreply, socket |> inform(:success, "Address removed.") |> load_list()}
    else
      {:error, error} -> {:noreply, inform_error(socket, error, "That couldn't be done.")}
      nil -> {:noreply, socket}
    end
  end

  defp handle_write_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async({Read, _, _} = name, result, socket),
    do: {:noreply, Read.settle(socket, name, result)}

  @impl true
  def handle_info(:removed, socket), do: {:noreply, load_list(socket)}

  def handle_info(%{__struct__: Host}, socket),
    do: {:noreply, socket |> load_list() |> RegentsWeb.TabBadge.notify(reason: "watchdog_update")}

  def handle_info(_message, socket), do: {:noreply, socket}

  defp update_host(socket, id, fun, message, tone) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, host} <- Watchdog.get_host(id, actor: actor),
         {:ok, _updated} <- fun.(host, actor: actor) do
      {:noreply, socket |> inform(tone, message) |> load_list()}
    else
      {:error, error} -> {:noreply, inform_error(socket, error, "That couldn't be done.")}
      nil -> {:noreply, socket}
    end
  end

  defp update_route(socket, id, fun, message, tone) do
    with %Human{} = actor <- Identity.human_actor(socket),
         {:ok, route} <- Watchdog.get_route(id, actor: actor),
         {:ok, _updated} <- fun.(route, actor: actor) do
      {:noreply, socket |> inform(tone, message) |> load_list()}
    else
      {:error, error} -> {:noreply, inform_error(socket, error, "That couldn't be done.")}
      nil -> {:noreply, socket}
    end
  end

  defp load_initial_list(socket) do
    case Identity.human_actor(socket) do
      %Human{human_account_id: id} = actor ->
        socket
        |> Read.now(:hosts_read, id, fn -> Watchdog.list_my_hosts(actor: actor) end)
        |> maybe_start_routes_read(id, actor)
        |> maybe_clear_leaving()

      nil ->
        clear_reads(socket)
    end
  end

  defp maybe_start_routes_read(socket, id, actor) do
    if connected?(socket),
      do: Read.start(socket, :routes_read, id, fn -> read_routes(actor) end),
      else: socket
  end

  defp maybe_clear_leaving(socket) do
    if socket.assigns.hosts_read.state in [:ready, :empty],
      do: assign(socket, :leaving, []),
      else: socket
  end

  defp load_list(socket) do
    case Identity.human_actor(socket) do
      %Human{human_account_id: id} = actor ->
        socket =
          socket
          |> Read.now(:hosts_read, id, fn -> Watchdog.list_my_hosts(actor: actor) end)
          |> Read.now(:routes_read, id, fn -> read_routes(actor) end)

        if socket.assigns.hosts_read.state in [:ready, :empty] do
          assign(socket, :leaving, [])
        else
          socket
        end

      nil ->
        clear_reads(socket)
    end
  end

  defp clear_reads(socket) do
    socket
    |> Read.clear(:hosts_read)
    |> Read.clear(:routes_read)
    |> assign(:leaving, [])
  end

  defp read_routes(actor) do
    with {:ok, routes} <- Watchdog.list_my_routes(%{}, actor: actor) do
      {:ok,
       routes
       |> Enum.reject(&(&1.state == :removed))
       |> Enum.group_by(& &1.host_id)}
    end
  end

  defp subscribe(socket) do
    if connected?(socket) do
      case Identity.human_actor(socket) do
        %Human{human_account_id: id} ->
          topic = Host.topic(id)
          :ok = Phoenix.PubSub.subscribe(Regents.PubSub, topic)
          topic

        nil ->
          nil
      end
    end
  end

  # When the session lapses in place (`RegentsWeb.Live.Session` withdraws
  # `access_context` and sets `signed_out_reason: :expired`), stop hearing the
  # account's private host topic and drop cached private assigns from the socket.
  defp unheard(%{assigns: %{signed_out_reason: :expired} = assigns} = socket) do
    if is_binary(assigns.subscribed_topic) do
      Phoenix.PubSub.unsubscribe(Regents.PubSub, assigns.subscribed_topic)
    end

    if is_binary(assigns.subscribed_topic) or assigns.hosts_read.owner != nil or
         assigns.routes_read.owner != nil or
         assigns.leaving != [] or not is_nil(assigns.notice) or assigns.field_errors != %{} do
      socket
      |> Read.clear(:hosts_read)
      |> Read.clear(:routes_read)
      |> assign(subscribed_topic: nil, leaving: [], notice: nil, field_errors: %{})
    else
      socket
    end
  end

  defp unheard(socket), do: socket

  defp parse_method("dns_txt"), do: {:ok, :dns_txt}
  defp parse_method("well_known_file"), do: {:ok, :well_known_file}
  defp parse_method(_other), do: {:error, :bad_method}

  defp inform(socket, tone, message),
    do: assign(socket, notice: %{tone: tone, message: message, shown?: true}, field_errors: %{})

  # A refused site or address: what is wrong with the typed value goes under its
  # own field, and the notice fades out; anything else (a limit reached) goes in
  # the page's notice.
  defp refuse(socket, field_id, error, fallback) do
    case typed_value_message(error) do
      nil ->
        inform_error(socket, error, fallback)

      message ->
        socket
        |> update(:notice, &(&1 && %{&1 | shown?: false}))
        |> assign(field_errors: %{field_id => message})
    end
  end

  defp typed_value_message(%Ash.Error.Invalid{errors: errors}) do
    Enum.find_value(errors, fn
      %{field: field, message: message} when field in [:origin, :url] and is_binary(message) ->
        message

      _other ->
        nil
    end)
  end

  defp typed_value_message(_other), do: nil

  defp inform_error(socket, error, fallback),
    do: inform(socket, :error, first_message(error) || fallback)

  defp first_message(%Ash.Error.Invalid{errors: errors}),
    do: errors |> Enum.map(&message_of/1) |> Enum.find(& &1)

  defp first_message(%Ash.Error.Forbidden{}), do: nil
  defp first_message(_other), do: nil

  defp message_of(%{message: message}) when is_binary(message), do: message
  defp message_of(_other), do: nil

  @impl true
  def render(assigns) do
    hosts = assigns.hosts_read.value || []
    hosts_page = Map.get(assigns, :hosts_page, 1)
    hosts_pagination = Format.paginate(hosts, hosts_page, @hosts_page_size)

    assigns =
      assigns
      |> assign_new(:expanded_host_routes, fn -> MapSet.new() end)
      |> assign(
        hosts: hosts,
        hosts_pagination: hosts_pagination,
        routes: assigns.routes_read.value || %{},
        routes_preview_limit: @routes_preview_limit,
        route_actions?: assigns.hosts_read.state == :ready and assigns.routes_read.state == :ready
      )

    ~H"""
    <Layouts.page>
      <article class="watchdog" aria-labelledby="watchdog-title">
        <header class="editorial-heading">
          <p class="eyebrow">Security</p>
          <h1 id="watchdog-title">Your sites</h1>
          <p class="lede">
            Add the sites you own and the addresses on them. Prove each site is yours, and
            we only ever touch addresses on a proven site. Public addresses only for now.
          </p>
        </header>

        <Regent.Account.signed_out
          :if={not Identity.authenticated?(@access_context)}
          id="watchdog-signed-out"
          reason={@signed_out_reason}
        >
          <:sign_in>
            <Regent.Primitives.button type="button" data-account-target="sign-in">
              Sign in
            </Regent.Primitives.button>
          </:sign_in>
        </Regent.Account.signed_out>

        <div :if={Identity.authenticated?(@access_context)}>
          <Regent.Structure.panel class="watchdog-add rg-panel__body">
            <h2>New site</h2>
            <form phx-submit="add_site" class="watchdog-form">
              <Regent.Primitives.field
                :let={f}
                id="watchdog-origin"
                label="Site"
                errors={List.wrap(@field_errors["watchdog-origin"])}
              >
                <input
                  id={f.id}
                  name="origin"
                  type="text"
                  inputmode="url"
                  maxlength="253"
                  placeholder="example.com"
                  aria-describedby={f.described_by}
                  aria-invalid={f.aria_invalid}
                  required
                />
                <:hint>The site's address, such as example.com.</:hint>
              </Regent.Primitives.field>

              <fieldset class="watchdog-method">
                <legend>Proof</legend>
                <label>
                  <input type="radio" name="ownership_method" value="dns_txt" checked />DNS record
                </label>
                <label>
                  <input type="radio" name="ownership_method" value="well_known_file" />File
                </label>
              </fieldset>

              <Regent.Primitives.button id="watchdog-add-site" type="submit">
                Add site
              </Regent.Primitives.button>
            </form>
            <p class="rg-muted">
              You can keep up to {Format.plural(Limits.max_hosts(), "site", "sites")}.
            </p>
            <%!-- Last, so it comes and goes without the page rebuilding the form. --%>
            <Regent.Primitives.notice
              :if={@notice}
              tone={to_string(@notice.tone)}
              hidden={!@notice.shown?}
            >
              {@notice.message}
            </Regent.Primitives.notice>
          </Regent.Structure.panel>

          <Regent.Primitives.notice
            :if={@hosts_read.state in [:error, :stale]}
            id="watchdog-sites-unavailable"
            tone="warning"
          >
            <p>Your monitored sites couldn't be read right now.</p>
            <p :if={@hosts_read.state == :stale}>This is the last site list we could load.</p>
            <Regent.Primitives.button type="button" variant="quiet" phx-click="refresh_sites">
              Try again
            </Regent.Primitives.button>
          </Regent.Primitives.notice>

          <Regent.Primitives.notice
            :if={@hosts != [] and @routes_read.state in [:error, :stale]}
            id="watchdog-addresses-unavailable"
            tone="warning"
          >
            <p>Monitored addresses couldn't be read right now.</p>
            <p :if={@routes_read.state == :stale}>
              These addresses are from the last successful read.
            </p>
            <Regent.Primitives.button type="button" variant="quiet" phx-click="refresh_sites">
              Try again
            </Regent.Primitives.button>
          </Regent.Primitives.notice>

          <Regent.Primitives.empty_state :if={@hosts_read.state == :empty} title="No sites">
            Add a site above to get its proof and start.
          </Regent.Primitives.empty_state>

          <ol
            :if={@hosts_pagination.items != []}
            id="watchdog-sites"
            class="watchdog-sites"
            phx-hook="WatchdogSites"
            data-layout-id="watchdog-sites"
            data-children="[data-site]"
            data-variant={RegentsWeb.Motion.standard("list")}
          >
            <li
              :for={host <- @hosts_pagination.items}
              id={"watchdog-site-#{host.id}"}
              data-site
              data-layout-id={"watchdog-site-#{host.id}"}
              hidden={host.id in @leaving}
              inert={host.id in @leaving}
            >
              <%!-- Its own id, so reading the list again never swaps one site's
                   sheet into another's place, which would take the keyboard off it. --%>
              <Regent.Structure.panel
                id={"watchdog-site-panel-#{host.id}"}
                class="watchdog-site rg-panel__body"
              >
                <div class="watchdog-site__head">
                  <h2>{host.origin}</h2>
                  <Regent.Primitives.status tone={status_tone(host.ownership_state)}>
                    {status_label(host.ownership_state)}
                  </Regent.Primitives.status>
                </div>

                <div class="watchdog-proof">
                  <h3>{proof_title(host.ownership_method)}</h3>
                  <dl>
                    <div>
                      <dt>{proof_place_label(host.ownership_method)}</dt>
                      <dd>
                        <code>{proof_place(host)}</code>
                        <Regent.Primitives.copy_button
                          id={"watchdog-place-#{host.id}"}
                          text={proof_place(host)}
                        >
                          Copy
                        </Regent.Primitives.copy_button>
                      </dd>
                    </div>
                    <div>
                      <dt>Value</dt>
                      <dd>
                        <code>{Ownership.record_value(host)}</code>
                        <Regent.Primitives.copy_button
                          id={"watchdog-value-#{host.id}"}
                          text={Ownership.record_value(host)}
                        >
                          Copy
                        </Regent.Primitives.copy_button>
                      </dd>
                    </div>
                  </dl>
                </div>

                <div :if={@hosts_read.state == :ready} class="watchdog-site__actions">
                  <Regent.Primitives.button
                    type="button"
                    phx-click="check_site"
                    phx-value-id={host.id}
                    disabled={host.ownership_state == :pending}
                  >
                    {check_label(host.ownership_state)}
                  </Regent.Primitives.button>
                  <Regent.Primitives.button
                    type="button"
                    variant="quiet"
                    phx-click="remove_site"
                    phx-value-id={host.id}
                    data-remove-site
                    data-confirm="Remove this site and its addresses?"
                    data-confirm-action="Remove"
                  >
                    Remove site
                  </Regent.Primitives.button>
                </div>

                <div class="watchdog-routes">
                  <h3>Addresses</h3>
                  <p :if={host.ownership_state != :verified} class="rg-muted">
                    Prove the site first; addresses stay off until it's proven.
                  </p>

                  <% host_routes = routes_of(@routes, host) %>
                  <% host_routes_expanded? = MapSet.member?(@expanded_host_routes, to_string(host.id)) %>
                  <% visible_routes =
                    if host_routes_expanded?,
                      do: host_routes,
                      else: Enum.take(host_routes, @routes_preview_limit) %>

                  <ul :if={visible_routes != []}>
                    <li :for={route <- visible_routes}>
                      <code title={route.url}>{route.url}</code>
                      <Regent.Primitives.status tone={route_tone(route.state)}>
                        {route_label(route.state)}
                      </Regent.Primitives.status>
                      <Regent.Primitives.button
                        :if={@route_actions? and route.state == :active}
                        type="button"
                        variant="quiet"
                        phx-click="pause_address"
                        phx-value-id={route.id}
                      >
                        Turn off
                      </Regent.Primitives.button>
                      <Regent.Primitives.button
                        :if={@route_actions? and route.state == :paused}
                        type="button"
                        variant="quiet"
                        phx-click="resume_address"
                        phx-value-id={route.id}
                      >
                        Turn on
                      </Regent.Primitives.button>
                      <Regent.Primitives.button
                        :if={@route_actions?}
                        type="button"
                        variant="quiet"
                        phx-click="remove_address"
                        phx-value-id={route.id}
                      >
                        Remove
                      </Regent.Primitives.button>
                    </li>
                  </ul>

                  <div
                    :if={length(host_routes) > @routes_preview_limit}
                    class="watchdog-routes__more"
                  >
                    <span>
                      Showing {Format.int(length(visible_routes))} of {Format.plural(
                        length(host_routes),
                        "address",
                        "addresses"
                      )}
                    </span>
                    <button
                      type="button"
                      class="tt-pager__btn"
                      phx-click="toggle_host_routes"
                      phx-value-host_id={host.id}
                    >
                      {if host_routes_expanded?,
                        do: "Show fewer addresses",
                        else: "Show all #{Format.int(length(host_routes))} addresses"}
                    </button>
                  </div>

                  <form
                    :if={@hosts_read.state == :ready}
                    phx-submit="add_address"
                    class="watchdog-form watchdog-form--inline"
                  >
                    <input type="hidden" name="host_id" value={host.id} />
                    <Regent.Primitives.field
                      :let={f}
                      id={"watchdog-url-#{host.id}"}
                      label="Address"
                      errors={List.wrap(@field_errors["watchdog-url-#{host.id}"])}
                    >
                      <input
                        id={f.id}
                        name="url"
                        type="url"
                        maxlength="2048"
                        placeholder={"https://#{host.origin}/path"}
                        aria-describedby={f.described_by}
                        aria-invalid={f.aria_invalid}
                        required
                      />
                    </Regent.Primitives.field>
                    <Regent.Primitives.button type="submit" variant="secondary">
                      Add address
                    </Regent.Primitives.button>
                  </form>
                </div>
              </Regent.Structure.panel>
            </li>
          </ol>

          <CoreComponents.pager
            id="watchdog-sites-pager"
            pagination={@hosts_pagination}
            event="watchdog_page"
            noun="sites"
          />
        </div>
      </article>
    </Layouts.page>
    """
  end

  defp routes_of(routes, host), do: Map.get(routes, host.id, [])

  defp status_label(:unverified), do: "Not proven"
  defp status_label(:pending), do: "Checking"
  defp status_label(:verified), do: "Proven"
  defp status_label(:revoked), do: "Proof gone"

  defp status_tone(:verified), do: "success"
  defp status_tone(:pending), do: "info"
  defp status_tone(:revoked), do: "warning"
  defp status_tone(_unverified), do: "neutral"

  defp check_label(:verified), do: "Check again"
  defp check_label(:pending), do: "Checking…"
  defp check_label(_other), do: "Check now"

  defp proof_title(:dns_txt), do: "DNS record"
  defp proof_title(:well_known_file), do: "Hosted file"

  defp proof_place_label(:dns_txt), do: "Record name"
  defp proof_place_label(:well_known_file), do: "File address"

  defp proof_place(%{ownership_method: :dns_txt} = host), do: Ownership.txt_name(host)

  defp proof_place(%{ownership_method: :well_known_file} = host),
    do: Ownership.well_known_url(host)

  defp route_label(:active), do: "On"
  defp route_label(:paused), do: "Off"
  defp route_label(:removed), do: "Removed"

  defp route_tone(:active), do: "success"
  defp route_tone(_other), do: "neutral"
end
