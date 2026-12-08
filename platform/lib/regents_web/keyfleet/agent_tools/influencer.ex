defmodule RegentsWeb.Keyfleet.AgentTools.Influencer do
  @moduledoc """
  Hosted MCP and agent tools for Base (`8453`) Keyfleet v2 Influencer Fleets:
  factory & directory listing, live bonding-curve state, exact micro-USDC
  buy/sell quotes, anti-spoofing on-chain registration, and deterministic
  unsigned transaction calldata preparation.

  Delegates to `RegentsWeb.Keyfleet.AgentTools.Influencer.Answer`, matching the
  HTTP endpoints under `/api/v1/keyfleet/influencer*`.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Influencer.Answer

  @slug [max_length: 80, trim?: false]
  @address [max_length: 128, trim?: false]

  actions do
    action :fleets_list, :map do
      description "Lists pinned Base (8453) KeyfleetInfluencerFactory metadata and all verified Influencer Fleets with curve parameters and paths."
      run fn _input, context -> Answer.mcp(:fleets_list, %{}, context.actor) end
    end

    action :fleet_show, :map do
      description "Reads one verified Influencer Fleet's metadata, live bonding-curve state, caller Key balance/rewards, and #1/#10/#50/#100 curve checkpoints. Accepts wallet as a 0x address, .base.eth Basename, or .eth ENS name."
      argument :slug, :string, allow_nil?: false, constraints: @slug
      argument :wallet, :string, constraints: @address
      run fn input, context -> Answer.mcp(:fleet_show, input.arguments, context.actor) end
    end

    action :quote, :map do
      description "Quotes exact integer micro-USDC and formatted USDC principal, 2%/2%/1% fees, total_cost or net_payout, and post-trade spot price or reserve."
      argument :slug, :string, allow_nil?: false, constraints: @slug
      argument :side, :string, default: "buy", constraints: [max_length: 8]
      argument :amount, :integer, default: 1
      run fn input, context -> Answer.mcp(:quote, input.arguments, context.actor) end
    end

    action :register, :map do
      description "Verifies an on-chain Base KeyfleetInfluencer contract against the pinned factory and registers it in the Keyfleet directory."
      argument :fleet_address, :string, allow_nil?: false, constraints: @address
      argument :slug, :string, constraints: @slug
      argument :forked_from_fleet_id, :string, constraints: [max_length: 100]
      run fn input, context -> Answer.mcp(:register, input.arguments, context.actor) end
    end

    action :prepare_tx, :map do
      description "Builds deterministic unsigned Base (chain 8453) transaction calldata steps for Influencer Fleet deploy, buy, sell, claim, or flush. Never signs or broadcasts. Accepts recipient as a 0x address, .base.eth Basename, or .eth ENS name."
      argument :action, :string, allow_nil?: false, constraints: [max_length: 16]
      argument :slug, :string, constraints: @slug
      argument :fleet_address, :string, constraints: @address
      argument :name, :string, constraints: [max_length: 100]
      argument :description, :string, constraints: [max_length: 240]
      argument :image_link, :string, constraints: [max_length: 512]
      argument :personal_fleet_slug, :string, constraints: [max_length: 100]
      argument :base_price, :integer
      argument :quad_slope, :integer
      argument :include_factory_deploy, :boolean
      argument :amount, :integer
      argument :slippage_bps, :integer
      argument :max_total_cost, :integer
      argument :min_net_payout, :integer
      argument :recipient, :string, constraints: @address
      argument :deadline, :integer
      run fn input, context -> Answer.mcp(:prepare_tx, input.arguments, context.actor) end
    end
  end

  policies do
    policy action([:fleets_list, :fleet_show, :quote, :prepare_tx]) do
      authorize_if actor_attribute_equals(:role, :public)
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if actor_attribute_equals(:role, :agent)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action(:register) do
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
