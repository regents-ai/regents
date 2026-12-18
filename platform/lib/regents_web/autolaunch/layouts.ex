defmodule RegentsWeb.Autolaunch.Layouts do
  @moduledoc false
  use RegentsWeb, :html
  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Account.Accounts
  alias RegentsWeb.Autolaunch.Components.HomeProducts
  alias RegentsWeb.Components.Shell

  attr :current_path, :string, required: true
  attr :account_control, AccountControl, required: true
  attr :inner_content, :any, required: true

  def app(assigns) do
    ~H"""
    <a class="shell-skip" href="#shell-content">Skip to content</a>
    <Shell.site_bar
      product="autolaunch"
      account_control={@account_control}
      current_path={@current_path}
    />
    <Regent.Structure.frame class="shell">
      <Regent.Structure.row class="shell-body" rail={false}>
        <div class="shell-main">
          <main id="shell-content" class="shell-content" tabindex="-1">
            <%= if assigns[:live_action] in [:home_calls, :home_options] do %>
              <div id="home-explore" class="home-page home-explore-page">
                <HomeProducts.workspace
                  active={@live_action}
                  local_lab={Regents.Autolaunch.Lab.test_chain?()}
                  trade?={Regents.Autolaunch.Trade.Catalog.enabled?()}
                >
                  {@inner_content}
                </HomeProducts.workspace>
              </div>
            <% else %>
              {@inner_content}
            <% end %>
          </main>
          <.product_links id="shell-footer" />
        </div>
      </Regent.Structure.row>
    </Regent.Structure.frame>
    """
  end

  def on_mount(:account, _params, session, socket) do
    {:cont,
     socket
     |> assign(:client_key, session["client_tag"] || "anonymous")
     |> Phoenix.LiveView.attach_hook(:linked_identities, :handle_info, fn
       {:watch_linked_identities, module, id}, socket ->
         {:halt, watch_linked_identities(socket, module, id)}

       {:linked_identities_changed, _account_id, _provider}, socket ->
         case linked_identity_watchers(socket) do
           [] ->
             {:cont, socket}

           watchers ->
             for {module, id} <- watchers do
               Phoenix.LiveView.send_update(module, id: id, refresh_x: true)
             end

             {:halt, socket}
         end

       _other, socket ->
         {:cont, socket}
     end)}
  end

  defp watch_linked_identities(socket, module, id) do
    watchers = MapSet.put(socket.private[:linked_identity_watchers] || MapSet.new(), {module, id})

    socket =
      if socket.private[:linked_identities_subscribed?] do
        socket
      else
        case {Phoenix.LiveView.connected?(socket), socket.assigns[:access_context]} do
          {true, %{principal: {:human, %{id: account_id}}}} when is_integer(account_id) ->
            Accounts.subscribe_linked_identities(account_id)
            Phoenix.LiveView.put_private(socket, :linked_identities_subscribed?, true)

          _other ->
            socket
        end
      end

    Phoenix.LiveView.put_private(socket, :linked_identity_watchers, watchers)
  end

  defp linked_identity_watchers(socket) do
    case socket.private[:linked_identity_watchers] do
      %MapSet{} = watchers -> MapSet.to_list(watchers)
      _none -> []
    end
  end

  attr :rest, :global

  def product_links(assigns) do
    ~H"""
    <RegentsWeb.Components.SiteFooter.footer product="autolaunch" {@rest}>
      <a href={~p"/autolaunch/changelog"}>Changelog</a>
    </RegentsWeb.Components.SiteFooter.footer>
    """
  end
end
