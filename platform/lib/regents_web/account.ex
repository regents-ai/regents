defmodule RegentsWeb.Account do
  @moduledoc """
  The Account pages, controllers, components, plugs and shell features.
  """
  use Boundary,
    deps: [
      RegentsWeb,
      RegentsWeb.Chain,
      RegentsWeb.Cloak,
      RegentsWeb.Techtree,
      Regents.Cloak,
      Regents.Products,
      Regents.Keyfleet,
      Regents.Techtree
    ],
    exports: [
      AccountLive,
      AgentPictureController,
      AgentReadsController,
      AgentStart,
      AgentStartLive,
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
      TechtreeOrdersController,
      VerifiedConnections
    ]
end
