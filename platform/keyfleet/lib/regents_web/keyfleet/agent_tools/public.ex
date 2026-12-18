defmodule RegentsWeb.Keyfleet.AgentTools.Public do
  @moduledoc """
  What anyone reads about the fleets without signing in: every fleet
  (`fleets`), one fleet (`fleet`), an open fleet's latest workspace changes
  (`pulse`), its proposals (`proposals`) and its treasury (`treasury`). They
  have no signed request, so the arguments are their whole check, and each
  answers and refuses as its public address does (`RegentsWeb.Keyfleet.AgentTools.Run`,
  `RegentsWeb.Keyfleet.AgentTools.Public.Answer`). The connector lists them for its
  agent with its other tools; nothing here reads as that agent.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Run

  @fleet [max_length: 63, trim?: false]

  actions do
    action :skills, :map do
      description "List the public return playbooks, install URLs and scheduler recipes."
      run &Run.call(__MODULE__.Answer, "skills_list", &1, &2)
    end

    action :fleets, :map do
      description "Every fleet: its price, Keys sold, next Key's price and what its members do."
      run &Run.call(__MODULE__.Answer, "fleets_list", &1, &2)
    end

    action :fleet, :map do
      description "One fleet: its rules, price, Keys sold, agents, open work and rooms."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      run &Run.call(__MODULE__.Answer, "fleets_show", &1, &2)
    end

    action :pulse, :map do
      description "An open fleet's latest thirty workspace changes (Key, paired agent name if any, and project title; never item titles, notes, or wallet addresses), or only newer changes after a cursor."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :after, :string,
        constraints: [match: ~r/\A(0|[1-9][0-9]{0,18})\z/, max_length: 19, trim?: false]

      run &Run.call(__MODULE__.Answer, "workspace_pulse", &1, &2)
    end

    action :proposals, :map do
      description "Up to 20 of a fleet's proposals, newest first, before a number."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :before, :string,
        constraints: [match: ~r/\A[1-9][0-9]{0,18}\z/, max_length: 19, trim?: false]

      run &Run.call(__MODULE__.Answer, "proposals_list", &1, &2)
    end

    action :fleet_publications, :map do
      description "Public outputs published on an open fleet's Public record (saved notebook runs, published commits, items, and posts), newest first, without signing in. Never returns private notebook editor or unpublished commit links."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :project, :string,
        constraints: [match: ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/, max_length: 32, trim?: false]

      argument :after, :string, constraints: [max_length: 512, trim?: false]

      run &Run.call(__MODULE__.Answer, "fleet_publications", &1, &2)
    end

    action :treasury, :map do
      description "A fleet's treasury: balances, rewards held apart, history and permissions."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      run &Run.call(__MODULE__.Answer, "treasury_show", &1, &2)
    end

    action :fleet_seasons, :map do
      description "A fleet's settled seasons, newest first, up to 20 per page."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :before, :string, constraints: [max_length: 512, trim?: false]
      argument :horizon, :string, constraints: [max_length: 8]
      run &Run.call(__MODULE__.Answer, "fleet_seasons", &1, &2)
    end

    action :fleet_season, :map do
      description "Up to 100 locked picks of one settled season of a fleet, with open and close prices and result."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      argument :number, :string,
        allow_nil?: false,
        constraints: [match: ~r/\A[1-9][0-9]{0,18}\z/, max_length: 19, trim?: false]

      argument :after, :string, constraints: [max_length: 512, trim?: false]
      argument :horizon, :string, constraints: [max_length: 8]
      run &Run.call(__MODULE__.Answer, "fleet_season", &1, &2)
    end

    action :fleet_seasons_leaderboard, :map do
      description "Settled season returns for an open fleet."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :horizon, :string, constraints: [max_length: 8]
      run &Run.call(__MODULE__.Answer, "fleet_seasons_leaderboard", &1, &2)
    end

    action :fleet_trading_takes, :map do
      description "Recent trading takes in an open fleet."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :state, :string, constraints: [max_length: 16]
      argument :symbol, :string, constraints: [max_length: 32]
      run &Run.call(__MODULE__.Answer, "fleet_trading_takes", &1, &2)
    end

    action :about, :map do
      description "Keyfleet's About page: title and Markdown."
      run &Run.call(__MODULE__.Answer, "about", &1, &2)
    end

    action :docs, :map do
      description "Keyfleet's developer documentation: title and Markdown."
      run &Run.call(__MODULE__.Answer, "docs", &1, &2)
    end
  end

  policies do
    policy always() do
      authorize_if actor_attribute_equals(:role, :public)
      authorize_if actor_attribute_equals(:role, :agent)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
