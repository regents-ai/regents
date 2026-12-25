defmodule RegentsWeb.Techtree do
  @moduledoc """
  Techtree's pages, all under `/techtree` in one scope of the router with their
  own live session. The scope marks the page `data-brand="techtree"`, which
  selects Techtree's palette and its stylesheets (`assets/css/techtree`), and
  each page is read under the site's bar, above Techtree's own footer
  (`RegentsWeb.Techtree.Layouts`). Its API is under `/api/v1/techtree`; its
  agent guide, `/techtree/agents.md`, the Techtree skill, `/techtree/skill.md`,
  and each agent's own, `/techtree/agents/:agent/skill.md`, the Skill comparisons,
  `/techtree/train.json` and each comparison's report, each published
  Result's share picture, `/techtree/results/:bundle_digest/share.png`, and the
  Wallet Bench's `/techtree/wallet-bench.md`, `/techtree/wallet-bench.json` and
  each test's `results.json` are answered outside the page scope. A signed-in
  person's Projects are at `/techtree/account/projects`, and their paired
  agent's reads of them under `/api/v1/techtree/account`.
  """
  use Boundary,
    deps: [Regents, Regents.Chain, RegentsWeb, Regents.Techtree],
    exports: [
      AccountOrdersController,
      AgentAccountController,
      AgentTools,
      AgentsController,
      ArchitectureController,
      ArchitectureLive,
      BlogController,
      BootstrapController,
      BreakUiFixtures,
      BuildingOnLive,
      CatalogController,
      ChangelogLive,
      ClimbController,
      ClimbsLive.Show,
      Components.AdoptionGateEvidence,
      Components.Landscape,
      Components.SkillInsights,
      CoreComponents,
      DocsLive,
      EnvironmentShowLive,
      EnvironmentsController,
      EnvironmentsLive,
      ExperimentsController,
      FactoryOrdersController,
      FailureLibraryController,
      FailureLibraryLive,
      FormalLive,
      FormalProofsController,
      Format,
      FrontierExchange,
      HomeLive,
      Journey,
      Journey.Demo,
      Layouts,
      ModelClimbReportController,
      ObjectController,
      OrderTrackLive,
      OrdersLive,
      Outage,
      Plugs.BillingConfigured,
      Plugs.PageMarkdown,
      PilotTraceController,
      ProceduresController,
      ProceduresLive,
      ProjectPackageController,
      ProjectsLive,
      PublicationController,
      PublicationKeyController,
      PublicationRate,
      PublicDocuments,
      AgentGuides,
      PublicPagesController,
      PublishedSkillController,
      RedirectController,
      ResultShareCardController,
      RunsLive.Index,
      RunsLive.Show,
      ServiceLive,
      ShareCardController,
      SkillCheckLive,
      SkillsAuditController,
      SkillsAuditLive,
      SkillsX402Controller,
      StripeWebhookController,
      Supervisor,
      TddShowcaseLive,
      TrainController,
      TrainLive.Case,
      TrainLive.Show,
      WalletBenchController,
      WalletBenchEvidenceController,
      WalletBenchLive.Index,
      WalletBenchLive.Show,
      WatchdogLive
    ]

  @doc "Define a Techtree session with its shared layout and mount hooks."
  # Pass literal options to Phoenix so it tracks layout and hook modules as
  # runtime callbacks. Both sessions must mount the same account and page hooks.
  defmacro live_session(name, do: routes) do
    quote do
      Phoenix.LiveView.Router.live_session unquote(name),
        session: {RegentsWeb.Live.Session, :render_context, []},
        layout: {RegentsWeb.Techtree.Layouts, :app},
        on_mount: [
          RegentsWeb.Live.LaunchGateHook,
          {RegentsWeb.Live.Session, :load_human},
          {RegentsWeb.Layouts, :page},
          {RegentsWeb.Techtree.Layouts, :description}
        ] do
        unquote(routes)
      end
    end
  end
end
