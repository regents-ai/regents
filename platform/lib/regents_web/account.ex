defmodule RegentsWeb.Account do
  @moduledoc """
  The Account pages, controllers, components, plugs and shell features.
  """
  use Boundary,
    deps: [RegentsWeb, RegentsWeb.Chain, Regents.Products, Regents.Keyfleet],
    exports: [
      AccountLive,
      AgentPictureController,
      AgentReadsController,
      AgentStart,
      AgentStartLive,
      BreakUiFixtures,
      Identity,
      MenuAgents,
      MenuLive,
      MobileAccountController,
      MobileQrController,
      MobileQrHTML,
      MobileQrPanel,
      Names,
      NamesLive,
      OwnedClaimsController,
      Pages,
      PairLive,
      PairedAgent,
      PairingBox,
      PersonOrAgent,
      Points,
      PointsEntries,
      PointsLive,
      PrivyPair,
      PrivySessionController,
      ProfileOwner,
      PublicRegentController,
      RegentProfileLive,
      VerifiedConnections
    ]
end
