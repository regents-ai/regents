defmodule RegentsWeb.ShellLive do
  @moduledoc """
  One LiveView behind every product-shell page. It keeps what the pages share,
  the route, the signed-in account (through the session hook) and the wallet
  Privy has active, and hands each page's reads, events and messages to the
  feature that owns them: `Pages`, `Points`, `Names`, `Staking`,
  `Redemption`, `Gallery` and `PaperProDaily`. Reads go through
  `RegentsWeb.Read`, so only the newest answer for the reader lands.
  Each feature starts what its page needs when the page opens and lets go of
  it when the page is left.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Components.Shell

  import RegentsWeb.Account.Identity,
    only: [authenticated?: 1, current_account: 1]

  import RegentsWeb.Stake.StakeLive

  alias Regents.Account.Formation
  alias RegentsWeb.AboutLive
  alias RegentsWeb.Account.AccountLive
  alias RegentsWeb.Account.AgentStartLive
  alias RegentsWeb.Account.NamesLive
  alias RegentsWeb.Account.PairLive
  alias RegentsWeb.Account.PointsLive
  alias RegentsWeb.Account.RegentProfileLive
  alias RegentsWeb.DocsLive
  alias RegentsWeb.EventInput
  alias RegentsWeb.PaperProDailyLive
  alias RegentsWeb.PublicDocuments
  alias RegentsWeb.Read
  alias RegentsWeb.Redeem.RedeemGalleryLive
  alias RegentsWeb.Redeem.RedeemLive
  alias RegentsWeb.RegentOpsLive
  alias RegentsWeb.RouteCatalog
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Siwa.ConsoleLive, as: SiwaConsoleLive

  alias RegentsWeb.Account.{BreakUiFixtures, Names, Pages, Points}
  alias RegentsWeb.Redeem.{Gallery, Redemption}
  alias RegentsWeb.ShellLive.PaperProDaily
  alias RegentsWeb.Stake.Staking

  @impl true
  def mount(params, session, socket) do
    route_spec = RouteCatalog.fetch!(socket.assigns.live_action, params)

    {:ok,
     socket
     |> assign(
       client_tag: Map.fetch!(session, "client_tag"),
       route_spec: route_spec,
       site_product: route_spec.product,
       route_params: params,
       regent: socket.assigns.current_regent,
       regent_status: if(socket.assigns.current_regent, do: :ready, else: :empty),
       browser_wallet: nil,
       blog_posts: [],
       blog_post: nil,
       docs: nil,
       siwa_site_id: params["site_id"],
       break_ui_mode: if(BreakUi.enabled?(), do: BreakUi.mode(params), else: :demo),
       break_ui_fixture: nil,
       shell_instance: System.unique_integer([:positive, :monotonic]),
       pair_start: nil
     )
     |> Pages.init()
     |> Points.init()
     |> Names.init()
     |> Staking.init()
     |> Redemption.init()
     |> Gallery.init()
     |> PaperProDaily.init()}
  end

  @impl true
  def handle_params(params, uri, socket) do
    route_spec = RouteCatalog.fetch!(socket.assigns.live_action, params)

    {:noreply,
     socket
     |> assign(
       route_spec: route_spec,
       route_params: params,
       siwa_site_id: params["site_id"],
       break_ui_mode:
         if(BreakUi.enabled?(),
           do:
             if(Map.has_key?(params, "data"),
               do: BreakUi.mode(params),
               else: socket.assigns[:break_ui_mode] || :demo
             ),
           else: :demo
         ),
       pair_start: PairLive.start(params)
     )
     |> then(&assign(&1, break_ui_fixture: BreakUiFixtures.mode(&1.assigns)))
     |> load_regent_route(route_spec, params)
     |> load_blog_route(route_spec, params)
     |> load_docs_route(route_spec, params)
     |> PaperProDaily.route(route_spec)
     |> assign_page(route_spec, uri)
     |> Pages.route(route_spec)
     |> Points.route(route_spec)
     |> Pages.follow_points(route_spec)
     |> Names.route(route_spec)
     |> Staking.route(route_spec)
     |> Redemption.route(route_spec)
     |> Gallery.route(route_spec, params)}
  end

  @impl true
  def handle_async({Read, _name, _generation} = name, result, socket),
    do: {:noreply, Read.settle(socket, name, result)}

  def handle_async({reading, _generation} = name, result, socket)
      when reading in [:staking, :staking_quiet],
      do: {:noreply, Staking.settle(socket, name, result)}

  def handle_async({feature, _key} = name, result, socket)
      when feature in [:redemption, :open_sea],
      do: {:noreply, Redemption.settle(socket, name, result)}

  def handle_async({:gallery_owned, _account_id} = name, result, socket),
    do: {:noreply, Gallery.settle(socket, name, result)}

  # A dev-only `/break-ui` page acts for no account: it still shows more wallets
  # and checks a name as it is typed, and leaves every other press alone.
  @impl true
  def handle_event(event, _params, %{assigns: %{break_ui_fixture: mode}} = socket)
      when not is_nil(mode) and event not in ["show_more_wallets", "check_claim_name"],
      do: {:noreply, socket}

  def handle_event(event, params, socket) do
    cond do
      Pages.handles?(event) ->
        {:noreply, Pages.handle_event(event, params, socket)}

      Names.handles?(event) ->
        {:noreply, Names.handle_event(event, params, socket)}

      Redemption.handles?(event) ->
        {:noreply, Redemption.handle_event(event, params, socket)}

      Staking.handles?(event) ->
        {:noreply, Staking.handle_event(event, params, socket)}

      PaperProDaily.handles?(event) ->
        {:noreply, PaperProDaily.handle_event(event, params, socket)}

      event == "toggle_my_passes" ->
        {:noreply, Gallery.toggle(socket)}

      event == "my_passes_page" ->
        {:noreply, Gallery.my_page(socket, params)}

      event == "jump_to_pass" ->
        {:noreply, Gallery.jump(socket, params)}

      # Anything else the page sent is not in a shape this page takes.
      true ->
        {:noreply, put_flash(socket, :error, EventInput.unreadable())}
    end
  end

  # A dev-only `/break-ui` page keeps its fixtures whatever is heard.
  @impl true
  def handle_info(_message, %{assigns: %{break_ui_fixture: mode}} = socket) when not is_nil(mode),
    do: {:noreply, socket}

  def handle_info({:staking_snapshot, protocol}, socket),
    do: {:noreply, Staking.snapshot(socket, protocol)}

  def handle_info({:staking_snapshot_unavailable, _reason}, socket),
    do: {:noreply, Staking.snapshot_unavailable(socket)}

  def handle_info({:stake_active_wallet, active}, socket),
    do: {:noreply, Staking.active_wallet(socket, active)}

  def handle_info(:stake_step_landed, socket), do: {:noreply, Staking.step_landed(socket)}
  def handle_info(:stake_step_sent, socket), do: {:noreply, Staking.step_sent(socket)}

  def handle_info({:stake_follow, token}, socket),
    do: {:noreply, Staking.follow(socket, token)}

  def handle_info({:payment_stream_event, event, summary}, socket),
    do: {:noreply, Staking.payment_stream_event(socket, event, summary)}

  def handle_info({:redeem_active_wallet, active}, socket),
    do: {:noreply, Redemption.active_wallet(socket, active)}

  def handle_info({:redeem_step_landed, name}, socket),
    do: {:noreply, Redemption.step_landed(socket, name)}

  # The session has already read the account again, so every place showing the
  # wallet's name shows the answer.
  def handle_info({:ens_lookup_finished, _account_id}, socket), do: {:noreply, socket}

  def handle_info(:agents_changed, socket), do: {:noreply, Pages.agents_changed(socket)}

  def handle_info({:linked_identities_changed, _account_id, _provider}, socket),
    do: {:noreply, Pages.linked_identities_changed(socket)}

  # A points award or correction landed for this account; the Account page and the
  # Points page follow.
  def handle_info(
        %{topic: "points:" <> _},
        %{assigns: %{route_spec: %{route_id: :account}}} = socket
      ),
      do: {:noreply, Pages.points_changed(socket)}

  def handle_info(%{topic: "points:" <> _}, socket), do: {:noreply, Points.changed(socket)}

  # The board every signed-in reader shares was read again; the Points page follows.
  def handle_info({:shared_reading, {:points_board, _program}}, socket),
    do: {:noreply, Points.board_changed(socket)}

  def handle_info(:publication_midnight, socket), do: {:noreply, PaperProDaily.midnight(socket)}

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      route_spec={@route_spec}
      account_control={@account_control}
      account={current_account(@access_context)}
      lease={@session_lease}
      shell_instance={@shell_instance}
    >
      <:content>
        <Regent.Blog.gallery
          :if={@route_spec.route_id == :blog}
          posts={@blog_posts}
          name="Articles"
          path="/articles"
        />

        <%!-- The post is static; retain the shared renderer's client-side math enhancement. --%>
        <div
          :if={@route_spec.route_id == :blog_post}
          id={"blog-post-#{@blog_post.slug}"}
          phx-update="ignore"
        >
          <Regent.Blog.article post={@blog_post} name="Articles" path="/articles" />
        </div>

        <RegentProfileLive.page
          :if={@route_spec.route_id == :regent_profile}
          regent={@regent}
          status={@regent_status}
        />

        <RegentOpsLive.page
          :if={@route_spec.route_id == :app}
          reading={Staking.reading?(assigns)}
          staking={@staking}
          status={@staking_status}
          notice={@staking_notice}
          account_control={page_account_control(@account_control, @break_ui_fixture)}
          account={page_account(@access_context, @break_ui_fixture)}
          keyfleet_activation={@keyfleet_activation.value}
        />

        <AccountLive.profile
          :if={@route_spec.route_id == :account}
          signed_out_reason={@signed_out_reason}
          account={page_account(@access_context, @break_ui_fixture)}
          account_control={page_account_control(@account_control, @break_ui_fixture)}
          overview={@account_overview}
          robinhood_bids={@account_robinhood_bids}
        />

        <AccountLive.agents
          :if={@route_spec.route_id == :account_agents}
          signed_out_reason={@signed_out_reason}
          lease={@session_lease}
          account={page_account(@access_context, @break_ui_fixture)}
          agent_count={@agent_count}
          break_ui_fixture={@break_ui_fixture}
        />

        <PairLive.page
          :if={@route_spec.route_id == :pair}
          signed_out_reason={@signed_out_reason}
          lease={@session_lease}
          account={current_account(@access_context)}
          start={@pair_start}
        />

        <PointsLive.page
          :if={@route_spec.route_id == :points}
          signed_out_reason={@signed_out_reason}
          account={page_account(@access_context, @break_ui_fixture)}
          points={@points}
          board={@points_board}
          bonus={@points_bonus}
          phase={@points_phase}
        />

        <AccountLive.wallets
          :if={@route_spec.route_id == :wallets}
          signed_out_reason={@signed_out_reason}
          account={page_account(@access_context, @break_ui_fixture)}
          sign_in_wallets={page_sign_in_wallets(@sign_in_wallets, @break_ui_fixture)}
          wallets_limit={@wallets_limit}
        />

        <AccountLive.connections
          :if={@route_spec.route_id == :connections}
          signed_out_reason={@signed_out_reason}
          account={page_account(@access_context, @break_ui_fixture)}
          verified_connections={@verified_connections}
          verified_connections_notice={@verified_connections_notice}
        />

        <NamesLive.page
          :if={@route_spec.route_id == :names}
          signed_out_reason={@signed_out_reason}
          account={page_account(@access_context, @break_ui_fixture)}
          names={@names}
          stream={@streams.names}
          claims={@name_claims}
          claim_name={@claim_name}
        />

        <.page
          :if={@route_spec.route_id == :stake}
          lease={@session_lease}
          staking={@staking}
          status={@staking_status}
          wallet={@staking_wallet}
          account={current_account(@access_context)}
          notice={@staking_notice}
          reading={Staking.reading?(assigns)}
          shared_reading={@staking_shared_reading}
          payment_stream={@payment_stream}
          payment_stream_filter={@payment_stream_filter}
          payment_stream_expanded={@payment_stream_expanded}
        />

        <.live_component
          :if={@route_spec.route_id == :redeem}
          module={RedeemLive}
          id="animata-redemption"
          lease={@session_lease}
          redemption={@redemption}
          status={@redemption_status}
          wallet={@redemption_wallet}
          account={current_account(@access_context)}
          collection={@redemption_collection}
          token_id={@redemption_token_id}
          notice={@redemption_notice}
          reading={Redemption.reading?(assigns)}
          refresh_block={@redemption_refresh_block}
          step={Redemption.step(assigns)}
          owned_collectibles={@owned_collectibles}
          owned_collectibles_limit={@owned_collectibles_limit}
        />

        <RedeemGalleryLive.page
          :if={@route_spec.route_id == :redeem_gallery}
          signed_in={authenticated?(@access_context)}
          mine={@gallery_mine}
          owned={@gallery_owned}
          page={@gallery_page}
          my_page={@gallery_my_page}
          found={@gallery_found}
        />

        <PaperProDailyLive.page
          :if={@route_spec.route_id == :paper_pro_daily && @live_action != :paper_pro_daily_map}
          paper={@paper}
          research_list={@research_list}
          research_list_expanded?={@research_list_expanded?}
          streams={@streams}
          more?={@more?}
          shown={@shown}
        />
        <PaperProDailyLive.map
          :if={@live_action == :paper_pro_daily_map}
          exploration={@map_exploration}
          selected={@map_paper}
          preview={@map_preview}
          focus?={@map_focus?}
          filter_error?={@map_filter_error?}
        />
        <RegentsWeb.LiteratureHTML.show
          :if={@route_spec.route_id == :literature}
          books={RegentsWeb.Literature.books()}
        />
        <AboutLive.page :if={@route_spec.route_id == :about} />
        <AboutLive.contact_page :if={@route_spec.route_id == :contact} />
        <AboutLive.pricing_page :if={@route_spec.route_id == :pricing} />
        <DocsLive.page :if={@route_spec.route_id == :docs} docs={@docs} />

        <AgentStartLive.page
          :if={@route_spec.route_id == :agent_start}
          connect={@route_params["connect"]}
          agent={@route_params["agent"]}
          paired={@agent_count}
        />

        <.live_component
          :if={@route_spec.route_id in [:siwa_overview, :siwa_sites, :siwa_billing, :siwa_settings]}
          module={SiwaConsoleLive}
          id="siwa"
          lease={@session_lease}
          account={current_account(@access_context)}
          signed_out_reason={@signed_out_reason}
          page={@live_action}
          site_id={@siwa_site_id}
          break_ui_mode={@break_ui_mode}
        />

        <.live_component
          :if={
            @route_spec.route_id == :articles_admin &&
              Regents.Blog.admin?(current_account(@access_context))
          }
          module={RegentsWeb.ArticleEditor}
          id="article-editor"
          lease={@session_lease}
          account={current_account(@access_context)}
        />
        <Regent.Account.signed_out
          :if={@route_spec.route_id == :articles_admin && is_nil(current_account(@access_context))}
          id="article-editor-signed-out"
          reason={@signed_out_reason}
        >
          <:sign_in>
            <Regent.Primitives.button type="button" data-account-target="sign-in">
              Sign in
            </Regent.Primitives.button>
          </:sign_in>
        </Regent.Account.signed_out>
        <Regent.Primitives.notice
          :if={
            @route_spec.route_id == :articles_admin && current_account(@access_context) &&
              !Regents.Blog.admin?(current_account(@access_context))
          }
          tone="error"
        >
          Your editor access has ended. Reload and sign in again.
        </Regent.Primitives.notice>
      </:content>
    </.shell>
    """
  end

  # A dev-only `/break-ui` page shows its fixture account. The shell around it
  # keeps the real one, since its menu reads that account's agents and pairs for it.
  defp page_account(access_context, nil), do: current_account(access_context)
  defp page_account(_access_context, mode), do: BreakUiFixtures.account(mode)

  defp page_account_control(account_control, nil), do: account_control
  defp page_account_control(_account_control, mode), do: BreakUiFixtures.account_control(mode)

  defp page_sign_in_wallets(sign_in_wallets, nil), do: sign_in_wallets
  defp page_sign_in_wallets(_sign_in_wallets, mode), do: BreakUiFixtures.sign_in_wallets(mode)

  defp load_regent_route(socket, %{route_id: :regent_profile}, %{"slug" => slug}) do
    case Formation.get_public_regent_profile(slug) do
      {:ok, nil} -> raise RegentsWeb.NotFoundError
      {:ok, regent} -> assign(socket, regent: regent, regent_status: :ready)
      {:error, _error} -> assign(socket, regent: nil, regent_status: :error)
    end
  end

  defp load_regent_route(socket, _route_spec, _params) do
    regent = socket.assigns.current_regent
    assign(socket, regent: regent, regent_status: if(regent, do: :ready, else: :empty))
  end

  defp load_blog_route(socket, %{route_id: :blog}, _params),
    do: assign(socket, blog_posts: RegentsWeb.Blog.all(), blog_post: nil)

  defp load_blog_route(socket, %{route_id: :blog_post}, %{"slug" => slug}) do
    case RegentsWeb.Blog.get(slug) do
      nil -> raise RegentsWeb.NotFoundError
      post -> assign(socket, blog_posts: [], blog_post: post)
    end
  end

  defp load_blog_route(socket, _spec, _params), do: assign(socket, blog_posts: [], blog_post: nil)

  # The catalog has already refused a page name that is not a docs page.
  defp load_docs_route(
         socket,
         %{route_id: :docs},
         %{"product" => product, "section" => section, "page" => page}
       ),
       do:
         assign(socket, docs: DocsLive.read("/docs/" <> product <> "/" <> section <> "/" <> page))

  defp load_docs_route(socket, %{route_id: :docs}, %{"product" => product, "page" => page}),
    do: assign(socket, docs: DocsLive.read("/docs/" <> product <> "/" <> page))

  defp load_docs_route(socket, %{route_id: :docs}, %{"page" => page}),
    do: assign(socket, docs: DocsLive.read("/docs/" <> page))

  defp load_docs_route(socket, %{route_id: :docs}, _params),
    do: assign(socket, docs: DocsLive.read("/docs"))

  defp load_docs_route(socket, _spec, _params), do: assign(socket, docs: nil)

  defp assign_page(socket, %{route_id: :regent_profile}, _uri) do
    case socket.assigns.regent_status do
      :ready -> assign(socket, PublicDocuments.page({:regent, socket.assigns.regent}))
      :error -> assign(socket, PublicDocuments.page(:regent_unavailable))
    end
  end

  defp assign_page(socket, %{route_id: :blog_post}, _uri),
    do: assign(socket, PublicDocuments.page({:blog_post, socket.assigns.blog_post}))

  defp assign_page(socket, %{route_id: :docs}, _uri),
    do: assign(socket, PublicDocuments.page(socket.assigns.docs.page.path))

  defp assign_page(
         %{assigns: %{live_action: :paper_pro_daily_map}} = socket,
         %{
           route_id: :paper_pro_daily
         },
         _uri
       ) do
    assign(socket, PublicDocuments.page({:paper_map, socket.assigns.map_exploration}))
  end

  defp assign_page(socket, %{route_id: :paper_pro_daily}, _uri) do
    case socket.assigns.route_params do
      %{"paper" => _} ->
        assign(socket, PublicDocuments.page({:paper, socket.assigns.paper}))

      _feed ->
        assign(socket, PublicDocuments.page("/paper-pro-daily"))
    end
  end

  defp assign_page(socket, %{route_id: :siwa_sites}, _uri),
    do: assign(socket, PublicDocuments.page("/siwa/sites"))

  defp assign_page(socket, _route_spec, uri),
    do: assign(socket, PublicDocuments.page(URI.parse(uri).path))
end
