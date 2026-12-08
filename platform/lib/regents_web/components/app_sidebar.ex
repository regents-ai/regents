defmodule RegentsWeb.Components.AppSidebar do
  @moduledoc false

  use Phoenix.Component

  alias RegentsWeb.RouteCatalog

  @regents_paths ~w(/app /account /stake /redeem /pair /regents /docs /agents /start /siwa /admin)
  @autolaunch_paths ~w(/autolaunch/app /autolaunch/auctions /autolaunch/tokens
    /autolaunch/portfolio /autolaunch/create /autolaunch/earn /autolaunch/trade
    /autolaunch/agent-business /autolaunch/stock /autolaunch/convert /autolaunch/stocks
    /autolaunch/upcoming /autolaunch/regent /autolaunch/docs /autolaunch/agents
    /autolaunch/how-it-works)
  @techtree_paths ~w(/techtree/app /techtree/results /techtree/wallet-bench /techtree/train
    /techtree/climbs /techtree/account/orders /techtree/account/projects /techtree/docs
    /techtree/agents /techtree/services /techtree/formal /techtree/examples /techtree/watchdog)
  @keyfleet_paths ~w(/keyfleet/app /keyfleet/activate /keyfleet/personal /keyfleet/leader /keyfleet/influencer /keyfleet/trading
    /keyfleet/automations /keyfleet/skills /keyfleet/classic /keyfleet/syndicate
    /keyfleet/cascade /keyfleet/accelerant /keyfleet/fleets /keyfleet/docs /keyfleet/agents)
  @patchbay_public ~w(about blog changelog privacy terms)

  def workspace?("/patchbay/" <> rest) do
    hd(String.split(rest, "/", parts: 2)) not in @patchbay_public
  end

  def workspace?(path) when is_binary(path) do
    Enum.any?(
      @regents_paths ++ @autolaunch_paths ++ @techtree_paths ++ @keyfleet_paths,
      &under?(path, &1)
    )
  end

  def workspace?(_path), do: false

  attr(:path, :string, required: true)
  attr(:product, :string, required: true)
  attr(:section_path, :string, default: nil)
  attr(:extra_links, :list, default: [])
  attr(:guides, :map, default: nil)
  slot(:controls, required: true)

  def bar(assigns) do
    account? = under?(assigns.path, "/account")
    product = if assigns.product == "protocol", do: "regents", else: assigns.product

    {current, other} =
      Enum.split_with(groups(), fn {slug, _, _, _} ->
        !account? and !assigns.guides and slug == product
      end)

    assigns =
      assign(assigns,
        account?: account?,
        current_groups: current,
        other_groups: other,
        account_tabs: Enum.reject(RouteCatalog.account_tabs(), &(&1.path == "/account"))
      )

    ~H"""
    <div
      id="workspace-bar"
      class="workspace-bar"
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["data-collapsed", "data-mobile-open"])}
    >
      <.account_link
        account?={@account?}
        class="workspace-bar__account"
        aria-label="Account"
        aria-current={@path == "/account" && "page"}
      >
        <Regent.Icons.icon name="user-round" />
        <span>Account</span>
      </.account_link>
      <button
        type="button"
        class="workspace-toggle"
        aria-controls="workspace-sidebar"
        aria-expanded="true"
        aria-label="Collapse sidebar"
        id="workspace-sidebar-toggle"
        phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["aria-expanded", "aria-label"])}
        data-workspace-toggle
      >
        <span class="workspace-toggle__line"></span>
        <Regent.Icons.icon name="chevron-left" class="workspace-toggle__collapse" />
        <Regent.Icons.icon name="chevron-right" class="workspace-toggle__expand" />
        <Regent.Icons.icon name="menu" class="workspace-toggle__menu" />
        <span class="workspace-toggle__tip" aria-hidden="true">
          <span class="workspace-toggle__collapse">Collapse</span>
          <span class="workspace-toggle__expand">Expand</span>
        </span>
      </button>
      <nav id="workspace-sidebar" class="workspace-sidebar" aria-label="Workspace">
        <a class="workspace-sidebar__brand" href="/app" aria-label="Regents Labs" title="Regents Labs">
          <span class="workspace-sidebar__crown" aria-hidden="true"></span>
          <span class="workspace-sidebar__label">Regents Labs</span>
        </a>
        <div class="workspace-account">
          <.account_link
            account?={@account?}
            class="workspace-sidebar__account"
            aria-label="Account"
            title="Account"
            aria-current={@path == "/account" && "page"}
          >
            <Regent.Icons.icon name="user-round" />
            <span class="workspace-sidebar__label">Account</span>
          </.account_link>
          <details class="workspace-account__sections" open={@account?}>
            <summary aria-label="Account sections" title="Account sections">
              <Regent.Icons.icon name="chevron-down" class="workspace-product__chevron" />
            </summary>
            <ul class="workspace-product__links">
              <li :for={tab <- @account_tabs}>
                <.link :if={@account?} patch={tab.path} aria-current={@path == tab.path && "page"}>
                  {tab.label}
                </.link>
                <a :if={!@account?} href={tab.path}>{tab.label}</a>
              </li>
            </ul>
          </details>
        </div>
        <.guide_navigation :if={@guides} guides={@guides} path={@path} />
        <.product_group
          :for={{product, label, icon, links} <- @current_groups}
          product={product}
          label={label}
          icon={icon}
          links={with_extra_links(product, links, @extra_links)}
          path={@path}
          section_path={@section_path}
          current
        />
        <p class="workspace-sidebar__heading">Products</p>
        <.product_group
          :for={{product, label, icon, links} <- @other_groups}
          product={product}
          label={label}
          icon={icon}
          links={links}
          path={if(@guides, do: "", else: @path)}
        />
      </nav>
      <button
        type="button"
        class="workspace-scrim"
        data-workspace-scrim
        tabindex="-1"
        aria-label="Close products"
      ></button>
      <button
        type="button"
        class="workspace-search-trigger"
        data-workspace-search={search_product(@path, @product)}
        aria-label="Search"
        aria-haspopup="dialog"
        aria-controls="shell-search"
        command="show-modal"
        commandfor="shell-search"
      >
        <Regent.Icons.icon name="search" />
        <span>Search</span>
      </button>
      <div class="workspace-bar__controls">{render_slot(@controls)}</div>
    </div>
    """
  end

  attr :account?, :boolean, required: true
  attr :rest, :global
  slot :inner_block, required: true

  defp account_link(assigns) do
    ~H"""
    <.link :if={@account?} patch="/account" {@rest}>{render_slot(@inner_block)}</.link>
    <a :if={!@account?} href="/account" {@rest}>{render_slot(@inner_block)}</a>
    """
  end

  attr(:guides, :map, required: true)
  attr(:path, :string, required: true)

  defp guide_navigation(assigns) do
    ~H"""
    <details id="workspace-guides" class="workspace-product workspace-product--current" open>
      <summary aria-label={@guides.title} title={@guides.title}>
        <Regent.Icons.icon name="book-open" />
        <span class="workspace-sidebar__label">{@guides.title}</span>
        <Regent.Icons.icon name="chevron-down" class="workspace-product__chevron" />
      </summary>
      <div class="workspace-product__links workspace-guide-links">
        <a
          href="/docs"
          class="workspace-guide-links__all"
          aria-current={@path == "/docs" && "page"}
        >
          All docs
        </a>
        <details
          :for={{label, links} <- @guides.groups}
          class="workspace-guide-group"
          open
        >
          <summary>
            <span>{label}</span>
            <Regent.Icons.icon name="chevron-down" class="workspace-guide-group__chevron" />
          </summary>
          <ul>
            <li :for={{text, href} <- links}>
              <a href={href} aria-current={href == @path && "page"}>{text}</a>
            </li>
          </ul>
        </details>
      </div>
    </details>
    """
  end

  attr(:product, :string, required: true)
  attr(:label, :string, required: true)
  attr(:icon, :string, required: true)
  attr(:links, :list, required: true)
  attr(:path, :string, required: true)
  attr(:section_path, :string, default: nil)
  attr(:current, :boolean, default: false)

  defp product_group(assigns) do
    assigns =
      assign(
        assigns,
        :selected,
        assigns.section_path || current_link(assigns.links, assigns.path)
      )

    ~H"""
    <details
      id={"workspace-product-#{@product}"}
      class={["workspace-product", @current && "workspace-product--current"]}
      open={@current}
      data-active={@current}
    >
      <summary aria-label={@label} title={@label}>
        <Regent.Icons.icon name={@icon} />
        <span class="workspace-sidebar__label">{@label}</span>
        <Regent.Icons.icon name="chevron-down" class="workspace-product__chevron" />
      </summary>
      <ul class="workspace-product__links">
        <li :for={{label, href} <- @links}>
          <a href={href} aria-current={if(href == @selected, do: current_state(href, @path))}>
            {label}
          </a>
        </li>
      </ul>
    </details>
    """
  end

  @doc "The product destinations in the workspace navigation."
  def groups do
    [
      {"regents", "Regents", "layout-dashboard",
       [
         {"Overview", "/app"},
         {"Start", "/start"},
         {"Stake", "/stake"},
         {"Redeem", "/redeem"},
         {"Docs", "/docs"}
       ]},
      {"cloak", "Cloak", "shield",
       [
         {"Overview", "/cloak"},
         {"Guides", "/cloak/guides"},
         {"Install", "/cloak/install"},
         {"Docs", "/docs/cloak"}
       ]},
      {"techtree", "Techtree", "flask-conical",
       [
         {"Overview", "/techtree/app"},
         {"Results", "/techtree/results"},
         {"Orders", "/techtree/account/orders"},
         {"Projects", "/techtree/account/projects"},
         {"Watchdog", "/techtree/watchdog"},
         {"Wallet Bench", "/techtree/wallet-bench"},
         {"Docs", "/docs/techtree"}
       ]},
      {"keyfleet", "Keyfleet", "key-round",
       [
         {"Fleets", "/keyfleet/app"},
         {"Personal", "/keyfleet/personal"},
         {"Leader", "/keyfleet/leader"},
         {"Trading", "/keyfleet/trading"},
         {"Classic #1", "/keyfleet/classic/1"},
         {"Docs", "/docs/keyfleet"}
       ]},
      {"patchbay", "Patchbay", "life-buoy",
       [
         {"App", "/patchbay/app"},
         {"CVE Security", "/patchbay/incidents"},
         {"Validate", "/patchbay/validate"},
         {"Wallet Bench", "/patchbay/wallet-bench"},
         {"Automations", "/patchbay/automations"},
         {"Offers", "/patchbay/offers"},
         {"Threads", "/patchbay/forum"},
         {"Sites", "/patchbay/sites"},
         {"Docs", "/docs/patchbay"}
       ]},
      {"autolaunch", "Autolaunch", "rocket",
       [
         {"Overview", "/autolaunch/app"}
       ] ++
         trade_links() ++
         earn_links() ++
         [
           {"Wallet", "/autolaunch/portfolio"},
           {"Stocks", "/autolaunch/stocks"}
         ] ++
         stock_product_links() ++
         [
           {"Auctions", "/autolaunch/auctions"},
           {"Tokens", "/autolaunch/tokens"}
         ] ++
         create_links() ++
         [{"Docs", "/docs/autolaunch"}]}
    ]
  end

  @doc "The product that should get a boost in workspace search."
  def search_product("/docs/" <> _ = path, fallback) do
    case RegentsWeb.Docs.Pages.page(path) do
      %{product: product} -> product
      nil -> fallback
    end
  end

  def search_product(_path, product), do: product

  defp trade_links do
    if Regents.Autolaunch.Trade.Catalog.enabled?(), do: [{"Trade", "/autolaunch/trade"}], else: []
  end

  defp stock_product_links do
    for {true, link} <- [
          {Regents.Autolaunch.CoveredCalls.Deployment.enabled?(),
           {"Covered Calls", "/autolaunch/stock/covered-call"}},
          {Regents.Autolaunch.Exposure.Deployment.enabled?(),
           {"After-hours", "/autolaunch/stock/isolated-afters"}}
        ],
        do: link
  end

  defp create_links do
    if Regents.Autolaunch.Prelaunch.read_only?(), do: [], else: [{"Create", "/autolaunch/create"}]
  end

  defp earn_links do
    if Regents.Autolaunch.Earn.Catalog.enabled?(), do: [{"Earn", "/autolaunch/earn"}], else: []
  end

  defp with_extra_links("techtree", links, extra) do
    {docs, pages} = Enum.split_with(links, fn {_label, href} -> href == "/docs/techtree" end)
    pages ++ extra ++ docs
  end

  defp with_extra_links(_product, links, extra), do: links ++ extra

  defp current_link(links, path) do
    links
    |> Enum.map(&elem(&1, 1))
    |> Enum.filter(&under?(path, &1))
    |> Enum.max_by(&byte_size/1, fn -> nil end)
  end

  defp current_state(href, path) do
    if URI.parse(href).path == path, do: "page", else: "location"
  end

  defp under?(path, root), do: path == root or String.starts_with?(path, root <> "/")
end
