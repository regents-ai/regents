defmodule RegentsWeb do
  @moduledoc """
  The entrypoint for defining your web interface, such
  as controllers, components, channels, and so on.

  This can be used in your application as:

      use RegentsWeb, :controller
      use RegentsWeb, :html

  The definitions below will be executed for every controller,
  component, etc, so keep them short and clean, focused
  on imports, uses and aliases.

  Do NOT define functions inside the quoted expressions
  below. Instead, define additional modules and import
  those modules here.
  """
  use Boundary,
    deps: [
      Regents,
      Regents.A2A,
      Regents.Chain,
      Regents.Cloak,
      Regents.Products,
      Regents.Stake,
      Regents.Redeem,
      Regents.Techtree,
      Regents.Keyfleet,
      Regents.Autolaunch,
      Regents.Patchbay
    ],
    exports: [
      # The shared Account web modules every product boundary may use.
      Account.Identity,
      Account.PairedAgent,
      Account.PrivyPair,
      AgentContract,
      AgentGuide,
      AgentTools,
      Capabilities,
      Changelog,
      ClientAddress,
      Components.AgentReturnKit,
      Components.AgentReturnLoop,
      Components.Avatar,
      Components.CloakBrandLogos,
      # The scroll journey's kit and the marketing pieces a product's journey draws.
      Components.Journey,
      Components.KeyfleetActivationBanner,
      Components.Loading,
      Components.Marketing,
      Components.PageHead,
      Components.PaidOfferBanner,
      Components.PostMath,
      Components.RegentLinks,
      Components.SemanticGrid,
      # The account control and theme switch a product's own header draws.
      Components.Shell,
      Components.SiteFooter,
      Components.TelemetryCard,
      Components.Tour,
      Components.TradeGallery,
      Components.ValueCardCatalog,
      Components.ValueCards,
      ContentSecurityPolicy,
      Endpoint,
      ErrorJSON,
      ErrorHTML,
      EventInput,
      FormErrors,
      HomeLive,
      Layouts,
      Live.Session,
      McpInputHints,
      McpToolHints,
      Motion,
      NotFoundError,
      PageMissLog,
      PaperProDaily.Feed,
      PaperProDaily.Reading,
      ProductLive,
      PublicDocuments,
      PublicResponse,
      Read,
      RouteCatalog,
      Showcase.BreakUi,
      TabBadge,
      Telemetry,
      VisitLog,
      VisitLog.Events
    ]

  def static_paths,
    do:
      ~w(assets fonts images api-contract.openapiv3.yaml apple-touch-icon.png apple-touch-icon-precomposed.png favicon.ico favicon-32.png favicon-192.png favicon.svg mark.png)

  # phx.digest inserts a hash before the extension of root-level files.
  # Keep the prefix allowlist derived from the same declared public assets.
  def digested_static_prefixes do
    for path <- static_paths(), Path.extname(path) != "", do: Path.rootname(path) <> "-"
  end

  @doc "Keep patch links usable before the LiveView has joined."
  def patch_link(true, path), do: [patch: path]
  def patch_link(false, path), do: [href: path]

  def router do
    quote do
      use Phoenix.Router, helpers: false

      # Import common connection and controller functions to use in pipelines
      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def channel do
    quote do
      use Phoenix.Channel
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView, layout: {RegentsWeb.Layouts, :app}

      on_mount RegentsWeb.VisitLog

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      # Import convenience functions from controllers
      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      # Include general helpers for rendering HTML
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      # Common modules used in templates
      alias Phoenix.LiveView.JS
      alias RegentsWeb.Layouts

      # Routes generation with the ~p sigil
      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: RegentsWeb.Endpoint,
        router: RegentsWeb.Router,
        statics: RegentsWeb.static_paths()
    end
  end

  @doc """
  When used, dispatch to the appropriate controller/live_view/etc.
  """
  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
