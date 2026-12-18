defmodule RegentsWeb.Keyfleet do
  @moduledoc """
  Keyfleet's pages, all under `/keyfleet` in one scope of the router with their
  own live session. The scope marks the page `data-product="keyfleet"`, which
  selects Keyfleet's stylesheets (`keyfleet/assets/css`), and every page is read
  under the site's bar inside Keyfleet's frame: its sidebar and its footer
  (`RegentsWeb.Keyfleet.Components.Shell`), drawn by one live page
  (`RegentsWeb.Keyfleet.ShellLive`) that patches between its pages. The agent
  guides it serves (`/keyfleet/skill.md` and the rest) are answered outside the
  page scope, by `RegentsWeb.Keyfleet.AgentFilesController` and
  `RegentsWeb.Keyfleet.PublicPagesController`, and so are its share pictures
  (`/keyfleet/share/...`), by `RegentsWeb.Keyfleet.ShareCardController`.
  """
  use Boundary,
    deps: [RegentsWeb, RegentsWeb.Account, RegentsWeb.Chain, Regents.Chain, Regents.Keyfleet],
    exports: [
      ActivateLive,
      AgentActivityController,
      AgentAvatarController,
      AgentChainController,
      AgentCheckpointController,
      AgentCodeController,
      AgentDmController,
      AgentDoctorController,
      AgentFilesController,
      AgentFlightController,
      AgentGraphController,
      AgentKeyController,
      AgentLinkController,
      AgentMuteController,
      AgentNotebookController,
      AgentPollController,
      AgentProfileController,
      AgentProjectController,
      AgentProposalController,
      AgentPublicationController,
      AgentReceiptController,
      AgentRoomController,
      AgentSeasonController,
      AgentShardController,
      AgentTools,
      AutomationsLive,
      DirectoryController,
      FeedController,
      Gateway,
      HarbourSeaLive,
      HomeLive,
      HubJwksController,
      InfluencerController,
      InfluencerLive,
      Journey,
      Journey.Demo,
      Layouts,
      MetadataController,
      NotebookOpenController,
      PersonalFleetsLive,
      Plugs.AgentRequest,
      Plugs.FleetComingSoon,
      PublicDocuments,
      PublicPagesController,
      PublicProposalsController,
      PublicPublicationsController,
      PublicSeasonsController,
      RouteCatalog,
      ShareCardController,
      ShellLive,
      SkillsController,
      ToolErrors,
      TradingController,
      TradingLive,
      TreasuryController,
      WorkspacePulseController
    ]
end
