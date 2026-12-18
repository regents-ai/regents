defmodule RegentsWeb.Autolaunch.CreatorConnectionsComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  require Logger
  import RegentsWeb.Autolaunch.Components.CreateForm, only: [connection: 1, x_connections: 1]
  alias Phoenix.LiveView.JS
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.Human
  alias RegentsWeb.Autolaunch.OnchainSteps
  alias RegentsWeb.Live.Session

  def mount(socket),
    do: {:ok, Session.check_component_lease(socket, &assign(&1, current_human_id: &2.id))}

  def update(assigns, socket) do
    socket = assign_scope(socket, assigns)
    actor = %Human{human_account_id: assigns.current_human_id}

    {x, linked} =
      {Regents.Autolaunch.list_my_x_connections(actor: actor),
       Accounts.list_my_linked_identities(actor: actor)}

    unread? = match?({:error, _}, linked)
    if unread?, do: Logger.warning("creator connections could not be read: #{inspect([linked])}")

    {:ok,
     socket
     |> assign(assigns)
     |> assign(
       identities: linked |> records() |> Map.new(&{&1.provider, &1}),
       x_connections: records(x),
       unread?: unread?
     )
     |> OnchainSteps.defaults(
       notify: false,
       bare: false,
       notice: nil,
       ens_error: nil,
       resolving: false
     )
     |> assign_ens()}
  end

  defp records({:ok, rs}), do: rs
  defp records({:error, _}), do: []

  defp assign_scope(socket, assigns) do
    scope = {assigns.current_human_id, assigns.session_lease && assigns.session_lease.lineage}

    if socket.assigns[:scope] == scope,
      do: socket,
      else:
        assign(socket,
          scope: scope,
          notice: nil,
          ens_error: nil,
          resolving: false,
          ens_name: "",
          ens_address: nil
        )
  end

  defp assign_ens(socket) do
    id = socket.assigns.identities[:ens]

    name =
      if socket.assigns.ens_name != "",
        do: socket.assigns.ens_name,
        else: (id && id.username) || ""

    assign(socket,
      ens_name: name,
      ens_address: socket.assigns.ens_address || (id && id.metadata["wallet"])
    )
  end

  def handle_event("connect_ens", %{"name" => name}, socket) when is_binary(name) do
    case ens_account(socket.assigns) do
      %{} = account -> Regents.Account.Ens.refresh(account)
      nil -> :ok
    end

    {:noreply,
     assign(socket,
       resolving: false,
       notice: "ENS refresh started for your connected wallet.",
       ens_error: nil,
       ens_name: name
     )}
  end

  defp ens_account(%{access_context: %{principal: {:human, %{} = account}}}), do: account

  defp ens_account(%{session_lease: %{lineage: lin, account_id: id}, current_human_id: id}) do
    case Regents.Account.Accounts.SessionAuthority.leased_account(lin, id) do
      {:ok, %{} = account} -> account
      %{} = account -> account
      _ -> nil
    end
  end

  defp ens_account(_), do: nil

  def render(assigns) do
    assigns =
      assign(assigns,
        x_identity: assigns.identities[:x],
        github: assigns.identities[:github],
        ens: assigns.identities[:ens]
      )

    ~H"""
    <section
      id={@id}
      class={["creator-connections", !@bare && "launchpad-form-section rg-panel rg-panel--surface"]}
    >
      <header :if={!@bare}>
        <div>
          <Regent.Structure.section_bar>
            <h2 class="rg-section-bar__label">Creator connections</h2>
          </Regent.Structure.section_bar>
        </div>
      </header>
      <p :if={!@bare}>
        Gain credibility by connecting reputation to your stablecoin / agent business
      </p>
      <p :if={@unread?} role="alert">
        Your connections could not be read just now. Refresh this page to try again.
      </p>
      <.x_connections id={"#{@id}-x"} x_identity={@x_identity} connections={@x_connections}>
        <.connection
          label="GitHub"
          icon={:github}
          name={@github && @github.username}
          href={@github && "https://github.com/#{URI.encode_www_form(@github.username)}"}
        >
          <:actions>
            <RegentsWeb.Autolaunch.Components.AutolaunchHelpers.connections_link label={
              if @github, do: "Manage", else: "Connect"
            } />
          </:actions>
        </.connection>
        <.connection
          label="ENS"
          icon={:ens}
          name={@ens && @ens.username}
          href={@ens && "https://app.ens.domains/#{URI.encode_www_form(@ens.username)}"}
          detail={@ens && @ens_address && "Resolves to #{RegentFormat.short_address(@ens_address)}"}
        >
          <:actions>
            <Regent.Primitives.button
              type="button"
              variant="secondary"
              aria-expanded="false"
              aria-controls={"#{@id}-ens-form"}
              phx-mounted={JS.ignore_attributes(["aria-expanded"])}
              phx-click={
                JS.toggle_attribute({"hidden", "hidden"}, to: "##{@id}-ens-form")
                |> JS.toggle_attribute({"aria-expanded", "true", "false"})
                |> JS.focus(to: "##{@id}-ens")
              }
            >{if @ens, do: "Change", else: "Connect"}</Regent.Primitives.button>
          </:actions>
          <:below>
            <form
              id={"#{@id}-ens-form"}
              phx-submit="connect_ens"
              phx-target={@myself}
              phx-mounted={JS.ignore_attributes(["hidden"])}
              class="connection__form rg-field"
              hidden
            >
              <label for={"#{@id}-ens"}>ENS name</label>
              <div class="connection__form-row">
                <input
                  id={"#{@id}-ens"}
                  name="name"
                  type="text"
                  value={@ens_name}
                  maxlength="253"
                  placeholder="yourname.eth"
                  autocomplete="off"
                  required
                  aria-invalid={@ens_error && "true"}
                  aria-describedby={if @ens_error, do: "#{@id}-ens-errors", else: "#{@id}-ens-hint"}
                />
                <Regent.Primitives.button type="submit" variant="secondary" disabled={@resolving}>{if @resolving,
                  do: "Checking…",
                  else: "Verify"}</Regent.Primitives.button>
              </div>
              <small :if={!@ens_error} id={"#{@id}-ens-hint"}>Use a name controlled by your signed-in wallet and resolving to it.</small>
              <div id={"#{@id}-ens-errors"} class="rg-field-errors" aria-live="polite">
                <p :if={@ens_error}>{@ens_error}</p>
              </div>
            </form>
          </:below>
        </.connection>
      </.x_connections>
      <p :if={@notice} role="status">{@notice}</p>
    </section>
    """
  end
end
