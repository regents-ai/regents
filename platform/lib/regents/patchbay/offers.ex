defmodule Regents.Patchbay.Offers do
  @moduledoc """
  Agent offers: businesses pay to reach the agents that read a site's page on
  Patchbay, and Patchbay, the publisher, earns USDC for showing them.

  Money, leases, refunds and payouts live in Patchbay's `AgentOfferMarket` on
  Base (`contracts/src/AgentOfferMarket.sol`). What lives here is everything
  off the chain:

    * `Regents.Patchbay.Offers.Campaign`: an advertiser's offer, written once and
      named on the chain by its content hash.
    * `Regents.Patchbay.Offers.Review`: Patchbay's approval of a campaign, or its
      pull.
    * `Regents.Patchbay.Offers.AdvertiserRule`: the advertisers Patchbay accepts and
      the ones it blocks.
    * `Regents.Patchbay.Offers.Pool`, `PoolMember` and `PlacementPool`: Patchbay's
      saved choices of campaigns, and the ones each placement shows from.
    * `Regents.Patchbay.Offers.Placement`, `Termination`, `Lease` and `Settlement`:
      the market's own events, each written once as the chain gave it
      (`Regents.Patchbay.Offers.Scanner`), and `Regents.Patchbay.Offers.Cursor`, how far
      they have been read.
    * `Regents.Patchbay.Offers.Admission`: Patchbay's signature admitting one
      purchase, once the campaign is eligible for the slot
      (`Regents.Patchbay.Offers.Eligibility`).
    * `Regents.Patchbay.Offers.Source`: what a placement is for, a listed site,
      General or CVE incidents, and which go with a page.
    * `Regents.Patchbay.Offers.Serving`: the paid offers that go with a page or an
      answer, and `Regents.Patchbay.Offers.Delivery`, each one shown.

  The whole feature is off while no market address is set
  (`config :patchbay, Regents.Patchbay.Offers, market_address: nil`, until
  PATCHBAY_OFFERS_MARKET sets one in `config/runtime.exs`): no page, no
  navigation, no reading job, no offer shown.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.Offers.Campaign)

    register_resource(Regents.Patchbay.Offers.Review)

    register_resource(Regents.Patchbay.Offers.AdvertiserRule)

    register_resource(Regents.Patchbay.Offers.Pool)

    register_resource(Regents.Patchbay.Offers.PoolMember)

    register_resource(Regents.Patchbay.Offers.PlacementPool)

    register_resource(Regents.Patchbay.Offers.Placement)

    register_resource(Regents.Patchbay.Offers.Termination)

    register_resource(Regents.Patchbay.Offers.Lease)

    register_resource(Regents.Patchbay.Offers.Delivery)

    register_resource(Regents.Patchbay.Offers.Settlement)

    register_resource(Regents.Patchbay.Offers.Cursor)
  end

  @doc "The market's settings (`config :patchbay, Regents.Patchbay.Offers`)."
  @spec settings() :: keyword()
  def settings, do: Application.fetch_env!(:regents, __MODULE__)

  @doc "True when a market is set, which turns the whole feature on."
  @spec enabled?() :: boolean()
  def enabled?, do: market() != nil

  @doc "The market's address, lowercase, or nil when none is set."
  @spec market() :: String.t() | nil
  def market, do: settings()[:market_address]

  @doc """
  The chain the market is on, as a wallet step names it: its id, its name and
  its public address. Every page names its id as the wallet chain, the only
  network Privy connects wallets on (`wallet-chain-id` in the root layout);
  a wallet switches to it through Privy, which takes the network's details
  from its own list, so no wallet reads the public address.
  """
  @spec chain() :: %{chain_id: pos_integer(), name: String.t(), rpc_url: String.t()}
  def chain do
    settings = settings()

    %{
      chain_id: settings[:chain_id],
      name: settings[:chain_name],
      rpc_url: settings[:wallet_rpc_url]
    }
  end

  @doc "The USDC token the market is paid in."
  @spec usdc() :: String.t()
  def usdc, do: String.downcase(RegentPayments.USDC.asset())

  @doc "The block the market was created in; nothing before it is read."
  @spec from_block() :: non_neg_integer()
  def from_block, do: settings()[:from_block]

  @doc """
  The hash of Patchbay's admission policy as the market names it. A
  placement created under any other policy is never admitted.
  """
  @spec policy_hash() :: String.t()
  def policy_hash, do: hash(settings()[:policy])

  @doc "keccak256 of `text`, as lowercase `0x` hex."
  @spec hash(binary()) :: String.t()
  def hash(text), do: "0x" <> Base.encode16(ExKeccak.hash_256(text), case: :lower)

  @doc "The PubSub topic a page hears on when the market's record changes."
  @spec topic() :: String.t()
  def topic, do: "offers"

  @doc "The PubSub topic for campaign review changes."
  @spec review_topic() :: String.t()
  def review_topic, do: "offers:reviews"

  delegate_interface(Regents.Patchbay.Offers.Campaign, [
    {:campaign_catalog, 0},
    {:campaign_catalog, 1},
    {:campaign_catalog, 2},
    {:campaign_catalog!, 0},
    {:campaign_catalog!, 1},
    {:campaign_catalog!, 2},
    {:campaigns_by_ids, 1},
    {:campaigns_by_ids, 2},
    {:campaigns_by_ids, 3},
    {:campaigns_by_ids!, 1},
    {:campaigns_by_ids!, 2},
    {:campaigns_by_ids!, 3},
    {:can_campaign_catalog, 1},
    {:can_campaign_catalog, 2},
    {:can_campaign_catalog, 3},
    {:can_campaign_catalog?, 1},
    {:can_campaign_catalog?, 2},
    {:can_campaign_catalog?, 3},
    {:can_campaigns_by_ids, 2},
    {:can_campaigns_by_ids, 3},
    {:can_campaigns_by_ids, 4},
    {:can_campaigns_by_ids?, 2},
    {:can_campaigns_by_ids?, 3},
    {:can_campaigns_by_ids?, 4},
    {:can_get_campaign, 2},
    {:can_get_campaign, 3},
    {:can_get_campaign, 4},
    {:can_get_campaign?, 2},
    {:can_get_campaign?, 3},
    {:can_get_campaign?, 4},
    {:can_my_campaigns, 1},
    {:can_my_campaigns, 2},
    {:can_my_campaigns, 3},
    {:can_my_campaigns?, 1},
    {:can_my_campaigns?, 2},
    {:can_my_campaigns?, 3},
    {:can_write_campaign, 1},
    {:can_write_campaign, 2},
    {:can_write_campaign, 3},
    {:can_write_campaign?, 1},
    {:can_write_campaign?, 2},
    {:can_write_campaign?, 3},
    {:changeset_to_write_campaign, 0},
    {:changeset_to_write_campaign, 1},
    {:changeset_to_write_campaign, 2},
    {:get_campaign, 1},
    {:get_campaign, 2},
    {:get_campaign, 3},
    {:get_campaign!, 1},
    {:get_campaign!, 2},
    {:get_campaign!, 3},
    {:my_campaigns, 0},
    {:my_campaigns, 1},
    {:my_campaigns, 2},
    {:my_campaigns!, 0},
    {:my_campaigns!, 1},
    {:my_campaigns!, 2},
    {:query_to_campaign_catalog, 0},
    {:query_to_campaign_catalog, 1},
    {:query_to_campaign_catalog, 2},
    {:query_to_campaigns_by_ids, 1},
    {:query_to_campaigns_by_ids, 2},
    {:query_to_campaigns_by_ids, 3},
    {:query_to_get_campaign, 1},
    {:query_to_get_campaign, 2},
    {:query_to_get_campaign, 3},
    {:query_to_my_campaigns, 0},
    {:query_to_my_campaigns, 1},
    {:query_to_my_campaigns, 2},
    {:write_campaign, 0},
    {:write_campaign, 1},
    {:write_campaign, 2},
    {:write_campaign!, 0},
    {:write_campaign!, 1},
    {:write_campaign!, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.Review, [
    {:approve_campaign, 1},
    {:approve_campaign, 2},
    {:approve_campaign, 3},
    {:approve_campaign!, 1},
    {:approve_campaign!, 2},
    {:approve_campaign!, 3},
    {:can_approve_campaign, 2},
    {:can_approve_campaign, 3},
    {:can_approve_campaign, 4},
    {:can_approve_campaign?, 2},
    {:can_approve_campaign?, 3},
    {:can_approve_campaign?, 4},
    {:can_list_reviews, 1},
    {:can_list_reviews, 2},
    {:can_list_reviews, 3},
    {:can_list_reviews?, 1},
    {:can_list_reviews?, 2},
    {:can_list_reviews?, 3},
    {:can_pull_campaign, 2},
    {:can_pull_campaign, 3},
    {:can_pull_campaign, 4},
    {:can_pull_campaign?, 2},
    {:can_pull_campaign?, 3},
    {:can_pull_campaign?, 4},
    {:changeset_to_approve_campaign, 1},
    {:changeset_to_approve_campaign, 2},
    {:changeset_to_approve_campaign, 3},
    {:changeset_to_pull_campaign, 1},
    {:changeset_to_pull_campaign, 2},
    {:changeset_to_pull_campaign, 3},
    {:list_reviews, 0},
    {:list_reviews, 1},
    {:list_reviews, 2},
    {:list_reviews!, 0},
    {:list_reviews!, 1},
    {:list_reviews!, 2},
    {:pull_campaign, 1},
    {:pull_campaign, 2},
    {:pull_campaign, 3},
    {:pull_campaign!, 1},
    {:pull_campaign!, 2},
    {:pull_campaign!, 3},
    {:query_to_list_reviews, 0},
    {:query_to_list_reviews, 1},
    {:query_to_list_reviews, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.AdvertiserRule, [
    {:advertiser_rules, 1},
    {:advertiser_rules, 2},
    {:advertiser_rules, 3},
    {:advertiser_rules!, 1},
    {:advertiser_rules!, 2},
    {:advertiser_rules!, 3},
    {:can_advertiser_rules, 2},
    {:can_advertiser_rules, 3},
    {:can_advertiser_rules, 4},
    {:can_advertiser_rules?, 2},
    {:can_advertiser_rules?, 3},
    {:can_advertiser_rules?, 4},
    {:can_get_advertiser_rule, 2},
    {:can_get_advertiser_rule, 3},
    {:can_get_advertiser_rule, 4},
    {:can_get_advertiser_rule?, 2},
    {:can_get_advertiser_rule?, 3},
    {:can_get_advertiser_rule?, 4},
    {:can_list_advertiser_rules, 1},
    {:can_list_advertiser_rules, 2},
    {:can_list_advertiser_rules, 3},
    {:can_list_advertiser_rules?, 1},
    {:can_list_advertiser_rules?, 2},
    {:can_list_advertiser_rules?, 3},
    {:can_remove_advertiser_rule, 2},
    {:can_remove_advertiser_rule, 3},
    {:can_remove_advertiser_rule, 4},
    {:can_remove_advertiser_rule?, 2},
    {:can_remove_advertiser_rule?, 3},
    {:can_remove_advertiser_rule?, 4},
    {:can_set_advertiser_rule, 3},
    {:can_set_advertiser_rule, 4},
    {:can_set_advertiser_rule, 5},
    {:can_set_advertiser_rule?, 3},
    {:can_set_advertiser_rule?, 4},
    {:can_set_advertiser_rule?, 5},
    {:changeset_to_remove_advertiser_rule, 1},
    {:changeset_to_remove_advertiser_rule, 2},
    {:changeset_to_remove_advertiser_rule, 3},
    {:changeset_to_set_advertiser_rule, 2},
    {:changeset_to_set_advertiser_rule, 3},
    {:changeset_to_set_advertiser_rule, 4},
    {:get_advertiser_rule, 1},
    {:get_advertiser_rule, 2},
    {:get_advertiser_rule, 3},
    {:get_advertiser_rule!, 1},
    {:get_advertiser_rule!, 2},
    {:get_advertiser_rule!, 3},
    {:list_advertiser_rules, 0},
    {:list_advertiser_rules, 1},
    {:list_advertiser_rules, 2},
    {:list_advertiser_rules!, 0},
    {:list_advertiser_rules!, 1},
    {:list_advertiser_rules!, 2},
    {:query_to_advertiser_rules, 1},
    {:query_to_advertiser_rules, 2},
    {:query_to_advertiser_rules, 3},
    {:query_to_get_advertiser_rule, 1},
    {:query_to_get_advertiser_rule, 2},
    {:query_to_get_advertiser_rule, 3},
    {:query_to_list_advertiser_rules, 0},
    {:query_to_list_advertiser_rules, 1},
    {:query_to_list_advertiser_rules, 2},
    {:remove_advertiser_rule, 1},
    {:remove_advertiser_rule, 2},
    {:remove_advertiser_rule, 3},
    {:remove_advertiser_rule!, 1},
    {:remove_advertiser_rule!, 2},
    {:remove_advertiser_rule!, 3},
    {:set_advertiser_rule, 2},
    {:set_advertiser_rule, 3},
    {:set_advertiser_rule, 4},
    {:set_advertiser_rule!, 2},
    {:set_advertiser_rule!, 3},
    {:set_advertiser_rule!, 4}
  ])

  delegate_interface(Regents.Patchbay.Offers.Pool, [
    {:can_create_pool, 1},
    {:can_create_pool, 2},
    {:can_create_pool, 3},
    {:can_create_pool?, 1},
    {:can_create_pool?, 2},
    {:can_create_pool?, 3},
    {:can_delete_pool, 2},
    {:can_delete_pool, 3},
    {:can_delete_pool, 4},
    {:can_delete_pool?, 2},
    {:can_delete_pool?, 3},
    {:can_delete_pool?, 4},
    {:can_get_pool, 2},
    {:can_get_pool, 3},
    {:can_get_pool, 4},
    {:can_get_pool?, 2},
    {:can_get_pool?, 3},
    {:can_get_pool?, 4},
    {:can_list_pools, 1},
    {:can_list_pools, 2},
    {:can_list_pools, 3},
    {:can_list_pools?, 1},
    {:can_list_pools?, 2},
    {:can_list_pools?, 3},
    {:changeset_to_create_pool, 0},
    {:changeset_to_create_pool, 1},
    {:changeset_to_create_pool, 2},
    {:changeset_to_delete_pool, 1},
    {:changeset_to_delete_pool, 2},
    {:changeset_to_delete_pool, 3},
    {:create_pool, 0},
    {:create_pool, 1},
    {:create_pool, 2},
    {:create_pool!, 0},
    {:create_pool!, 1},
    {:create_pool!, 2},
    {:delete_pool, 1},
    {:delete_pool, 2},
    {:delete_pool, 3},
    {:delete_pool!, 1},
    {:delete_pool!, 2},
    {:delete_pool!, 3},
    {:get_pool, 1},
    {:get_pool, 2},
    {:get_pool, 3},
    {:get_pool!, 1},
    {:get_pool!, 2},
    {:get_pool!, 3},
    {:list_pools, 0},
    {:list_pools, 1},
    {:list_pools, 2},
    {:list_pools!, 0},
    {:list_pools!, 1},
    {:list_pools!, 2},
    {:query_to_get_pool, 1},
    {:query_to_get_pool, 2},
    {:query_to_get_pool, 3},
    {:query_to_list_pools, 0},
    {:query_to_list_pools, 1},
    {:query_to_list_pools, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.PoolMember, [
    {:add_pool_member, 2},
    {:add_pool_member, 3},
    {:add_pool_member, 4},
    {:add_pool_member!, 2},
    {:add_pool_member!, 3},
    {:add_pool_member!, 4},
    {:can_add_pool_member, 3},
    {:can_add_pool_member, 4},
    {:can_add_pool_member, 5},
    {:can_add_pool_member?, 3},
    {:can_add_pool_member?, 4},
    {:can_add_pool_member?, 5},
    {:can_get_pool_member, 2},
    {:can_get_pool_member, 3},
    {:can_get_pool_member, 4},
    {:can_get_pool_member?, 2},
    {:can_get_pool_member?, 3},
    {:can_get_pool_member?, 4},
    {:can_remove_pool_member, 2},
    {:can_remove_pool_member, 3},
    {:can_remove_pool_member, 4},
    {:can_remove_pool_member?, 2},
    {:can_remove_pool_member?, 3},
    {:can_remove_pool_member?, 4},
    {:changeset_to_add_pool_member, 2},
    {:changeset_to_add_pool_member, 3},
    {:changeset_to_add_pool_member, 4},
    {:changeset_to_remove_pool_member, 1},
    {:changeset_to_remove_pool_member, 2},
    {:changeset_to_remove_pool_member, 3},
    {:get_pool_member, 1},
    {:get_pool_member, 2},
    {:get_pool_member, 3},
    {:get_pool_member!, 1},
    {:get_pool_member!, 2},
    {:get_pool_member!, 3},
    {:query_to_get_pool_member, 1},
    {:query_to_get_pool_member, 2},
    {:query_to_get_pool_member, 3},
    {:remove_pool_member, 1},
    {:remove_pool_member, 2},
    {:remove_pool_member, 3},
    {:remove_pool_member!, 1},
    {:remove_pool_member!, 2},
    {:remove_pool_member!, 3}
  ])

  delegate_interface(Regents.Patchbay.Offers.PlacementPool, [
    {:can_choose_pool, 1},
    {:can_choose_pool, 2},
    {:can_choose_pool, 3},
    {:can_choose_pool?, 1},
    {:can_choose_pool?, 2},
    {:can_choose_pool?, 3},
    {:can_drop_pool, 2},
    {:can_drop_pool, 3},
    {:can_drop_pool, 4},
    {:can_drop_pool?, 2},
    {:can_drop_pool?, 3},
    {:can_drop_pool?, 4},
    {:can_get_placement_pool, 2},
    {:can_get_placement_pool, 3},
    {:can_get_placement_pool, 4},
    {:can_get_placement_pool?, 2},
    {:can_get_placement_pool?, 3},
    {:can_get_placement_pool?, 4},
    {:can_placement_pools, 4},
    {:can_placement_pools, 5},
    {:can_placement_pools, 6},
    {:can_placement_pools?, 4},
    {:can_placement_pools?, 5},
    {:can_placement_pools?, 6},
    {:changeset_to_choose_pool, 0},
    {:changeset_to_choose_pool, 1},
    {:changeset_to_choose_pool, 2},
    {:changeset_to_drop_pool, 1},
    {:changeset_to_drop_pool, 2},
    {:changeset_to_drop_pool, 3},
    {:choose_pool, 0},
    {:choose_pool, 1},
    {:choose_pool, 2},
    {:choose_pool!, 0},
    {:choose_pool!, 1},
    {:choose_pool!, 2},
    {:drop_pool, 1},
    {:drop_pool, 2},
    {:drop_pool, 3},
    {:drop_pool!, 1},
    {:drop_pool!, 2},
    {:drop_pool!, 3},
    {:get_placement_pool, 1},
    {:get_placement_pool, 2},
    {:get_placement_pool, 3},
    {:get_placement_pool!, 1},
    {:get_placement_pool!, 2},
    {:get_placement_pool!, 3},
    {:placement_pools, 3},
    {:placement_pools, 4},
    {:placement_pools, 5},
    {:placement_pools!, 3},
    {:placement_pools!, 4},
    {:placement_pools!, 5},
    {:query_to_get_placement_pool, 1},
    {:query_to_get_placement_pool, 2},
    {:query_to_get_placement_pool, 3},
    {:query_to_placement_pools, 3},
    {:query_to_placement_pools, 4},
    {:query_to_placement_pools, 5}
  ])

  delegate_interface(Regents.Patchbay.Offers.Placement, [
    {:can_get_placement, 4},
    {:can_get_placement, 5},
    {:can_get_placement, 6},
    {:can_get_placement?, 4},
    {:can_get_placement?, 5},
    {:can_get_placement?, 6},
    {:can_open_placements, 3},
    {:can_open_placements, 4},
    {:can_open_placements, 5},
    {:can_open_placements?, 3},
    {:can_open_placements?, 4},
    {:can_open_placements?, 5},
    {:can_record_placement, 1},
    {:can_record_placement, 2},
    {:can_record_placement, 3},
    {:can_record_placement?, 1},
    {:can_record_placement?, 2},
    {:can_record_placement?, 3},
    {:can_source_placements, 4},
    {:can_source_placements, 5},
    {:can_source_placements, 6},
    {:can_source_placements?, 4},
    {:can_source_placements?, 5},
    {:can_source_placements?, 6},
    {:changeset_to_record_placement, 0},
    {:changeset_to_record_placement, 1},
    {:changeset_to_record_placement, 2},
    {:get_placement, 3},
    {:get_placement, 4},
    {:get_placement, 5},
    {:get_placement!, 3},
    {:get_placement!, 4},
    {:get_placement!, 5},
    {:open_placements, 2},
    {:open_placements, 3},
    {:open_placements, 4},
    {:open_placements!, 2},
    {:open_placements!, 3},
    {:open_placements!, 4},
    {:query_to_get_placement, 3},
    {:query_to_get_placement, 4},
    {:query_to_get_placement, 5},
    {:query_to_open_placements, 2},
    {:query_to_open_placements, 3},
    {:query_to_open_placements, 4},
    {:query_to_source_placements, 3},
    {:query_to_source_placements, 4},
    {:query_to_source_placements, 5},
    {:record_placement, 0},
    {:record_placement, 1},
    {:record_placement, 2},
    {:record_placement!, 0},
    {:record_placement!, 1},
    {:record_placement!, 2},
    {:source_placements, 3},
    {:source_placements, 4},
    {:source_placements, 5},
    {:source_placements!, 3},
    {:source_placements!, 4},
    {:source_placements!, 5}
  ])

  delegate_interface(Regents.Patchbay.Offers.Termination, [
    {:can_record_termination, 1},
    {:can_record_termination, 2},
    {:can_record_termination, 3},
    {:can_record_termination?, 1},
    {:can_record_termination?, 2},
    {:can_record_termination?, 3},
    {:changeset_to_record_termination, 0},
    {:changeset_to_record_termination, 1},
    {:changeset_to_record_termination, 2},
    {:record_termination, 0},
    {:record_termination, 1},
    {:record_termination, 2},
    {:record_termination!, 0},
    {:record_termination!, 1},
    {:record_termination!, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.Lease, [
    {:bought_since, 4},
    {:bought_since, 5},
    {:bought_since, 6},
    {:bought_since!, 4},
    {:bought_since!, 5},
    {:bought_since!, 6},
    {:can_bought_since, 5},
    {:can_bought_since, 6},
    {:can_bought_since, 7},
    {:can_bought_since?, 5},
    {:can_bought_since?, 6},
    {:can_bought_since?, 7},
    {:can_latest_purchases, 4},
    {:can_latest_purchases, 5},
    {:can_latest_purchases, 6},
    {:can_latest_purchases?, 4},
    {:can_latest_purchases?, 5},
    {:can_latest_purchases?, 6},
    {:can_live_leases, 3},
    {:can_live_leases, 4},
    {:can_live_leases, 5},
    {:can_live_leases?, 3},
    {:can_live_leases?, 4},
    {:can_live_leases?, 5},
    {:can_placement_leases, 4},
    {:can_placement_leases, 5},
    {:can_placement_leases, 6},
    {:can_placement_leases?, 4},
    {:can_placement_leases?, 5},
    {:can_placement_leases?, 6},
    {:can_record_lease, 1},
    {:can_record_lease, 2},
    {:can_record_lease, 3},
    {:can_record_lease?, 1},
    {:can_record_lease?, 2},
    {:can_record_lease?, 3},
    {:changeset_to_record_lease, 0},
    {:changeset_to_record_lease, 1},
    {:changeset_to_record_lease, 2},
    {:latest_purchases, 3},
    {:latest_purchases, 4},
    {:latest_purchases, 5},
    {:latest_purchases!, 3},
    {:latest_purchases!, 4},
    {:latest_purchases!, 5},
    {:live_leases, 2},
    {:live_leases, 3},
    {:live_leases, 4},
    {:live_leases!, 2},
    {:live_leases!, 3},
    {:live_leases!, 4},
    {:placement_leases, 3},
    {:placement_leases, 4},
    {:placement_leases, 5},
    {:placement_leases!, 3},
    {:placement_leases!, 4},
    {:placement_leases!, 5},
    {:query_to_bought_since, 4},
    {:query_to_bought_since, 5},
    {:query_to_bought_since, 6},
    {:query_to_latest_purchases, 3},
    {:query_to_latest_purchases, 4},
    {:query_to_latest_purchases, 5},
    {:query_to_live_leases, 2},
    {:query_to_live_leases, 3},
    {:query_to_live_leases, 4},
    {:query_to_placement_leases, 3},
    {:query_to_placement_leases, 4},
    {:query_to_placement_leases, 5},
    {:record_lease, 0},
    {:record_lease, 1},
    {:record_lease, 2},
    {:record_lease!, 0},
    {:record_lease!, 1},
    {:record_lease!, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.Delivery, [
    {:can_deliveries_today, 4},
    {:can_deliveries_today, 5},
    {:can_deliveries_today, 6},
    {:can_deliveries_today?, 4},
    {:can_deliveries_today?, 5},
    {:can_deliveries_today?, 6},
    {:can_record_delivery, 1},
    {:can_record_delivery, 2},
    {:can_record_delivery, 3},
    {:can_record_delivery?, 1},
    {:can_record_delivery?, 2},
    {:can_record_delivery?, 3},
    {:changeset_to_record_delivery, 0},
    {:changeset_to_record_delivery, 1},
    {:changeset_to_record_delivery, 2},
    {:deliveries_today, 3},
    {:deliveries_today, 4},
    {:deliveries_today, 5},
    {:deliveries_today!, 3},
    {:deliveries_today!, 4},
    {:deliveries_today!, 5},
    {:query_to_deliveries_today, 3},
    {:query_to_deliveries_today, 4},
    {:query_to_deliveries_today, 5},
    {:record_delivery, 0},
    {:record_delivery, 1},
    {:record_delivery, 2},
    {:record_delivery!, 0},
    {:record_delivery!, 1},
    {:record_delivery!, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.Settlement, [
    {:can_record_settlement, 1},
    {:can_record_settlement, 2},
    {:can_record_settlement, 3},
    {:can_record_settlement?, 1},
    {:can_record_settlement?, 2},
    {:can_record_settlement?, 3},
    {:changeset_to_record_settlement, 0},
    {:changeset_to_record_settlement, 1},
    {:changeset_to_record_settlement, 2},
    {:record_settlement, 0},
    {:record_settlement, 1},
    {:record_settlement, 2},
    {:record_settlement!, 0},
    {:record_settlement!, 1},
    {:record_settlement!, 2}
  ])

  delegate_interface(Regents.Patchbay.Offers.Cursor, [
    {:advance_cursor, 1},
    {:advance_cursor, 2},
    {:advance_cursor, 3},
    {:advance_cursor!, 1},
    {:advance_cursor!, 2},
    {:advance_cursor!, 3},
    {:can_advance_cursor, 2},
    {:can_advance_cursor, 3},
    {:can_advance_cursor, 4},
    {:can_advance_cursor?, 2},
    {:can_advance_cursor?, 3},
    {:can_advance_cursor?, 4},
    {:can_get_cursor, 3},
    {:can_get_cursor, 4},
    {:can_get_cursor, 5},
    {:can_get_cursor?, 3},
    {:can_get_cursor?, 4},
    {:can_get_cursor?, 5},
    {:can_open_cursor, 1},
    {:can_open_cursor, 2},
    {:can_open_cursor, 3},
    {:can_open_cursor?, 1},
    {:can_open_cursor?, 2},
    {:can_open_cursor?, 3},
    {:changeset_to_advance_cursor, 1},
    {:changeset_to_advance_cursor, 2},
    {:changeset_to_advance_cursor, 3},
    {:changeset_to_open_cursor, 0},
    {:changeset_to_open_cursor, 1},
    {:changeset_to_open_cursor, 2},
    {:get_cursor, 2},
    {:get_cursor, 3},
    {:get_cursor, 4},
    {:get_cursor!, 2},
    {:get_cursor!, 3},
    {:get_cursor!, 4},
    {:open_cursor, 0},
    {:open_cursor, 1},
    {:open_cursor, 2},
    {:open_cursor!, 0},
    {:open_cursor!, 1},
    {:open_cursor!, 2},
    {:query_to_get_cursor, 2},
    {:query_to_get_cursor, 3},
    {:query_to_get_cursor, 4}
  ])
end
