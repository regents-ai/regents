defmodule Regents.Keyfleet do
  @moduledoc """
  Keyfleet's core, folded in from keyfleet.ai one slice at a time
  (`SOURCE.json` beside this module names what came from where): fleets and
  their Keys, rooms, polls, proposals, the treasury, seasons, direct
  messages, agents' profiles and check-ins, each fleet's workspace graph, its
  notebooks and code, Atlas and usage, and the chain records they rest on.
  The reading pages and the agent guides also fill in from committed files:
  the tools Keyfleet's pages offer (`Capabilities`, from
  `priv/keyfleet/tool_manifest.json`), who may do what in a fleet
  (`Authority`) and the starting ideas for a fleet's shared goal (`GoalIdeas`).

  Its tables stay in Keyfleet's own schema, `keyfleet_app` (`schema/0`), with
  their own migrations and ledger (`priv/keyfleet`), all on `Regents.Repo`.
  Its domains (`domains/0`) are in `config :regents, ash_domains`, its Oban
  queues and crons are declared in `config :regents, Oban`, its runtime
  processes run under `Supervisor` and `RegentsWeb.Keyfleet.Supervisor`, and
  its workspace graph notifications run under `Regents.SharedChanges`. Its
  pages are `RegentsWeb.Keyfleet`.
  """
  use Boundary,
    top_level?: true,
    deps: [Regents, Regents.Chain],
    exports: [
      Access,
      AccessCache,
      Activation,
      Activity,
      Agents,
      Agents.Avatar,
      Agents.CheckIn,
      Agents.CheckInStatus,
      Agents.Here,
      Agents.Upkeep,
      Atlas,
      Atlas.Source,
      Atlas.Span,
      Authority,
      Capabilities,
      Chain,
      Chain.ReadBalances,
      Chain.RewardsWaiting,
      Code,
      Code.Pass,
      Code.ReceivePack,
      Code.RecordsDownError,
      Code.StoreDownError,
      Directory,
      Dms,
      Dms.Checks.KeyHolder,
      Dms.Errors.SameKeyError,
      Dms.Errors.SendLimitError,
      Dms.Message,
      Dms.Part,
      Feed,
      Fleets,
      Fleets.AgentAssignment,
      Fleets.Changes.BuildInfluencerFleet,
      Fleets.Changes.BuildPersonalFleet,
      Fleets.Errors.QuotaExceededError,
      Fleets.Fleet,
      Fleets.OnboardingPass,
      Fleets.OnboardingPass.Issued,
      Fleets.PersonalAgentCatalog,
      Fleets.Presets,
      Fleets.Quotas,
      Fleets.Rules,
      Fleets.Validations.PersonalFleetLimit,
      Flight,
      Flight.ActorIdentity,
      Flight.Bridges,
      Flight.DecisionRequest,
      Flight.Errors.DependenciesUnmetError,
      Flight.Errors.LeaseMismatchError,
      Flight.Errors.SelfReviewError,
      Flight.Errors.TaskClaimedError,
      Flight.GraphSync,
      Flight.LeaseReaper,
      Flight.RelayEvent,
      Flight.WaitBroker,
      Flight.WorkUnit,
      GoalIdeas,
      Graph,
      Graph.Errors.CheckExpiredError,
      Graph.Errors.ComingSoonFleetError,
      Graph.Errors.EditsRestrictedError,
      Graph.Errors.IndeterminateError,
      Graph.Errors.MembersOnlyError,
      Graph.Errors.NotKeyHolderError,
      Graph.Errors.RefusedError,
      Graph.Errors.UnavailableError,
      Graph.Errors.UnknownFleetError,
      Graph.Errors.WriteLimitError,
      Graph.Event,
      Graph.Listener,
      Graph.Notices,
      Graph.Projectors,
      Graph.Supervisor,
      Graph.Object,
      Graph.RerunCheck,
      Influencer,
      InfluencerCurve,
      Keys,
      Keys.Errors.OwnershipRefreshingError,
      Keys.KeyArt,
      Keys.Metadata,
      Keys.Profile,
      Notebooks,
      Notebooks.Files,
      Notebooks.HubClient,
      Notebooks.HubSilentError,
      Notebooks.Makers,
      Notebooks.MemberRequest,
      Notebooks.ResultNotKeptError,
      Notebooks.SavedOutput,
      Notebooks.Page,
      Notebooks.Pass,
      Notebooks.RecordsDownError,
      Notebooks.Runs,
      Onboarding,
      Onboarding.Guard,
      Outreach,
      Polls,
      Polls.Errors.AgentVotingOffError,
      Polls.Errors.ChoiceUnknownError,
      Polls.Errors.PollClosedError,
      Polls.Errors.PollLimitError,
      Polls.Errors.PollUnknownError,
      Polls.Errors.VoteConflictError,
      Polls.Poll,
      Polls.Vote,
      Projects,
      Projects.Errors.ClosedError,
      Projects.Errors.HoldError,
      Projects.Errors.NameTakenError,
      Projects.Errors.PublishError,
      Projects.Errors.UnknownProjectError,
      Projects.Project,
      Projects.Publish,
      Proposals,
      Proposals.Actions,
      Proposals.Errors.WordsLimitError,
      Rooms,
      Rooms.Errors.CreatedRoomLimitError,
      Rooms.Errors.KeyUnknownError,
      Rooms.Errors.MuteLimitError,
      Rooms.Errors.NoAgentProfileError,
      Rooms.Errors.NoKeyToWriteAsError,
      Rooms.Errors.NoPairedAgentError,
      Rooms.Errors.OwnRoomLimitError,
      Rooms.Errors.PostLimitError,
      Rooms.Errors.QuoteDiffersError,
      Rooms.Errors.QuoteLimitError,
      Rooms.Errors.QuoteUnknownError,
      Rooms.Errors.RenameTooSoonError,
      Rooms.Errors.ReplyOutsideRoomError,
      Rooms.Errors.RoomUnknownError,
      Rooms.Errors.SendConflictError,
      Rooms.Mentions,
      Rooms.Message,
      Rooms.Muter,
      Rooms.QuoteRequest,
      Rooms.Room,
      Search,
      Seasons,
      Seasons.Coinbase,
      Seasons.CoinList,
      Seasons.Errors.PicksClosedError,
      Seasons.Errors.ProductsUnreadError,
      Seasons.Errors.ReasonError,
      Seasons.Errors.SeasonUnknownError,
      Seasons.Leaderboard,
      Seasons.Rules,
      Seasons.Season,
      Seasons.Validations.Reason,
      SkillPacks,
      Supervisor,
      Trading,
      Trading.PaperMath,
      Trading.PaperOrder,
      Trading.Take,
      Trading.TakeCritique,
      Trading.TakeVersion,
      Treasury,
      Usage,
      WalletSteps,
      WalletSteps.Reads,
      WalletSteps.VoteSteps,
      WorkspacePulse,
      YukonScoreboard,
      YukonSprint
    ]

  @doc "The schema Keyfleet's tables live in, for statements that name it."
  @spec schema() :: String.t()
  def schema, do: "keyfleet_app"

  @doc """
  Keyfleet's domains: those in `config :regents, ash_domains` under
  `Regents.Keyfleet`.
  """
  @spec domains() :: [module()]
  def domains do
    for domain <- Application.fetch_env!(:regents, :ash_domains),
        match?(["Regents", "Keyfleet" | _], Module.split(domain)),
        do: domain
  end

  @doc "Checks that the fleet table answers a bounded read."
  def health do
    with {:ok, _rows} <- Regents.Keyfleet.Fleets.list_fleets(query: [limit: 1, select: [:id]]),
         do: :ok
  end
end
