defmodule RegentsWeb.Components.Shell do
  @moduledoc """
  The signed-in account menu shows the person's identity, recent agents and
  product shortcuts. It opens the pairing dialog from the current page and
  provides theme, account and sign-out controls.

  `site_bar/1` chooses the workspace sidebar for apps and guides, and the
  marketing header for public pages. The footer opens the list of agent tools.
  """

  use Phoenix.Component

  alias Regents.Account.AccessContext.AccountControl
  alias RegentsWeb.Components.{AppSidebar, Marketing, ThemeSwitch}

  attr(:route_spec, :map, required: true)
  attr(:account_control, AccountControl, required: true)
  attr(:shell_instance, :integer, required: true)

  slot(:content, required: true)

  attr(:account, :map, default: nil)
  attr(:lease, :any, default: nil)

  def shell(assigns) do
    ~H"""
    <div
      id="app-shell"
      class="rg-sheet regents-frame"
      phx-hook="ShellBehavior"
      data-app={@route_spec.app_id}
      data-variant={RegentsWeb.Motion.standard("tabs")}
      data-background={@route_spec.background_slot}
      data-route-id={@route_spec.route_id}
      data-destination={@route_spec.destination}
      data-shell-instance={@shell_instance}
    >
      <a class="shell-skip" href="#route-content">Skip to content</a>
      <.site_bar
        product={@route_spec.product}
        account_control={@account_control}
        current_path={@route_spec.destination}
        sidebar_guides={docs_navigation(@route_spec.destination)}
      />
      <.account_menu
        :if={@account}
        account_control={@account_control}
        account={@account}
        lease={@lease}
        patch_account?={true}
      />

      <div id="app-shell-scroller" tabindex="-1">
        <main id="route-content">
          {render_slot(@content)}
        </main>
        <RegentsWeb.Layouts.product_links />
      </div>
    </div>
    """
  end

  attr :current_path, :string, default: nil
  attr :sidebar_section, :string, default: nil
  attr :sidebar_links, :list, default: []
  attr :sidebar_guides, :map, default: nil
  attr :product, :string, required: true, doc: "the page's product, one of `Regent.Site`'s"
  attr :account_control, AccountControl, default: nil

  attr :menu, :boolean,
    default: true,
    doc: """
    Signed in, the name opens the shared live account menu. When explicitly false, the bar shows the theme switch, name, and
    Sign out inline.
    """

  slot :workspace_actions, doc: "actions kept beside the account controls"

  @doc """
  The workspace sidebar for apps and guides, or the marketing header for public reading.
  """
  def site_bar(assigns) do
    ~H"""
    <%= if AppSidebar.workspace?(@current_path) do %>
      <AppSidebar.bar
        path={@current_path}
        product={@product}
        section_path={@sidebar_section}
        extra_links={@sidebar_links}
        guides={@sidebar_guides}
      >
        <:controls>
          {render_slot(@workspace_actions)}
          <.site_account {assigns} />
        </:controls>
      </AppSidebar.bar>
    <% else %>
      <Marketing.navigation current={@product} />
    <% end %>
    """
  end

  defp docs_navigation("/docs") do
    products = RegentsWeb.Docs.Pages.products()
    %{title: "Docs", groups: [{"Product guides", Enum.map(products, &{&1.name, &1.home_path})}]}
  end

  defp docs_navigation("/docs/" <> _ = path) do
    alias RegentsWeb.Docs.Pages

    with %{product: id} <- Pages.page(path),
         %{name: name, groups: groups} <- Pages.product(id) do
      %{
        title: name <> " Docs",
        groups:
          Enum.map(groups, &{&1.name, Enum.map(&1.pages, fn page -> {page.name, page.path} end)})
      }
    end
  end

  defp docs_navigation(_path), do: nil

  defp site_account(%{account_control: nil} = assigns) do
    ~H"""
    <.theme_toggle id="theme-control" />
    """
  end

  defp site_account(assigns) do
    ~H"""
    <.theme_toggle :if={!@menu or @account_control.kind != :signed_in} id="theme-control" />
    <.account_control account_control={@account_control} menu={@menu} />
    """
  end

  attr :account, :map, required: true
  attr :lease, :any, required: true
  attr :account_control, AccountControl, required: true

  attr :patch_account?, :boolean, default: false

  @doc "The signed-in menu, with live agent activity and pairing on every workspace."
  def account_menu(assigns) do
    control = assigns.account_control

    wallet_label? =
      is_binary(control.wallet) and
        (control.label == control.ens_name or
           String.downcase(control.label) ==
             String.downcase(Regent.Primitives.short_address(control.wallet)))

    assigns = assign(assigns, :wallet_label?, wallet_label?)

    ~H"""
    <section id="account-menu" class="rg-account-menu" popover aria-label={@account_control.label}>
      <div class="rg-account-menu__who">
        <div class="rg-account-menu__picture">
          <RegentsWeb.Components.Avatar.avatar
            src={@account_control.avatar_src}
            name={@account_control.label}
            class="rg-avatar--menu"
            width={40}
            height={40}
            loading="eager"
          />
        </div>
        <p class="rg-account-menu__name">
          <strong :if={!@wallet_label?}>{@account_control.label}</strong>
          <Regent.Primitives.address
            :if={@wallet_label?}
            id="account-menu-wallet"
            address={@account_control.wallet}
            label={@account_control.label}
          />
        </p>
        <p :if={@account_control.wallet && !@wallet_label?} class="rg-account-menu__wallet">
          <Regent.Primitives.address
            id="account-menu-wallet"
            address={@account_control.wallet}
            label={@account_control.ens_name}
          />
        </p>
      </div>
      <div class="rg-account-menu__agents">
        <.live_component
          module={RegentsWeb.Account.MenuAgents}
          id="shell-agents"
          account={@account}
          lease={@lease}
        />
        <.cross_product_links />
      </div>
      <button
        type="button"
        class="rg-account-menu__pair"
        aria-haspopup="dialog"
        aria-controls="shell-pairing"
        data-pair-open
      >
        <Regent.Icons.icon name="plus" /> Pair New Agent
      </button>
      <div class="rg-account-menu__theme"><.theme_toggle id="account-menu-theme" /></div>
      <div class="rg-account-menu__foot">
        <.link
          href="/account"
          patch={if @patch_account?, do: "/account"}
          class="rg-button rg-button--secondary rg-button--no-arrow"
        >
          <span class="rg-button__label">Manage Account</span>
        </.link>
        <Regent.Primitives.button variant="secondary" arrow={false} data-account-target="sign-out">
          Sign out
        </Regent.Primitives.button>
      </div>
    </section>
    <Regent.Structure.dialog
      id="shell-pairing"
      class="shell-pairing-dialog"
      aria-labelledby="shell-pairing-title"
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open", "data-settled"])}
    >
      <Regent.Primitives.button
        variant="quiet"
        type="button"
        class="shell-dialog-close"
        aria-label="Close"
        data-pair-close
      >
        <Regent.Icons.icon name="x" />
      </Regent.Primitives.button>
      <h2 id="shell-pairing-title">Pair New Agent</h2>
      <.live_component
        module={RegentsWeb.Account.PairingBox}
        id="shell-pairing-box"
        account={@account}
        lease={@lease}
      />
    </Regent.Structure.dialog>
    """
  end

  defp cross_product_links(assigns) do
    ~H"""
    <nav class="rg-account-menu__links" aria-label="Product shortcuts">
      <a class="rg-account-menu__pair" href="/account#account-keyfleet">Keyfleet keys</a>
      <a class="rg-account-menu__pair" href="/siwa/console">SIWA console</a>
      <a class="rg-account-menu__pair" href="/keyfleet/personal">Keyfleet fleets</a>
      <a class="rg-account-menu__pair" href="/techtree/account/orders">Techtree orders</a>
      <a class="rg-account-menu__pair" href="/techtree/account/projects">Techtree projects</a>
      <a class="rg-account-menu__pair" href="/autolaunch/portfolio">Autolaunch portfolio</a>
      <a class="rg-account-menu__pair" href="/patchbay/forum">Patchbay forum</a>
    </nav>
    """
  end

  attr :account_control, AccountControl, required: true
  attr :enabled, :boolean, default: true

  attr :menu, :boolean,
    default: true,
    doc: """
    Signed in, the name opens the account menu, which holds Account and Sign out.
    A page without the menu (the local Privy reference) shows Sign out beside the
    name.
    """

  @doc """
  The real Regents account control, also rendered by the local Privy reference.
  These markers are consumed by auth_lazy.ts; this component never authenticates
  a user itself. The caller supplies the server-verified account presentation.
  """
  def account_control(assigns) do
    ~H"""
    <div id="account-control" class="account-control" data-account-wallet={@account_control.wallet}>
      <Regent.Primitives.button
        :if={@account_control.kind == :sign_in}
        type="button"
        data-account-target="sign-in"
        disabled={!@enabled}
      >
        {@account_control.label}
      </Regent.Primitives.button>
      <button
        :if={@menu and @account_control.kind == :signed_in}
        id="account-chip"
        class="account-chip"
        type="button"
        popovertarget="account-menu"
      >
        <.account_name account_control={@account_control} />
      </button>
      <%= if !@menu and @account_control.kind == :signed_in do %>
        <span class="account-chip"><.account_name account_control={@account_control} /></span>
        <Regent.Primitives.button
          variant="quiet"
          type="button"
          disabled={!@enabled}
          data-account-target="sign-out"
        >
          Sign out
        </Regent.Primitives.button>
      <% end %>
      <p
        id="account-auth-status"
        class="account-auth-status"
        role="status"
        aria-live="polite"
        aria-atomic="true"
        phx-update="ignore"
        hidden
      >
      </p>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:class, :string, default: nil, doc: "a product header's own place for it")

  @doc """
  The light and dark theme switch (delegated to `RegentsWeb.Components.ThemeSwitch`).
  """
  def theme_toggle(assigns), do: ThemeSwitch.theme_toggle(assigns)

  attr :account_control, AccountControl, required: true

  # The account's picture and name. The `profile` marker tells the browser the
  # page was drawn for a signed-in account.
  defp account_name(assigns) do
    ~H"""
    <%!-- ENS avatar hosts must not learn which page the visitor is on. --%>
    <RegentsWeb.Components.Avatar.avatar
      src={@account_control.avatar_src}
      name={@account_control.label}
      class="rg-avatar--chip"
      img_class="account-avatar"
      width={36}
      height={36}
      loading="eager"
    />
    <span class="account-name" title={@account_control.label} data-account-target="profile">{@account_control.label}</span>
    """
  end
end
