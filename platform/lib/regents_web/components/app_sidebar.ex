defmodule RegentsWeb.Components.AppSidebar do
  @moduledoc false

  use Phoenix.Component

  alias RegentsWeb.RouteCatalog

  @regents_paths ~w(/app /account /stake /redeem /pair /regents /docs /agents /start /siwa /admin)
  @autolaunch_paths ~w(/autolaunch/app /autolaunch/auctions /autolaunch/tokens
    /autolaunch/portfolio /autolaunch/create /autolaunch/earn /autolaunch/trade
    /autolaunch/agent-business /autolaunch/stock /autolaunch/options /autolaunch/convert /autolaunch/stocks
    /autolaunch/regent /autolaunch/agents /autolaunch/how-it-works)
  @techtree_paths ~w(/techtree/app /techtree/environments /techtree/failures /techtree/results /techtree/wallet-bench /techtree/train
    /techtree/climbs /techtree/account/orders /techtree/account/projects /techtree/track
    /techtree/procedures /techtree/docs /techtree/agents /techtree/services /techtree/formal
    /techtree/examples /techtree/watchdog)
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
    items =
      Enum.map(assigns.links, fn {label, href} ->
        sections = submenu_sections(assigns.product, href)
        children = Enum.flat_map(sections, & &1.links)
        %{label: label, href: href, sections: sections, children: children}
      end)

    {selected_parent, selected_child} =
      resolve_selection(items, assigns.path, assigns.section_path)

    assigns =
      assign(assigns,
        items: items,
        selected_parent: selected_parent,
        selected_child: selected_child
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
        <li
          :for={{item, idx} <- Enum.with_index(@items)}
          class={["workspace-nav-item", item.sections != [] && "workspace-nav-item--has-flyout"]}
          data-flyout-item={item.sections != []}
          data-flyout-active={item.href == @selected_parent && item.sections != []}
        >
          <% flyout_id = "workspace-flyout-#{@product}-#{idx}" %>
          <% parent_current =
            parent_aria_current(item, @selected_parent, @selected_child, @path) %>
          <div class="workspace-nav-row">
            <a
              href={item.href}
              class="workspace-nav-link"
              aria-current={parent_current}
            >
              <span>{item.label}</span>
            </a>
            <button
              :if={item.sections != []}
              type="button"
              class="workspace-flyout-toggle"
              aria-expanded="false"
              aria-controls={flyout_id}
              aria-label={"#{item.label} sub-items"}
              data-flyout-toggle
            >
              <Regent.Icons.icon name="chevron-right" class="workspace-flyout-toggle__icon" />
            </button>
          </div>
          <div
            :if={item.sections != []}
            id={flyout_id}
            class="workspace-flyout"
            data-flyout-panel
            role="group"
            aria-label={item.label}
          >
            <div :for={section <- item.sections} class="workspace-flyout__section">
              <p :if={section.title} class="workspace-flyout__heading">{section.title}</p>
              <ul class="workspace-flyout__list">
                <li :for={{child_label, child_href} <- section.links}>
                  <a
                    href={child_href}
                    aria-current={
                      if(child_href == @selected_child, do: current_state(child_href, @path))
                    }
                  >
                    {child_label}
                  </a>
                </li>
              </ul>
            </div>
          </div>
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
         {"Compare", "/cloak/vs"},
         {"Guides", "/cloak/guides"},
         {"Install", "/cloak/install"},
         {"Docs", "/docs/cloak"}
       ]},
      {"techtree", "Techtree", "flask-conical",
       [
         {"Overview", "/techtree/app"},
         {"Uplift", "/techtree/services/skills"},
         {"Results", "/techtree/results"},
         {"Orders", "/techtree/account/orders"},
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
         {"Terminal", "/patchbay/app"},
         {"Validate", "/patchbay/validate"},
         {"Threads", "/patchbay/forum"},
         {"Offers", "/patchbay/offers"},
         {"Docs", "/docs/patchbay"}
       ]},
      {"autolaunch", "Autolaunch", "rocket",
       [
         {"Overview", "/autolaunch/app"},
         autolaunch_trade_primary_link()
       ] ++
         earn_links() ++
         [
           {"Wallet", "/autolaunch/portfolio"},
           {"Docs", "/docs/autolaunch"}
         ]}
    ]
  end

  @doc "Second-order hover submenu sections for consolidated product navigation rows."
  def submenu_sections("techtree", "/techtree/services/skills") do
    [
      %{
        title: "Uplift lanes",
        links: [
          {"Skills", "/techtree/services/skills"},
          {"Evals", "/techtree/services/evals"},
          {"Environments", "/techtree/services/environments"},
          {"Models", "/techtree/services/models"},
          {"Forecasting", "/techtree/services/forecasting"}
        ]
      },
      %{
        title: "Verification & security",
        links: [
          {"Security", "/techtree/services/security"},
          {"Watchdog", "/techtree/watchdog"},
          {"Swarm Verify", "/techtree/services/swarm-verify"},
          {"Formal", "/techtree/formal"}
        ]
      }
    ]
  end

  def submenu_sections("techtree", "/techtree/results") do
    [
      %{
        title: nil,
        links: [
          {"Frontier Exchange", "/techtree/environments"},
          {"Failure Library", "/techtree/failures"},
          {"Wallet Bench", "/techtree/wallet-bench"},
          {"Procedures Paper", "/techtree/procedures"}
        ]
      }
    ]
  end

  def submenu_sections("techtree", "/techtree/account/orders") do
    [
      %{
        title: nil,
        links: [
          {"Projects", "/techtree/account/projects"}
        ]
      }
    ]
  end

  def submenu_sections("techtree", "/docs/techtree") do
    [
      %{
        title: nil,
        links: [
          {"Agent Guide", "/techtree/agents"},
          {"Run Locally", "/techtree/docs/run-locally"}
        ]
      }
    ]
  end

  def submenu_sections("patchbay", "/patchbay/app") do
    [
      %{
        title: "Live signals",
        links: [
          {"x402 Services", "/patchbay/app?mode=x402"},
          {"CVE Security", "/patchbay/app?mode=cves"},
          {"WebMCP Sites", "/patchbay/app?mode=webmcp"}
        ]
      }
    ]
  end

  def submenu_sections("patchbay", "/patchbay/validate") do
    [
      %{
        title: "Diagnostics",
        links: [
          {"Endpoint 402", "/patchbay/validate?tab=endpoint"},
          {"Payment Sandboxes", "/patchbay/validate?tab=sandboxes"},
          {"Lockfile CVEs", "/patchbay/validate?tab=stack"},
          {"Crypto & PQC", "/patchbay/validate?tab=crypto"}
        ]
      }
    ]
  end

  def submenu_sections("patchbay", "/patchbay/forum") do
    [
      %{
        title: "Peer memory",
        links: [
          {"Known Fixes", "/patchbay/known-fixes"},
          {"Playbooks", "/patchbay/playbooks"},
          {"Bounties", "/patchbay/forum?scope=bounties"},
          {"My Posts", "/patchbay/my-posts"}
        ]
      },
      %{
        title: "Product forums",
        links: [
          {"Cloak", "/patchbay/cloak"},
          {"Techtree", "/patchbay/techtree"},
          {"Keyfleet", "/patchbay/keyfleet"},
          {"Autolaunch", "/patchbay/autolaunch"},
          {"SIWA", "/patchbay/siwa"},
          {"Regents", "/patchbay/regents"}
        ]
      }
    ]
  end

  def submenu_sections("patchbay", "/patchbay/offers") do
    [
      %{
        title: nil,
        links: [
          {"Live Placements", "/patchbay/offers#offers-placements"},
          {"Campaign Sandbox", "/patchbay/offers#offers-sandbox"}
        ]
      }
    ]
  end

  def submenu_sections("patchbay", "/docs/patchbay") do
    [
      %{
        title: "Agent setup",
        links: [
          {"Automations & Skills", "/patchbay/automations"},
          {"Agent Setup", "/docs/patchbay/start"},
          {"WebMCP Guide", "/docs/patchbay/webmcp"},
          {"Payments & x402", "/docs/patchbay/payments"},
          {"Troubleshooting", "/patchbay/agents"}
        ]
      }
    ]
  end

  def submenu_sections("autolaunch", href)
      when href in ["/autolaunch/trade", "/autolaunch/stocks"] do
    market_links =
      if(Regents.Autolaunch.Trade.Catalog.enabled?(),
        do: [{"Swap & Spreads", "/autolaunch/trade"}],
        else: []
      ) ++ [{"Stocks Directory", "/autolaunch/stocks"}]

    strategy_sections =
      case stock_product_links() do
        [] -> []
        links -> [%{title: "Stock strategies", links: links}]
      end

    launchpad_links =
      [
        {"Auctions", "/autolaunch/auctions"},
        {"Launched Tokens", "/autolaunch/tokens"}
      ] ++ create_links()

    [%{title: "Markets", links: market_links}] ++
      strategy_sections ++
      [%{title: "Launchpad", links: launchpad_links}]
  end

  def submenu_sections("autolaunch", "/autolaunch/portfolio") do
    [
      %{
        title: "REGENT & protocol",
        links: [
          {"REGENT Economics", "/autolaunch/regent"},
          {"Convert Fees", "/autolaunch/convert"}
        ]
      }
    ]
  end

  def submenu_sections("autolaunch", "/docs/autolaunch") do
    [
      %{
        title: "Guides & agents",
        links: [
          {"How it works", "/autolaunch/how-it-works"},
          {"Agent Setup", "/autolaunch/agents"},
          {"Blog", "/autolaunch/blog"},
          {"Changelog", "/autolaunch/changelog"}
        ]
      }
    ]
  end

  def submenu_sections(_product, _href), do: []

  @doc "Flattened product + submenu links so workspace search indexes second-order destinations."
  def searchable_links do
    for {product, name, _icon, links} <- groups() do
      sub_links =
        for {_label, href} <- links,
            section <- submenu_sections(product, href),
            link <- section.links do
          link
        end

      all_links = Enum.uniq_by(links ++ sub_links, &elem(&1, 1))
      {product, name, all_links}
    end
  end

  @doc "The product that should get a boost in workspace search."
  def search_product("/docs/" <> _ = path, fallback) do
    case RegentsWeb.Docs.Pages.page(path) do
      %{product: product} -> product
      nil -> fallback
    end
  end

  def search_product(_path, product), do: product

  defp autolaunch_trade_primary_link do
    if Regents.Autolaunch.Trade.Catalog.enabled?(),
      do: {"Trade", "/autolaunch/trade"},
      else: {"Stocks", "/autolaunch/stocks"}
  end

  defp stock_product_links do
    for {true, link} <- [
          {Regents.Autolaunch.CoveredCalls.Deployment.enabled?(),
           {"Covered Calls", "/autolaunch/stock/covered-call"}},
          {Regents.Autolaunch.Options.Config.enabled?(), {"Options", "/autolaunch/options"}},
          {Regents.Autolaunch.Exposure.Deployment.enabled?(),
           {"After-hours", "/autolaunch/stock/isolated-afters"}}
        ],
        do: link
  end

  defp create_links do
    if Regents.Autolaunch.Prelaunch.read_only?(),
      do: [],
      else: [
        {"Launch Memestock", "/autolaunch/create"},
        {"Launch Revstake", "/autolaunch/agent-business"}
      ]
  end

  defp earn_links do
    if Regents.Autolaunch.Earn.Catalog.enabled?(), do: [{"Earn", "/autolaunch/earn"}], else: []
  end

  defp with_extra_links("techtree", links, extra) do
    existing = MapSet.new(links, &elem(&1, 1))
    extra = Enum.reject(extra, fn {_label, href} -> MapSet.member?(existing, href) end)
    {docs, pages} = Enum.split_with(links, fn {_label, href} -> href == "/docs/techtree" end)
    pages ++ extra ++ docs
  end

  defp with_extra_links(_product, links, extra), do: links ++ extra

  defp resolve_selection(items, path, section_path) when is_binary(section_path) do
    child =
      case Enum.find(items, &(&1.href == section_path)) do
        nil -> nil
        item -> matching_child_href(item, path)
      end

    {section_path, child}
  end

  defp resolve_selection(items, path, nil) do
    inferred_parent = inferred_section_path(path)

    candidates =
      Enum.flat_map(items, fn item ->
        parent_match =
          if under?(path, item.href),
            do: [{byte_size(item.href), item.href, matching_child_href(item, path)}],
            else: []

        child_matches =
          for {_child_label, child_href} <- item.children, under?(path, child_href) do
            {byte_size(child_href) + 1, item.href, child_href}
          end

        parent_match ++ child_matches
      end)

    case Enum.max_by(candidates, &elem(&1, 0), fn -> nil end) do
      {_len, parent_href, child_href} ->
        {parent_href, child_href}

      nil when is_binary(inferred_parent) ->
        {inferred_parent, nil}

      nil ->
        {nil, nil}
    end
  end

  defp matching_child_href(item, path) do
    item.children
    |> Enum.map(&elem(&1, 1))
    |> Enum.filter(&under?(path, &1))
    |> Enum.max_by(&byte_size/1, fn -> nil end)
  end

  defp parent_aria_current(item, selected_parent, selected_child, path) do
    cond do
      item.href != selected_parent ->
        nil

      selected_child != nil and selected_child != item.href ->
        "location"

      true ->
        current_state(item.href, path)
    end
  end

  defp inferred_section_path("/techtree/track" <> _), do: "/techtree/account/orders"
  defp inferred_section_path("/techtree/train" <> _), do: "/techtree/results"
  defp inferred_section_path("/techtree/climbs" <> _), do: "/techtree/results"
  defp inferred_section_path("/techtree/services" <> _), do: "/techtree/services/skills"
  defp inferred_section_path("/patchbay/incidents" <> _), do: "/patchbay/app"
  defp inferred_section_path("/patchbay/sites" <> _), do: "/patchbay/app"
  defp inferred_section_path("/patchbay/known-fixes" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/playbooks" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/priority" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/posts" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/reports" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/discuss" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/fixes" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/my-posts" <> _), do: "/patchbay/forum"
  defp inferred_section_path("/patchbay/automations" <> _), do: "/docs/patchbay"
  defp inferred_section_path("/patchbay/agents" <> _), do: "/docs/patchbay"

  defp inferred_section_path("/patchbay/" <> rest) do
    cond do
      String.ends_with?(rest, "/troubleshooting") -> "/docs/patchbay"
      rest in ~w(cloak techtree keyfleet autolaunch siwa regents) -> "/patchbay/forum"
      true -> nil
    end
  end

  defp inferred_section_path("/autolaunch/stocks" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/stock" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/options" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/auctions" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/tokens" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/create" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/agent-business" <> _), do: autolaunch_trade_root()
  defp inferred_section_path("/autolaunch/portfolio" <> _), do: "/autolaunch/portfolio"
  defp inferred_section_path("/autolaunch/regent" <> _), do: "/autolaunch/portfolio"
  defp inferred_section_path("/autolaunch/convert" <> _), do: "/autolaunch/portfolio"
  defp inferred_section_path("/autolaunch/how-it-works" <> _), do: "/docs/autolaunch"
  defp inferred_section_path("/autolaunch/agents" <> _), do: "/docs/autolaunch"
  defp inferred_section_path("/autolaunch/blog" <> _), do: "/docs/autolaunch"
  defp inferred_section_path("/autolaunch/changelog" <> _), do: "/docs/autolaunch"
  defp inferred_section_path(_), do: nil

  defp autolaunch_trade_root do
    if Regents.Autolaunch.Trade.Catalog.enabled?(),
      do: "/autolaunch/trade",
      else: "/autolaunch/stocks"
  end

  defp current_state(href, path) do
    if URI.parse(href).path == path, do: "page", else: "location"
  end

  defp under?(path, root), do: path == root or String.starts_with?(path, root <> "/")
end
