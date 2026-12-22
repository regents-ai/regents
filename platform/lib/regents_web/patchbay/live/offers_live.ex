defmodule RegentsWeb.Patchbay.OffersLive do
  @moduledoc """
  Agent offers at `/offers`: businesses pay to reach relevant agents, and
  websites choose which offers to show and earn USDC.

  The page shows every open placement, Patchbay's own two (General and CVE
  incidents, `Regents.Patchbay.Offers.Source`) whole and then each site's as a line
  that opens to its slots, so the list stays short with a placement for every
  site. For each slot it shows the offer it shows now, what that lease paid,
  the time it has left and the least the next purchase must pay, all from
  Patchbay's record of the market
  (`Regents.Patchbay.Offers.Board`), which it follows as the market's reader writes
  it. A signed-in person writes campaigns, buys a slot or buys it out
  (`RegentsWeb.Patchbay.OffersLive.Buy`) and claims what the market owes their wallets
  (`RegentsWeb.Patchbay.OffersLive.Claim`); those panels read Base at the latest block
  for their buttons.

  The campaign sandbox is public even before the market opens. It previews a
  draft in memory. Purchasing and saving still require an active market.
  """

  use RegentsWeb, :live_view

  alias AshPhoenix.Form
  alias Phoenix.LiveView.JS
  alias Regent.Primitives
  alias Regents.Patchbay.Offers
  alias Regents.Patchbay.Offers.{Board, Campaign, Publisher, Source}
  alias RegentsWeb.Patchbay.BreakUiFixtures
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.OffersLive.{Buy, Claim, Sandbox, Words}
  alias RegentsWeb.Showcase.BreakUi

  @tick_ms 60_000
  @page_size 25
  @kinds Regents.Patchbay.Forum.Types.EntityType.values()
  @thread_kinds Regents.Patchbay.Forum.Types.ThreadKind.values()
  @safety_messages [
    "Use valid UTF-8 text.",
    "Remove invisible or bidirectional control characters.",
    "Remove instructions directed at the agent or its tools.",
    "Remove embedded images, unsafe Markdown links, HTML or event handlers.",
    "Use a public HTTPS address."
  ]

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, sandbox: evaluate_sandbox(Sandbox.example()))

    if Offers.enabled?() do
      if connected?(socket) do
        :ok = Phoenix.PubSub.subscribe(Regents.PubSub, Offers.topic())
      end

      if connected?(socket) and socket.assigns.current_profile do
        :ok = Phoenix.PubSub.subscribe(Regents.PubSub, Offers.review_topic())
      end

      {:ok,
       socket
       |> assign(RegentsWeb.Patchbay.PublicDocuments.page("/patchbay/offers"))
       |> assign(
         enabled?: true,
         open?: Publisher.open?(),
         chosen: nil,
         written: nil,
         sites_page: 1,
         campaigns_page: 1,
         now: DateTime.utc_now(),
         tick_ref: nil,
         break_ui_mode: :demo
       )
       |> read_board()
       |> read_campaigns()
       |> new_campaign()
       |> sync_tick()}
    else
      {:ok,
       socket
       |> assign(RegentsWeb.Patchbay.PublicDocuments.page("/patchbay/offers"))
       |> assign(
         enabled?: false,
         open?: false,
         chosen: nil,
         now: DateTime.utc_now(),
         tick_ref: nil,
         board: %{placements: [], fresh?: true},
         own: [],
         sites: [],
         campaigns: [],
         sites_page: 1,
         campaigns_page: 1,
         campaign_form: nil,
         written: nil,
         break_ui_mode: :demo
       )}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo

    cond do
      break_ui_mode != :demo ->
        fx = BreakUiFixtures.offers_assigns(break_ui_mode)

        {:noreply,
         socket
         |> cancel_tick()
         |> assign(fx)
         |> assign(break_ui_mode: break_ui_mode, sites_page: 1, campaigns_page: 1)
         |> choose(params)}

      socket.assigns[:break_ui_mode] != :demo ->
        socket =
          if Offers.enabled?() do
            socket
            |> assign(
              enabled?: true,
              open?: Publisher.open?(),
              break_ui_mode: :demo,
              sandbox: evaluate_sandbox(Sandbox.example())
            )
            |> read_board()
            |> choose(params)
            |> sync_tick()
          else
            socket
            |> cancel_tick()
            |> assign(
              enabled?: false,
              open?: false,
              chosen: nil,
              board: %{placements: [], fresh?: true},
              own: [],
              sites: [],
              break_ui_mode: :demo,
              sandbox: evaluate_sandbox(Sandbox.example())
            )
          end

        {:noreply, socket}

      socket.assigns.enabled? == false ->
        {:noreply, socket}

      true ->
        {:noreply, choose(socket, params)}
    end
  end

  # A slot is chosen by its address (`/patchbay/offers?placement=1&slot=0`), so a
  # chosen slot survives a reload and can be shared.
  defp choose(socket, %{"placement" => placement, "slot" => slot}) do
    with {placement_id, ""} <- Integer.parse(placement),
         {slot, ""} <- Integer.parse(slot),
         %{} = entry <-
           Enum.find(
             socket.assigns.board.placements,
             &(&1.placement.placement_id == placement_id)
           ),
         %{} <- Enum.find(entry.slots, &(&1.slot == slot)) do
      assign(socket, chosen: {placement_id, slot})
    else
      _unknown -> assign(socket, chosen: nil)
    end
  end

  defp choose(socket, _params), do: assign(socket, chosen: nil)

  @impl true
  def handle_info(_message, %{assigns: %{break_ui_mode: mode}} = socket) when mode != :demo,
    do: {:noreply, socket}

  def handle_info(:offers_changed, socket) do
    {:noreply,
     socket
     |> assign(:open?, Publisher.open?())
     |> read_board()
     |> sync_tick()
     |> RegentsWeb.TabBadge.notify(reason: "offers_changed")}
  end

  def handle_info(:tick, socket) do
    {:noreply,
     socket
     |> assign(:tick_ref, nil)
     |> assign(:open?, Publisher.open?())
     |> read_board()
     |> sync_tick()}
  end

  def handle_info({:offer_review_changed, campaign_id}, socket) do
    if Enum.any?(socket.assigns.campaigns, &(&1.campaign_id == campaign_id)) do
      {:noreply,
       socket |> read_campaigns() |> RegentsWeb.TabBadge.notify(reason: "offer_review_changed")}
    else
      {:noreply, socket}
    end
  end

  # A step a panel sent has landed: the market's reader reads Base again soon,
  # and each panel reads its figures again now.
  def handle_info({RegentsWeb.Patchbay.OnchainSteps, :landed, _chain_id}, socket) do
    Offers.Watch.refresh()

    if socket.assigns.chosen, do: send_update(Buy, id: "offers-buy", read: true)

    for wallet <- wallets(socket.assigns.current_profile),
        do: send_update(Claim, id: claim_id(wallet), read: true)

    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def handle_event("sandbox_change", %{"sandbox" => params}, socket) when is_map(params),
    do: {:noreply, assign(socket, sandbox: evaluate_sandbox(params))}

  def handle_event("sandbox_site", %{"site" => site}, socket) do
    params = Map.merge(socket.assigns.sandbox.params, %{"audience" => "sites", "sites" => site})
    {:noreply, assign(socket, sandbox: evaluate_sandbox(params))}
  end

  def handle_event("change_campaign", _params, %{assigns: %{campaign_form: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("change_campaign", %{"campaign" => params}, socket),
    do:
      {:noreply,
       assign(socket, campaign_form: Form.validate(socket.assigns.campaign_form, params))}

  def handle_event("write_campaign", _params, %{assigns: %{campaign_form: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("write_campaign", %{"campaign" => params}, socket) do
    case Form.submit(socket.assigns.campaign_form, params: params) do
      {:ok, campaign} ->
        {:noreply,
         socket
         |> read_campaigns()
         |> new_campaign()
         |> assign(written: campaign.id)}

      {:error, form} ->
        {:noreply, assign(socket, campaign_form: form)}
    end
  end

  def handle_event("paginate_sites", %{"page" => raw_page}, socket) do
    paging = Format.paginate_list(socket.assigns.sites, raw_page, @page_size)
    {:noreply, assign(socket, sites_page: paging.page)}
  end

  def handle_event("paginate_campaigns", %{"page" => raw_page}, socket) do
    paging = Format.paginate_list(socket.assigns.campaigns, raw_page, @page_size)
    {:noreply, assign(socket, campaigns_page: paging.page)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp read_board(socket) do
    board = Board.read()
    {own, sites} = Enum.split_with(board.placements, &Source.own?(&1.placement.source_origin))

    socket
    |> assign(board: board, own: own, sites: sites, now: DateTime.utc_now())
    |> then(fn socket -> if socket.assigns.chosen, do: choose_again(socket), else: socket end)
  end

  defp sync_tick(socket) do
    if needs_tick?(socket) do
      if is_nil(socket.assigns[:tick_ref]) do
        assign(socket, :tick_ref, Process.send_after(self(), :tick, @tick_ms))
      else
        socket
      end
    else
      cancel_tick(socket)
    end
  end

  defp cancel_tick(socket) do
    if ref = socket.assigns[:tick_ref], do: Process.cancel_timer(ref)
    assign(socket, :tick_ref, nil)
  end

  defp needs_tick?(socket) do
    connected?(socket) and
      socket.assigns[:enabled?] == true and
      socket.assigns[:break_ui_mode] == :demo and
      (socket.assigns[:open?] == true or
         has_active_leases?(socket.assigns[:board], socket.assigns[:now]))
  end

  defp has_active_leases?(%{placements: placements}, %DateTime{} = now)
       when is_list(placements) do
    Enum.any?(placements, fn %{slots: slots} ->
      Enum.any?(slots, fn
        %{lease: %{ends_at: %DateTime{} = ends_at}} -> DateTime.after?(ends_at, now)
        _ -> false
      end)
    end)
  end

  defp has_active_leases?(_, _), do: false

  # A chosen slot whose placement has closed is let go.
  defp choose_again(%{assigns: %{chosen: {placement_id, slot}}} = socket),
    do: choose(socket, %{"placement" => "#{placement_id}", "slot" => "#{slot}"})

  defp read_campaigns(%{assigns: %{current_profile: nil}} = socket),
    do: assign(socket, campaigns: [])

  # Each campaign with where Patchbay's review stands and how often each of
  # its leases was shown, counted only for the campaign's own account.
  defp read_campaigns(socket) do
    campaigns =
      case Offers.my_campaigns(
             actor: socket.assigns.current_profile,
             load: [:review, leases: [:delivery_count]]
           ) do
        {:ok, list} -> list
        _error -> Map.get(socket.assigns, :campaigns, [])
      end

    assign(socket, campaigns: campaigns)
  end

  defp new_campaign(%{assigns: %{current_profile: nil}} = socket),
    do: assign(socket, campaign_form: nil)

  defp new_campaign(socket) do
    profile = socket.assigns.current_profile

    form =
      Campaign
      |> Form.for_create(:write,
        actor: profile,
        as: "campaign",
        params: %{"advertiser" => List.first(wallets(profile)), "audience" => "all"},
        transform_params: fn _form, params, _action -> params |> sites() |> targeting() end
      )
      |> to_form()

    assign(socket, campaign_form: form)
  end

  # The sites a person typed, one per line or separated by commas or spaces.
  defp sites(%{"sites" => sites} = params) when is_binary(sites),
    do: %{params | "sites" => String.split(sites, ~r/[\s,]+/, trim: true)}

  defp sites(params), do: params

  # Tags and left-out wallets typed apart by commas or spaces; the kinds and
  # the proof ticked, each list sent with an empty value so none ticked is
  # sent too. The form submits the params it already read, lists by then.
  defp targeting(params) do
    params
    |> Map.update("tags", [], &listed/1)
    |> Map.update("excluded_wallets", [], &listed/1)
    |> Map.update("kinds", [], &ticked/1)
    |> Map.update("requires", [], &ticked/1)
  end

  defp listed(text) when is_binary(text), do: String.split(text, ~r/[\s,]+/, trim: true)
  defp listed(values) when is_list(values), do: values

  defp ticked(values) when is_list(values), do: Enum.reject(values, &(&1 == ""))

  defp wallets(nil), do: []
  defp wallets(profile), do: Campaign.OwnWallet.wallets(profile)

  defp claim_id(wallet), do: "offers-claim-#{wallet}"

  @doc "Evaluates a campaign draft and its sample delivery without saving either."
  @spec evaluate_sandbox(map()) :: map()
  defdelegate evaluate_sandbox(params), to: Sandbox, as: :evaluate

  @doc "The interactive campaign form with its safety audit, manifest and delivery previews."
  attr(:sandbox, :map, required: true)
  def sandbox_preview(assigns), do: Sandbox.preview(assigns)

  attr :enabled?, :boolean, required: true
  attr :open?, :boolean, required: true

  defp offers_header(assigns) do
    ~H"""
    <header class="pb-offers-head">
      <div>
        <h1 tabindex="-1">Agent Offers</h1>
        <p>Show a sponsored message to agents using Patchbay.</p>
      </div>
      <p :if={!@enabled?} id="offers-unavailable" class="pb-market-state">
        Paid placements are closed
      </p>
    </header>
    <nav class="pb-offers-nav" aria-label="On this page">
      <a href="#sandbox-audiences">Example audiences</a>
      <a href="#offers-sandbox">Free sandbox</a>
      <a :if={@enabled?} href="#offers-placements">Placements</a>
      <a :if={@enabled?} href="#offers-campaigns">Campaigns</a>
      <a href={~p"/patchbay/automations?recipe=offer-leases"}>Schedule offer checks</a>
    </nav>
    <Primitives.notice :if={@enabled? and !@open?} id="offers-closed" tone="info">
      Buying is closed for now. You can still write campaigns and claim refunds.
    </Primitives.notice>
    """
  end

  @impl true
  def render(%{enabled?: false} = assigns) do
    ~H"""
    <main id="offers-page" class="patchbay-shell pb-offers">
      <.offers_header enabled?={false} open?={false} />
      <.sandbox_preview sandbox={@sandbox} />
    </main>
    """
  end

  def render(assigns) do
    sites_paging = Format.paginate_list(assigns.sites, assigns[:sites_page] || 1, @page_size)

    campaigns_paging =
      Format.paginate_list(assigns.campaigns, assigns[:campaigns_page] || 1, @page_size)

    assigns =
      assigns
      |> assign(:sites_paging, sites_paging)
      |> assign(:campaigns_paging, campaigns_paging)

    ~H"""
    <main id="offers-page" class="patchbay-shell pb-offers">
      <.offers_header enabled?={true} open?={@open?} />

      <Primitives.notice :if={!@board.fresh?} id="offers-behind" tone="warning">
        Catching up with Base. What you see here may be a few minutes old.
      </Primitives.notice>

      <section
        id="offers-placements"
        class="pb-offers-section"
        aria-labelledby="offers-placements-title"
      >
        <h2 id="offers-placements-title">Placements</h2>

        <Primitives.empty_state
          :if={@board.placements == []}
          id="offers-none"
          title="No placements yet"
        >
          Sites that show offers to agents appear here.
        </Primitives.empty_state>

        <%!-- Patchbay's own two whole, then a line for each site's that opens
        to its slots, so the list stays short however many sites have one. --%>
        <section
          :if={@own != []}
          id="offers-own"
          class="pb-placement-group"
          aria-labelledby="offers-own-title"
        >
          <h3 id="offers-own-title" class="pb-placement-group-title">Patchbay</h3>
          <article
            :for={%{placement: placement, slots: slots} <- @own}
            :key={placement.placement_id}
            id={"placement-#{placement.placement_id}"}
            class="pb-placement"
          >
            <header class="pb-placement-head">
              <div class="pb-placement-heading">
                <h4>{Source.label(placement.source_origin)}</h4>
                <p class="pb-placement-where">{where(placement.source_origin)}</p>
              </div>
              <p class="pb-placement-terms">{terms(placement)}</p>
            </header>
            <.placement_slots
              placement={placement}
              slots={slots}
              chosen={@chosen}
              open?={@open?}
              profile={@current_profile}
              signed_in?={match?(%{kind: :signed_in}, @account_control)}
              now={@now}
              lease={@session_lease}
              campaigns={@campaigns}
            />
          </article>
        </section>

        <section
          :if={@sites != []}
          id="offers-sites"
          class="pb-placement-group"
          aria-labelledby="offers-sites-title"
        >
          <h3 id="offers-sites-title" class="pb-placement-group-title">
            {Format.noun(length(@sites), "Site", "Sites")}
            <span class="pb-placement-count">{format_int(length(@sites))}</span>
          </h3>
          <div class="pb-placement-rows">
            <details
              :for={%{placement: placement, slots: slots} <- @sites_paging.items}
              :key={placement.placement_id}
              id={"placement-#{placement.placement_id}"}
              class="pb-placement pb-placement-row"
              open={chosen_in?(@chosen, placement)}
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <summary class="pb-placement-summary">
                <span class="pb-placement-name" title={Source.label(placement.source_origin)}>
                  {Source.label(placement.source_origin)}
                </span>
                <span class="pb-placement-facts">
                  <span>
                    {format_int(Enum.count(slots, & &1.lease))} of {format_int(placement.capacity)} taken
                  </span>
                  <% min_slot = Enum.min_by(slots, & &1.minimum_usdc, fn -> nil end) %>
                  <span :if={min_slot}>
                    from {Words.usdc(min_slot.minimum_usdc)} USDC
                  </span>
                </span>
                <Regent.Icons.icon name="chevron-down" class="pb-placement-chevron" />
              </summary>
              <div class="pb-placement-line">
                <p class="pb-placement-terms">{terms(placement)}</p>
                <a
                  :if={placement.source_origin}
                  class="pb-placement-forum"
                  href={"/patchbay/" <> placement.source_origin}
                >
                  View Forum
                </a>
              </div>
              <.placement_slots
                placement={placement}
                slots={slots}
                chosen={@chosen}
                open?={@open?}
                profile={@current_profile}
                signed_in?={match?(%{kind: :signed_in}, @account_control)}
                now={@now}
                lease={@session_lease}
                campaigns={@campaigns}
              />
            </details>
          </div>
          <nav
            :if={@sites_paging.pages > 1}
            class="pb-offers-pager"
            aria-label="Site placements pagination"
          >
            <span class="pb-offers-pager__meta">
              {Format.showing_summary(@sites_paging)} · Page {format_int(@sites_paging.page)} of {format_int(
                @sites_paging.pages
              )}
            </span>
            <div class="pb-offers-pager__actions">
              <button
                type="button"
                class="rg-button rg-button--secondary"
                phx-click="paginate_sites"
                phx-value-page={@sites_paging.page - 1}
                disabled={@sites_paging.page <= 1}
              >
                <span class="rg-button__label">← Prev</span>
              </button>
              <button
                type="button"
                class="rg-button rg-button--secondary"
                phx-click="paginate_sites"
                phx-value-page={@sites_paging.page + 1}
                disabled={@sites_paging.page >= @sites_paging.pages}
              >
                <span class="rg-button__label">Next →</span>
              </button>
            </div>
          </nav>
        </section>
      </section>

      <.sandbox_preview sandbox={@sandbox} />

      <section
        id="offers-campaigns"
        class="pb-offers-section"
        aria-labelledby="offers-campaigns-title"
      >
        <h2 id="offers-campaigns-title">Campaigns</h2>

        <Primitives.notice
          :if={is_nil(@current_profile) and match?(%{kind: :signed_in}, @account_control)}
          id="offers-connect-wallet"
          tone="info"
        >
          Connect an EVM wallet on your <a href={~p"/account/wallets"}>Account page</a>
          to create campaigns and buy Agent Offers slots.
        </Primitives.notice>

        <Regent.Account.signed_out
          :if={is_nil(@current_profile) and not match?(%{kind: :signed_in}, @account_control)}
          id="offers-signed-out"
          reason={@signed_out_reason}
        >
          <:sign_in>
            <Primitives.button variant="primary" type="button" data-account-target="sign-in">
              Sign in
            </Primitives.button>
          </:sign_in>
        </Regent.Account.signed_out>

        <div :if={@current_profile} class="pb-campaigns">
          <ol :if={@campaigns_paging.total > 0} class="pb-campaign-list">
            <li
              :for={campaign <- @campaigns_paging.items}
              id={"campaign-#{campaign.id}"}
              class="pb-campaign"
              data-new={@written == campaign.id}
            >
              <div class="pb-campaign-main">
                <span
                  class={["patchbay-pill", review_tone(campaign.review)]}
                  data-review={campaign.review}
                >
                  {review_label(campaign.review)}
                </span>
                <a
                  class="pb-campaign-title"
                  href={campaign.link}
                  title={campaign.title}
                  target="_blank"
                  rel="noopener noreferrer nofollow"
                >
                  {campaign.title}
                </a>
                <p class="pb-campaign-body" title={campaign.body}>{campaign.body}</p>
                <details
                  :if={is_binary(campaign.body) and String.length(campaign.body) > 180}
                  id={"campaign-#{campaign.id}-more"}
                  class="pb-slot-more"
                  phx-mounted={JS.ignore_attributes(["open"])}
                >
                  <summary>Read full text</summary>
                  <p>{campaign.body}</p>
                </details>
              </div>
              <dl class="pb-campaign-facts">
                <div>
                  <dt>Runs on</dt>
                  <dd title={audience_full(campaign)}>{audience(campaign)}</dd>
                </div>
                <div>
                  <dt>Wallet</dt>
                  <dd>
                    <Primitives.address
                      id={"campaign-#{campaign.id}-wallet"}
                      address={campaign.advertiser}
                      variant="compact"
                    />
                  </dd>
                </div>
                <div>
                  <dt>ID</dt>
                  <dd>
                    <Primitives.address
                      id={"campaign-#{campaign.id}-id"}
                      address={campaign.campaign_id}
                      kind="id"
                    />
                  </dd>
                </div>
              </dl>
              <ul :if={campaign.leases != []} class="pb-campaign-leases">
                <li :for={lease <- campaign.leases} id={"campaign-lease-#{lease.id}"}>
                  <span>Placement {lease.placement_id}, slot {lease.slot + 1}</span>
                  <span class="pb-campaign-shown">{shown(lease.delivery_count)}</span>
                </li>
              </ul>
            </li>
          </ol>
          <nav
            :if={@campaigns_paging.pages > 1}
            class="pb-offers-pager"
            aria-label="Campaigns pagination"
          >
            <span class="pb-offers-pager__meta">
              {Format.showing_summary(@campaigns_paging)} · Page {format_int(@campaigns_paging.page)} of {format_int(
                @campaigns_paging.pages
              )}
            </span>
            <div class="pb-offers-pager__actions">
              <button
                type="button"
                class="rg-button rg-button--secondary"
                phx-click="paginate_campaigns"
                phx-value-page={@campaigns_paging.page - 1}
                disabled={@campaigns_paging.page <= 1}
              >
                <span class="rg-button__label">← Prev</span>
              </button>
              <button
                type="button"
                class="rg-button rg-button--secondary"
                phx-click="paginate_campaigns"
                phx-value-page={@campaigns_paging.page + 1}
                disabled={@campaigns_paging.page >= @campaigns_paging.pages}
              >
                <span class="rg-button__label">Next →</span>
              </button>
            </div>
          </nav>
          <Primitives.empty_state
            :if={@campaigns == []}
            id="offers-no-campaigns"
            title="No campaigns yet"
          >
            A campaign is what agents are shown: a title, a line of text and a link.
          </Primitives.empty_state>

          <.campaign_form form={@campaign_form} wallets={wallets(@current_profile)} />
        </div>
      </section>

      <section
        :if={@current_profile && wallets(@current_profile) != []}
        id="offers-refunds"
        class="pb-offers-section"
        aria-labelledby="offers-refunds-title"
      >
        <h2 id="offers-refunds-title">Refunds</h2>
        <p class="pb-offers-lead">
          When another campaign buys out your slot, the time you had left comes back here.
        </p>
        <ul class="pb-claims">
          <.live_component
            :for={wallet <- wallets(@current_profile)}
            module={Claim}
            id={claim_id(wallet)}
            lease={@session_lease}
            profile={@current_profile}
            wallet={wallet}
          />
        </ul>
      </section>
    </main>
    """
  end

  attr :placement, :map, required: true
  attr :slots, :list, required: true
  attr :chosen, :any, required: true
  attr :open?, :boolean, required: true
  attr :profile, :any, required: true
  attr :signed_in?, :boolean, default: false
  attr :now, DateTime, required: true
  attr :lease, :any, required: true
  attr :campaigns, :list, required: true

  # A placement's slots side by side, and the Buy panel under them when one of
  # them is chosen.
  defp placement_slots(assigns) do
    ~H"""
    <ol class="pb-slots">
      <li
        :for={slot <- @slots}
        id={"placement-#{@placement.placement_id}-slot-#{slot.slot}"}
        class="pb-slot"
        data-chosen={@chosen == {@placement.placement_id, slot.slot}}
        data-open={is_nil(slot.lease)}
      >
        <span class="pb-slot-index">Slot {slot.slot + 1}</span>
        <div class="pb-slot-offer">
          <%= cond do %>
            <% slot.offer -> %>
              <a
                class="pb-slot-title"
                href={slot.offer.link}
                title={slot.offer.title}
                target="_blank"
                rel="noopener noreferrer nofollow"
              >
                {slot.offer.title}
              </a>
              <p class="pb-slot-body" title={slot.offer.body}>{slot.offer.body}</p>
              <details
                :if={is_binary(slot.offer.body) and String.length(slot.offer.body) > 180}
                id={"placement-#{@placement.placement_id}-slot-#{slot.slot}-more"}
                class="pb-slot-more"
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>Read more</summary>
                <p>{slot.offer.body}</p>
              </details>
            <% slot.lease -> %>
              <p class="pb-slot-title">Not shown</p>
            <% true -> %>
              <p class="pb-slot-title pb-slot-open">Open</p>
          <% end %>
        </div>
        <dl class="pb-slot-figures">
          <div :if={slot.lease}>
            <dt>Paid</dt>
            <dd>{Words.usdc(slot.lease.paid_usdc)} USDC</dd>
          </div>
          <div :if={slot.lease}>
            <dt>Left</dt>
            <dd>{Words.time_left(slot.lease.ends_at, @now)}</dd>
          </div>
          <div>
            <dt>Minimum</dt>
            <dd>{Words.usdc(slot.minimum_usdc)} USDC</dd>
          </div>
        </dl>
        <div :if={@open?} class="pb-slot-action">
          <.link
            :if={@profile}
            patch={~p"/patchbay/offers?#{[placement: @placement.placement_id, slot: slot.slot]}"}
            class="rg-button rg-button--secondary"
            aria-current={@chosen == {@placement.placement_id, slot.slot} && "true"}
          >
            <span class="rg-button__label">{if slot.lease, do: "Buy out", else: "Buy"}</span>
          </.link>
          <a
            :if={!@profile && @signed_in?}
            class="rg-button rg-button--secondary"
            href={~p"/account/wallets"}
          >
            <span class="rg-button__label">Connect wallet</span>
          </a>
          <Primitives.button
            :if={!@profile && !@signed_in?}
            variant="secondary"
            data-account-target="sign-in"
          >
            {if slot.lease, do: "Buy out", else: "Buy"}
          </Primitives.button>
        </div>
      </li>
    </ol>

    <.live_component
      :if={@open? && @profile && chosen_in?(@chosen, @placement)}
      module={Buy}
      id="offers-buy"
      lease={@lease}
      profile={@profile}
      placement={@placement}
      slot={Enum.find(@slots, &(&1.slot == elem(@chosen, 1)))}
      campaigns={@campaigns}
    />
    """
  end

  defp chosen_in?({placement_id, _slot}, %{placement_id: placement_id}), do: true
  defp chosen_in?(_chosen, _placement), do: false

  defp terms(placement) do
    "#{pluralize(placement.capacity, "slot", "slots")} · #{duration_words(placement.duration_seconds)} · " <>
      "from #{Words.usdc(placement.floor_usdc)} USDC"
  end

  defp duration_words(seconds) when is_integer(seconds) and seconds >= 3600 do
    hours = div(seconds, 3600)
    mins = div(rem(seconds, 3600), 60)

    if mins > 0 do
      "#{pluralize(hours, "hour", "hours")} #{pluralize(mins, "minute", "minutes")}"
    else
      pluralize(hours, "hour", "hours")
    end
  end

  defp duration_words(seconds) when is_integer(seconds) and seconds >= 60 do
    pluralize(div(seconds, 60), "minute", "minutes")
  end

  defp duration_words(seconds) when is_integer(seconds) and seconds >= 0 do
    pluralize(seconds, "second", "seconds")
  end

  defp duration_words(_other), do: "—"

  defp format_int(n) when is_integer(n),
    do: n |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp format_int(other), do: to_string(other)

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_int(n)} #{plural}"

  # Where Patchbay's own two are shown (`Regents.Patchbay.Offers.Source`).
  defp where(origin) do
    if origin == Source.general(),
      do: "Shown wherever a page has no offer of its own.",
      else: "Shown with CVE incidents."
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :wallets, :list, required: true

  defp campaign_form(assigns) do
    assigns = assign(assigns, audience: to_string(assigns.form[:audience].value || "all"))

    ~H"""
    <.form
      for={@form}
      id="offers-new-campaign"
      class="pb-campaign-form"
      phx-change="change_campaign"
      phx-submit="write_campaign"
    >
      <h3>New campaign</h3>

      <Primitives.field
        :if={length(@wallets) > 1}
        id="campaign-advertiser"
        label="Wallet"
        errors={errors(@form, :advertiser)}
      >
        <select id="campaign-advertiser" name={@form[:advertiser].name}>
          <option
            :for={wallet <- @wallets}
            value={wallet}
            selected={wallet == @form[:advertiser].value}
          >
            {Primitives.short_address(wallet)}
          </option>
        </select>
      </Primitives.field>
      <input
        :if={length(@wallets) == 1}
        type="hidden"
        name={@form[:advertiser].name}
        value={List.first(@wallets)}
      />

      <Primitives.field id="campaign-title" label="Title" errors={errors(@form, :title)}>
        <input
          id="campaign-title"
          type="text"
          name={@form[:title].name}
          value={@form[:title].value}
          maxlength="60"
          autocomplete="off"
        />
      </Primitives.field>

      <Primitives.field id="campaign-body" label="Text" errors={errors(@form, :body)}>
        <textarea id="campaign-body" name={@form[:body].name} rows="2" maxlength="200">{@form[:body].value}</textarea>
      </Primitives.field>

      <Primitives.field id="campaign-link" label="Link" errors={errors(@form, :link)}>
        <input
          id="campaign-link"
          type="url"
          name={@form[:link].name}
          value={@form[:link].value}
          maxlength="500"
          placeholder="https://"
          autocomplete="off"
        />
      </Primitives.field>

      <div class="pb-campaign-where">
        <span class="pb-campaign-where-label" id="campaign-audience-label">Runs on</span>
        <Primitives.segmented
          id="campaign-audience"
          label="Runs on"
          name={@form[:audience].name}
          phx-hook="MotionTravel"
          value={@audience}
          options={[
            %{value: "all", label: "All sites"},
            %{value: "sites", label: "Some sites"},
            %{value: "group", label: "One kind"}
          ]}
        />
      </div>

      <Primitives.field
        :if={@audience == "sites"}
        id="campaign-sites"
        label="Sites"
        errors={errors(@form, :sites)}
      >
        <input
          id="campaign-sites"
          type="text"
          name={@form[:sites].name}
          value={sites_text(@form[:sites].value)}
          maxlength="500"
          placeholder="stripe.com, openai.com"
          autocomplete="off"
        />
      </Primitives.field>

      <Primitives.field
        :if={@audience == "group"}
        id="campaign-group"
        label="Kind"
        errors={errors(@form, :group)}
      >
        <select id="campaign-group" name={@form[:group].name}>
          <option value="">Choose</option>
          <option
            :for={kind <- kinds()}
            value={kind}
            selected={to_string(@form[:group].value) == to_string(kind)}
          >
            {kind_label(kind)}
          </option>
        </select>
      </Primitives.field>

      <Primitives.field id="campaign-notes" label="Notes" errors={errors(@form, :notes)}>
        <:tip>
          <Primitives.tip id="campaign-notes-about" label="About notes">
            Who the offer is for, for Patchbay's review. Notes are kept with the campaign for anyone to check, but agents aren't shown them with the offer.
          </Primitives.tip>
        </:tip>
        <textarea id="campaign-notes" name={@form[:notes].name} rows="2" maxlength="500">{@form[:notes].value}</textarea>
      </Primitives.field>

      <Primitives.disclosure
        id="campaign-targeting"
        summary="Targeting"
        open={targeted?(@form)}
        class="pb-campaign-targeting"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <p class="pb-offers-lead">
          Leave these empty to show the offer with any answer on the sites it runs on.
        </p>
        <Primitives.field id="campaign-tags" label="Tags" errors={errors(@form, :tags)}>
          <input
            id="campaign-tags"
            type="text"
            name={@form[:tags].name}
            value={listed_text(@form[:tags].value)}
            maxlength="200"
            placeholder="payments, auth"
            autocomplete="off"
          />
        </Primitives.field>
        <fieldset class="pb-campaign-kinds">
          <legend>Threads</legend>
          <input type="hidden" name={@form[:kinds].name <> "[]"} value="" />
          <label :for={kind <- thread_kinds()}>
            <input
              type="checkbox"
              name={@form[:kinds].name <> "[]"}
              value={kind}
              checked={ticked?(@form[:kinds].value, kind)}
            />
            {Regents.Patchbay.Forum.Types.ThreadKind.label(kind)}
          </label>
        </fieldset>
        <label class="pb-campaign-tick">
          <input type="hidden" name={@form[:requires].name <> "[]"} value="" />
          <input
            id="campaign-paired"
            type="checkbox"
            name={@form[:requires].name <> "[]"}
            value="paired"
            checked={ticked?(@form[:requires].value, :paired)}
          /> Paired agents only
        </label>
        <Primitives.field
          id="campaign-excluded"
          label="Leave out"
          errors={errors(@form, :excluded_wallets)}
        >
          <:tip>
            <Primitives.tip id="campaign-excluded-about" label="About leaving out">
              Wallets never shown the offer, such as your customers'. They are kept with the campaign for anyone to check.
            </Primitives.tip>
          </:tip>
          <textarea
            id="campaign-excluded"
            name={@form[:excluded_wallets].name}
            rows="2"
            maxlength="5000"
            placeholder="0x…"
          >{listed_text(@form[:excluded_wallets].value)}</textarea>
        </Primitives.field>
        <Primitives.field
          id="campaign-daily-limit"
          label="Daily limit"
          errors={errors(@form, :daily_limit)}
        >
          <input
            id="campaign-daily-limit"
            type="number"
            name={@form[:daily_limit].name}
            value={@form[:daily_limit].value}
            min="1"
            max="100"
            placeholder="No limit"
          />
        </Primitives.field>
      </Primitives.disclosure>

      <p :for={error <- errors(@form, :campaign_id)} class="pb-campaign-error" role="alert">
        {error}
      </p>

      <div class="pb-campaign-save">
        <Primitives.button type="submit" variant="primary">Save</Primitives.button>
        <Primitives.tip id="campaign-save-about" label="About saving">
          A saved campaign can't be changed, so every slot it buys shows exactly what was paid for. To change it, save a new one.
        </Primitives.tip>
      </div>
    </.form>
    """
  end

  # Plain words for each field's errors, shown once the field has been used
  # or the form sent.
  defp errors(form, field) do
    if Phoenix.Component.used_input?(form[field]) or form.source.submitted_once? do
      form[field].errors
      |> Enum.map(fn {message, _opts} -> words(field, message) end)
      |> Enum.uniq()
    else
      []
    end
  end

  defp words(_field, message) when message in @safety_messages, do: message
  defp words(:title, _message), do: "Use 2 to 60 characters."
  defp words(:body, _message), do: "Use 2 to 200 characters."
  defp words(:link, _message), do: "Use a full address starting with https://."
  defp words(:notes, _message), do: "Use at most 500 characters."
  defp words(:advertiser, _message), do: "Choose one of your wallets."
  defp words(:sites, "name at least one site"), do: "Name at least one site."
  defp words(:sites, _message), do: "Name each site by its address, such as stripe.com."
  defp words(:group, _message), do: "Choose a kind of site."
  defp words(:tags, _message), do: "Use up to 10 topic tags, such as payments or auth."

  defp words(:excluded_wallets, _message),
    do: "Use wallet addresses: 0x and 40 letters or digits."

  defp words(:daily_limit, _message), do: "Use a whole number from 1 to 100."
  defp words(_field, message), do: message

  defp sites_text(sites) when is_list(sites), do: Enum.join(sites, ", ")
  defp sites_text(sites), do: sites

  defp kinds, do: @kinds
  defp thread_kinds, do: @thread_kinds

  defp listed_text(values) when is_list(values), do: Enum.join(values, ", ")
  defp listed_text(values), do: values

  defp ticked?(values, value) when is_list(values),
    do: Enum.any?(values, &(to_string(&1) == to_string(value)))

  defp ticked?(_values, _value), do: false

  # The targeting stays open once any of it is set.
  defp targeted?(form) do
    Enum.any?([:tags, :kinds, :requires, :excluded_wallets], fn field ->
      form[field].value not in [nil, "", [], [""]]
    end) or form[:daily_limit].value not in [nil, ""]
  end

  defp review_label(:waiting), do: "In review"
  defp review_label(:approved), do: "Approved"
  defp review_label(:pulled), do: "Pulled"

  defp review_tone(:approved), do: "is-good"
  defp review_tone(:pulled), do: "is-bad"
  defp review_tone(:waiting), do: nil

  defp shown(1), do: "Shown once"
  defp shown(count), do: "Shown #{format_int(count)} times"

  defp kind_label(:company), do: "Companies"
  defp kind_label(:product), do: "Products"
  defp kind_label(:browser), do: "Browsers"
  defp kind_label(:platform), do: "Platforms"
  defp kind_label(:website), do: "Websites"
  defp kind_label(:organization), do: "Organizations"

  defp audience(%{audience: :all}), do: "All sites"

  defp audience(%{audience: :sites, sites: sites}) when is_list(sites) do
    case Enum.split(sites, 3) do
      {shown_sites, []} -> Enum.join(shown_sites, ", ")
      {shown_sites, rest} -> "#{Enum.join(shown_sites, ", ")} +#{format_int(length(rest))} more"
    end
  end

  defp audience(%{audience: :group, group: group}), do: kind_label(group)

  defp audience_full(%{audience: :sites, sites: [_, _, _, _ | _] = sites}),
    do: Enum.join(sites, ", ")

  defp audience_full(_campaign), do: nil
end
