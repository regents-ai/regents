defmodule RegentsWeb.Cloak.DeviceLinkLive do
  @moduledoc """
  Browser approval page (`/device-link/:link_id`) for Cloak Desktop device-link
  QR URLs.

  Displays the requesting device label, platform, short code, and read-only
  scope boundary to the signed-in account holder with Approve / Deny actions,
  following live challenge status updates over `Phoenix.PubSub`.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Components.PageHead, only: [page_head: 1]
  import RegentsWeb.Components.Shell, only: [site_bar: 1]

  alias Regent.Primitives, as: P
  alias Regents.Cloak.{DeviceLinkChallenge, TrioWorkflows}
  alias RegentsWeb.Account.Identity

  @impl true
  def mount(%{"link_id" => link_id}, _session, socket) do
    socket =
      socket
      |> assign(
        page_title: "Device Link",
        page_description:
          "Approve or deny a Cloak Desktop link request for your Regents account.",
        site_product: "cloak",
        link_id: link_id,
        challenge: nil,
        status: :loading,
        notice: nil
      )
      |> load_challenge()

    {:ok, socket}
  end

  @impl true
  def handle_event("decide", %{"decision" => decision}, socket)
      when decision in ["approve", "deny"] do
    account = Identity.current_account(socket.assigns.access_context)
    human = Identity.human_actor(socket)

    case {account, human, socket.assigns.challenge} do
      {%{}, %{}, %DeviceLinkChallenge{} = challenge} ->
        {:noreply, apply_decision(socket, challenge, decision, human, account)}

      _ ->
        {:noreply, assign(socket, notice: %{tone: :error, message: "Sign in to respond."})}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:device_link_updated, _link_id, _status}, socket) do
    {:noreply, load_challenge(socket)}
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :account, Identity.current_account(assigns.access_context))

    ~H"""
    <div id="device-link-shell" class="rg-sheet regents-frame">
      <.site_bar
        product="cloak"
        account_control={@account_control}
        current_path={@current_path}
      />
      <div id="app-shell-scroller" tabindex="-1">
        <main id="route-content">
          <article id="device-link-page" class="account-page rg-utility">
            <.page_head title="Device Link">
              <:tip>Review this Cloak Desktop request before approving access.</:tip>
            </.page_head>

            <Regent.Account.signed_out
              :if={is_nil(@account)}
              id="device-link-signed-out"
              reason={@signed_out_reason}
            >
              <:sign_in>
                <P.button type="button" data-account-target="sign-in">
                  Sign in
                </P.button>
              </:sign_in>
            </Regent.Account.signed_out>

            <section :if={@account} id="device-link-card" class="account-panel">
              <P.notice :if={@notice} tone={if(@notice.tone == :error, do: "error", else: "info")}>
                {@notice.message}
              </P.notice>

              <P.notice :if={@status == :not_found} tone="error">
                Device-link request was not found or belongs to another account.
              </P.notice>

              <P.notice :if={@status == :unavailable} tone="error">
                Device-link status could not be loaded. Refresh and try again.
              </P.notice>

              <%= if @challenge do %>
                <% effective = DeviceLinkChallenge.effective_status(@challenge) %>
                <dl id="device-link-details">
                  <div>
                    <dt>Device</dt>
                    <dd>{@challenge.device_label}</dd>
                  </div>
                  <div>
                    <dt>Platform</dt>
                    <dd>{@challenge.platform}</dd>
                  </div>
                  <div>
                    <dt>Code</dt>
                    <dd><code>{@challenge.short_code}</code></dd>
                  </div>
                  <div :if={@challenge.tailscale_origin}>
                    <dt>Tailscale</dt>
                    <dd><code>{@challenge.tailscale_origin}</code></dd>
                  </div>
                  <div>
                    <dt>Scope</dt>
                    <dd>
                      Read-only account and directory access. Linked devices never receive private
                      keys or signing authority.
                    </dd>
                  </div>
                  <div>
                    <dt>Status</dt>
                    <dd id="device-link-status">{effective}</dd>
                  </div>
                </dl>

                <div :if={effective == "pending"} id="device-link-actions">
                  <P.button
                    type="button"
                    phx-click="decide"
                    phx-value-decision="approve"
                  >
                    Approve
                  </P.button>
                  <P.button
                    type="button"
                    variant="secondary"
                    phx-click="decide"
                    phx-value-decision="deny"
                  >
                    Deny
                  </P.button>
                </div>

                <P.notice :if={effective == "approved"}>
                  Device approved. Return to Cloak Desktop to finish linking.
                </P.notice>
                <P.notice :if={effective == "consumed"}>
                  Device linked to your Regents account.
                </P.notice>
                <P.notice :if={effective == "denied"} tone="error">
                  Device link request was denied.
                </P.notice>
                <P.notice :if={effective == "expired"} tone="error">
                  Device link request expired. Start a fresh link from Cloak Desktop.
                </P.notice>
              <% end %>
            </section>
          </article>
        </main>
        <RegentsWeb.Layouts.product_links />
      </div>
    </div>
    """
  end

  defp load_challenge(socket) do
    case Identity.human_actor(socket) do
      nil -> assign(socket, challenge: nil, status: :signed_out)
      human -> fetch_challenge(socket, human)
    end
  end

  defp fetch_challenge(socket, human) do
    case TrioWorkflows.lookup_challenge(socket.assigns.link_id, human) do
      {:ok, %DeviceLinkChallenge{} = challenge} ->
        if connected?(socket), do: TrioWorkflows.subscribe_device_link(challenge.link_id)
        assign(socket, challenge: challenge, status: :ready)

      {:ok, nil} ->
        assign(socket, challenge: nil, status: :not_found)

      {:error, _reason} ->
        assign(socket, challenge: nil, status: :unavailable)
    end
  end

  defp apply_decision(socket, challenge, "approve", human, account) do
    case TrioWorkflows.approve_device_link(challenge, human, account) do
      {:ok, %{challenge: approved}} ->
        assign(socket,
          challenge: approved,
          notice: %{tone: :info, message: "Device approved."}
        )

      {:error, _reason} ->
        socket
        |> load_challenge()
        |> assign(notice: %{tone: :error, message: "Challenge could not be approved."})
    end
  end

  defp apply_decision(socket, challenge, "deny", human, _account) do
    case TrioWorkflows.deny_device_link(challenge, human) do
      {:ok, denied} ->
        assign(socket,
          challenge: denied,
          notice: %{tone: :info, message: "Device link denied."}
        )

      {:error, _reason} ->
        socket
        |> load_challenge()
        |> assign(notice: %{tone: :error, message: "Challenge could not be denied."})
    end
  end
end
