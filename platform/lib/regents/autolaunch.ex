defmodule Regents.Autolaunch do
  @moduledoc false
  use Boundary,
    top_level?: true,
    deps: [Regents, Regents.Chain],
    exports: [
      AgentBid,
      AgentBid.Refused,
      AgentDrafts,
      AgentFinish,
      AgentFinish.Refused,
      AgentLaunch,
      AgentLaunch.Refused,
      AgentPayment,
      AgentPayment.Refused,
      AgentRobinhoodBid,
      AgentRobinhoodBid.Refused,
      AgentStake,
      AgentStake.Refused,
      AgentSwap,
      AgentSwap.Refused,
      Auction,
      AuctionBook,
      AuctionFigures,
      AuctionReading,
      AuctionSnapshot,
      AuctionStats,
      Automations,
      Bid,
      BidActions,
      BidPrice,
      BidSettlementActions,
      Chain.Abi,
      Chain.Calls,
      Chain.Client,
      Chain.Multicall,
      Chain.Rpc,
      ChainHead,
      CoveredCalls,
      CoveredCalls.Answer,
      CoveredCalls.Book,
      CoveredCalls.Chain,
      CoveredCalls.Deployment,
      CoveredCalls.Market,
      CoveredCalls.PriceLine,
      CoveredCalls.Quote,
      CoveredCalls.Refused,
      CoveredCalls.Sales,
      CoveredCalls.Steps,
      CoveredCalls.Terms,
      DexScreener,
      Earn,
      Earn.Amount,
      Earn.Answer,
      Earn.Catalog,
      Earn.Chain,
      Earn.Product,
      Earn.Refused,
      Earn.SharedTerms,
      Earn.States,
      Earn.Steps,
      Exposure,
      Exposure.Chain,
      Exposure.Deployment,
      Exposure.Series,
      Exposure.Steps,
      HomeMarket,
      ImageColor,
      Lab,
      LabProjection,
      LaunchActions,
      LaunchChain,
      LaunchDiscovery,
      LaunchDiscovery.Count,
      LaunchDraft,
      LaunchDraftImageStorage,
      LaunchLinks,
      LaunchReviews,
      Listings,
      MarketIntelligence,
      MarketIntelligence.Refresher,
      MemestockLanes,
      Opportunities,
      Options,
      Options.Adapters.Greek,
      Options.Adapters.V2,
      Options.Compare,
      Options.Config,
      Options.Market,
      Options.Math,
      Options.Refused,
      Options.Service,
      Pool,
      Pool.Math,
      Prelaunch,
      PublicIdentity,
      ReadCache,
      ReadFailedError,
      ReadFailure,
      RegentFacts,
      Robinhood.Discovery,
      Robinhood.Lab,
      Robinhood.Launchpad,
      Robinhood.Positions,
      Robinhood.StockBidActions,
      Search,
      ShareVideoRequest,
      Stocks.AdmissionBatch,
      Stocks.Amounts,
      Stocks.Assets,
      Stocks.Directory,
      Stocks.Faucet,
      Stocks.FeeSchedule,
      Stocks.Lab,
      Stocks.LaunchActions,
      Stocks.LaunchDraft,
      Stocks.LaunchDraftImageStorage,
      Stocks.MarketData,
      Stocks.StakeActions,
      Stocks.Stock,
      Stocks.UpcomingCatalog,
      StoredImage,
      Subject,
      SubjectWalletActions,
      Supervisor,
      SwapActions,
      Ticker,
      Token,
      TokenHoldings,
      TokenTrade,
      TokenTrades,
      WalletXray,
      WalletXray.Advisor,
      WalletXray.ChainReader,
      Trade.Answer,
      Trade.Catalog,
      Trade.Quote,
      Trade.Spreads,
      Trade.Steps,
      Trade.Strategy,
      TreasurySecurity,
      UnavailableError
    ]

  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  @tool_opts [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]

  alias __MODULE__, as: AL
  alias Regents.Autolaunch.{Lab, Robinhood, Stocks}

  tools do
    tool :prepare_swap, resource_ref(AL.AgentSwap), :prepare do
      title("Prepare a Base swap")

      description "Review one exact-input buy or sell of a listed token on Base mainnet and return unsigned wallet steps. Only the person's verified linked wallet signs and sends each step."

      annotations(@tool_opts)
    end

    tool :prepare_payment, resource_ref(AL.AgentPayment), :prepare do
      title("Prepare a Base revenue payment")

      description "Review one payment or sweep into a listed Revstake token's revenue split on Base mainnet and return unsigned wallet steps. Only the person's verified linked wallet signs and sends each step."

      annotations(@tool_opts)
    end
  end

  resources do
    register_resource(Regents.Autolaunch.BidActivity)
    register_resource(Regents.Autolaunch.BidSettlement)
    register_resource(Regents.Autolaunch.TokenTrade)
    register_resource(Regents.Autolaunch.TokenRevenue)
    register_resource(Regents.Autolaunch.TokenStake)
    register_resource(Regents.Autolaunch.ShareVideoRequest)
    register_resource(Regents.Autolaunch.AuctionReading)
    register_resource(Regents.Autolaunch.AuctionPricePoint)
    register_resource(Regents.Autolaunch.LaunchDraft)
    register_resource(Regents.Autolaunch.LaunchDraftImage)
    register_resource(Regents.Autolaunch.Auction)
    register_resource(Regents.Autolaunch.LaunchOperation)
    register_resource(Regents.Autolaunch.Stocks.LaunchDraft)
    register_resource(Regents.Autolaunch.Stocks.LaunchDraftImage)
    register_resource(Regents.Autolaunch.Stocks.LaunchOperation)
    register_resource(Regents.Autolaunch.Stocks.Stock)
    register_resource(Regents.Autolaunch.Stocks.AdmissionScan)
    register_resource(Regents.Autolaunch.Stocks.StockCandidate)
    register_resource(Regents.Autolaunch.Token)
    register_resource(Regents.Autolaunch.Subject)
    register_resource(Regents.Autolaunch.PaymentLink)
    register_resource(Regents.Autolaunch.LaunchJob)
    register_resource(Regents.Autolaunch.Bid)
    register_resource(Regents.Autolaunch.TreasurySecurityReport)
    register_resource(Regents.Autolaunch.AgentBid)
    register_resource(Regents.Autolaunch.AgentRobinhoodBid)
    register_resource(Regents.Autolaunch.AgentLaunch)
    register_resource(Regents.Autolaunch.AgentFinish)
    register_resource(Regents.Autolaunch.AgentSwap)
    register_resource(Regents.Autolaunch.AgentPayment)
    register_resource(Regents.Autolaunch.AgentStake)
    register_resource(Regents.Autolaunch.Robinhood.LaunchReview)
    register_resource(Regents.Autolaunch.LaunchDiscovery)
    register_resource(Regents.Autolaunch.AuctionFinish)
    register_resource(Regents.Autolaunch.AuctionFinish.Transaction)
    register_resource(Regents.Autolaunch.XConnection)
  end

  def count_my_auctions!(opts),
    do:
      AL.Auction
      |> Ash.Query.for_read(:by_creator, %{}, opts)
      |> Ash.Query.unset([:limit, :sort])
      |> Ash.count!()

  def sketch_launch_draft(%{__struct__: AL.LaunchDraft} = d, act, vals)
      when act in [:autosave_token_details, :autosave_treasury],
      do: sketch_draft(d, act, vals)

  def sketch_stocks_launch_draft(%{__struct__: Stocks.LaunchDraft} = d, act, vals)
      when act in [:autosave_token_details, :autosave_terms, :choose_chain],
      do: sketch_draft(d, act, vals)

  defp sketch_draft(d, act, vals) do
    case d |> Ash.Changeset.for_update(act, vals) |> Ash.Changeset.apply_attributes() do
      {:ok, sk} -> {:ok, sk}
      {:error, cs} -> {:error, Ash.Error.to_error_class(cs.errors)}
    end
  end

  def health do
    case sitemap_auctions(query: [limit: 1, select: [:id]]) do
      {:ok, _} -> :ok
      err -> err
    end
  end

  def observe_treasury_security(addr, ev, opts \\ []),
    do: AL.TreasurySecurity.observe(addr, ev, Keyword.get(opts, :actor))

  def current_treasury_security(addr, opts \\ []) do
    with {:ok, addr} <- RegentChain.Address.normalize(addr),
         {:ok, reps} <- list_treasury_security_reports(addr, opts),
         do: {:ok, List.first(reps)}
  end

  def quote_auction_bid(id, amt, max_p, opts \\ []),
    do: AL.BidActions.quote(id, amt, max_p, opts)

  def site_url, do: Application.get_env(:regents, :site_origin, "http://localhost:4000")

  def load_deployments! do
    for {setting, loader} <- [
          autolaunch_base_deployment: Lab,
          autolaunch_base_stocks_deployment: Stocks.Lab,
          autolaunch_robinhood_deployment: Robinhood.Lab,
          autolaunch_base_covered_calls_deployment: AL.CoveredCalls.Deployment,
          autolaunch_base_exposure_deployment: AL.Exposure.Deployment
        ],
        {:ok, path} <- [Application.fetch_env(:regents, setting)],
        do: Lab.loaded!(loader, path)

    :ok
  end

  delegate_interface(Regents.Autolaunch.BidActivity, [
    {1..3, [:auction_bids, :auction_bids!, :query_to_auction_bids]},
    {2..4,
     [:auction_bid, :auction_bid!, :can_auction_bids, :can_auction_bids?, :query_to_auction_bid]},
    {3..5, [:can_auction_bid, :can_auction_bid?]}
  ])

  delegate_interface(Regents.Autolaunch.BidSettlement, [
    {2..4, [:bid_settlements, :bid_settlements!, :query_to_bid_settlements]},
    {3..5, [:can_bid_settlements, :can_bid_settlements?]}
  ])

  delegate_interface(Regents.Autolaunch.TokenTrade, [
    {1..3, [:query_to_token_trades, :token_trades, :token_trades!]},
    {2..4, [:can_token_trades, :can_token_trades?]}
  ])

  delegate_interface(Regents.Autolaunch.TokenRevenue, [
    {1..3, [:query_to_token_revenue, :token_revenue, :token_revenue!]},
    {2..4, [:can_token_revenue, :can_token_revenue?]}
  ])

  delegate_interface(Regents.Autolaunch.ShareVideoRequest, [
    {0..2, [:changeset_to_request_share_video, :request_share_video, :request_share_video!]},
    {1..3,
     [
       :can_request_share_video,
       :can_request_share_video?,
       :changeset_to_hand_over_share_video,
       :hand_over_share_video,
       :hand_over_share_video!,
       :latest_share_video_request,
       :latest_share_video_request!,
       :query_to_latest_share_video_request,
       :query_to_share_video_mp4,
       :share_video_mp4,
       :share_video_mp4!,
       :share_video_room,
       :share_video_room!
     ]},
    {2..4,
     [
       :can_hand_over_share_video,
       :can_hand_over_share_video?,
       :can_latest_share_video_request,
       :can_latest_share_video_request?,
       :can_share_video_mp4,
       :can_share_video_mp4?,
       :can_share_video_room,
       :can_share_video_room?
     ]},
    {4..6,
     [
       :own_market_share_video_requests,
       :own_market_share_video_requests!,
       :own_share_video_requests,
       :own_share_video_requests!,
       :query_to_own_market_share_video_requests,
       :query_to_own_share_video_requests
     ]},
    {5..7,
     [
       :can_own_market_share_video_requests,
       :can_own_market_share_video_requests?,
       :can_own_share_video_requests,
       :can_own_share_video_requests?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.AuctionReading, [
    {0..2,
     [:changeset_to_record_auction_reading, :record_auction_reading, :record_auction_reading!]},
    {1..3,
     [
       :can_record_auction_reading,
       :can_record_auction_reading?,
       :changeset_to_degrade_auction_reading,
       :changeset_to_refresh_auction_reading,
       :degrade_auction_reading,
       :degrade_auction_reading!,
       :get_auction_reading,
       :get_auction_reading!,
       :query_to_get_auction_reading,
       :refresh_auction_reading,
       :refresh_auction_reading!
     ]},
    {2..4,
     [
       :can_degrade_auction_reading,
       :can_degrade_auction_reading?,
       :can_get_auction_reading,
       :can_get_auction_reading?,
       :can_refresh_auction_reading,
       :can_refresh_auction_reading?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.AuctionPricePoint, [
    {1..3, [:auction_price_points, :auction_price_points!, :query_to_auction_price_points]},
    {2..4,
     [
       :can_auction_price_points,
       :can_auction_price_points?,
       :latest_price_point_before,
       :latest_price_point_before!,
       :query_to_latest_price_point_before
     ]},
    {3..5, [:can_latest_price_point_before, :can_latest_price_point_before?]}
  ])

  delegate_interface(Regents.Autolaunch.LaunchDraft, [
    {0..2,
     [
       :changeset_to_create_launch_draft,
       :create_launch_draft,
       :create_launch_draft!,
       :get_my_account_launch_draft,
       :get_my_account_launch_draft!,
       :list_my_launch_drafts,
       :list_my_launch_drafts!,
       :query_to_get_my_account_launch_draft,
       :query_to_list_my_launch_drafts
     ]},
    {1..3,
     [
       :autosave_launch_token_details,
       :autosave_launch_token_details!,
       :autosave_launch_treasury,
       :autosave_launch_treasury!,
       :can_create_launch_draft,
       :can_create_launch_draft?,
       :can_get_my_account_launch_draft,
       :can_get_my_account_launch_draft?,
       :can_list_my_launch_drafts,
       :can_list_my_launch_drafts?,
       :changeset_to_autosave_launch_token_details,
       :changeset_to_autosave_launch_treasury,
       :changeset_to_clear_launch_draft,
       :clear_launch_draft,
       :clear_launch_draft!,
       :get_my_launch_draft,
       :get_my_launch_draft!,
       :get_my_launch_draft_for_update,
       :get_my_launch_draft_for_update!,
       :query_to_get_my_launch_draft,
       :query_to_get_my_launch_draft_for_update
     ]},
    {2..4,
     [
       :attach_launch_draft_image,
       :attach_launch_draft_image!,
       :can_autosave_launch_token_details,
       :can_autosave_launch_token_details?,
       :can_autosave_launch_treasury,
       :can_autosave_launch_treasury?,
       :can_clear_launch_draft,
       :can_clear_launch_draft?,
       :can_get_my_launch_draft,
       :can_get_my_launch_draft?,
       :can_get_my_launch_draft_for_update,
       :can_get_my_launch_draft_for_update?,
       :changeset_to_attach_launch_draft_image,
       :changeset_to_confirm_launch_agent_treasury,
       :confirm_launch_agent_treasury,
       :confirm_launch_agent_treasury!
     ]},
    {3..5,
     [
       :can_attach_launch_draft_image,
       :can_attach_launch_draft_image?,
       :can_confirm_launch_agent_treasury,
       :can_confirm_launch_agent_treasury?,
       :query_to_launch_draft_naming_listed_launch
     ]}
  ])

  delegate_interface(Regents.Autolaunch.LaunchDraftImage, [
    {1..3,
     [
       :launch_draft_image_colors,
       :launch_draft_image_colors!,
       :query_to_launch_draft_image_colors
     ]},
    {2..4,
     [
       :can_launch_draft_image_colors,
       :can_launch_draft_image_colors?,
       :get_my_launch_draft_image_by_id,
       :get_my_launch_draft_image_by_id!,
       :get_my_launch_draft_image_for_reuse,
       :get_my_launch_draft_image_for_reuse!,
       :get_public_launch_draft_image,
       :get_public_launch_draft_image!,
       :query_to_get_my_launch_draft_image_by_id,
       :query_to_get_my_launch_draft_image_for_reuse,
       :query_to_get_public_launch_draft_image
     ]},
    {3..5,
     [
       :can_get_my_launch_draft_image_by_id,
       :can_get_my_launch_draft_image_by_id?,
       :can_get_my_launch_draft_image_for_reuse,
       :can_get_my_launch_draft_image_for_reuse?,
       :can_get_public_launch_draft_image,
       :can_get_public_launch_draft_image?
     ]},
    {4..6,
     [
       :changeset_to_create_launch_draft_image,
       :create_launch_draft_image,
       :create_launch_draft_image!
     ]},
    {5..7, [:can_create_launch_draft_image, :can_create_launch_draft_image?]}
  ])

  delegate_interface(Regents.Autolaunch.Auction, [
    {0..2,
     [
       :auction_counts,
       :auction_counts!,
       :changeset_to_record_launch_auction,
       :list_my_auctions,
       :list_my_auctions!,
       :query_to_list_my_auctions,
       :query_to_sitemap_auctions,
       :record_launch_auction,
       :record_launch_auction!,
       :sitemap_auctions,
       :sitemap_auctions!
     ]},
    {1..3,
     [
       :can_auction_counts,
       :can_auction_counts?,
       :can_list_my_auctions,
       :can_list_my_auctions?,
       :can_record_launch_auction,
       :can_record_launch_auction?,
       :can_sitemap_auctions,
       :can_sitemap_auctions?,
       :get_held_robinhood_auction,
       :get_held_robinhood_auction!,
       :get_lab_market_auction_for_update,
       :get_lab_market_auction_for_update!,
       :get_listed_auction,
       :get_listed_auction!,
       :get_public_auction,
       :get_public_auction!,
       :get_robinhood_auction,
       :get_robinhood_auction!,
       :list_path_peers,
       :list_path_peers!,
       :query_to_get_held_robinhood_auction,
       :query_to_get_lab_market_auction_for_update,
       :query_to_get_listed_auction,
       :query_to_get_public_auction,
       :query_to_get_robinhood_auction,
       :query_to_list_path_peers
     ]},
    {2..4,
     [
       :bid_position,
       :bid_position!,
       :can_get_held_robinhood_auction,
       :can_get_held_robinhood_auction?,
       :can_get_lab_market_auction_for_update,
       :can_get_lab_market_auction_for_update?,
       :can_get_listed_auction,
       :can_get_listed_auction?,
       :can_get_public_auction,
       :can_get_public_auction?,
       :can_get_robinhood_auction,
       :can_get_robinhood_auction?,
       :can_list_path_peers,
       :can_list_path_peers?,
       :get_auction_by_chain_address,
       :get_auction_by_chain_address!,
       :list_auctions_by_path,
       :list_auctions_by_path!,
       :query_to_get_auction_by_chain_address,
       :query_to_list_auctions_by_path
     ]},
    {3..5,
     [
       :can_bid_position,
       :can_bid_position?,
       :can_get_auction_by_chain_address,
       :can_get_auction_by_chain_address?,
       :can_list_auctions_by_path,
       :can_list_auctions_by_path?,
       :changeset_to_refresh_lab_market_auction,
       :refresh_lab_market_auction,
       :refresh_lab_market_auction!
     ]},
    {4..6, [:can_refresh_lab_market_auction, :can_refresh_lab_market_auction?]}
  ])

  delegate_interface(Regents.Autolaunch.LaunchOperation, [
    {1..3,
     [
       :changeset_to_verify_launch_review,
       :get_launch_review_by_action_id,
       :get_launch_review_by_action_id!,
       :lock_launch_review,
       :lock_launch_review!,
       :query_to_get_launch_review_by_action_id,
       :query_to_lock_launch_review,
       :verify_launch_review,
       :verify_launch_review!
     ]},
    {2..4,
     [
       :can_get_launch_review_by_action_id,
       :can_get_launch_review_by_action_id?,
       :can_lock_launch_review,
       :can_lock_launch_review?,
       :can_verify_launch_review,
       :can_verify_launch_review?,
       :list_launch_reviews_for_signer,
       :list_launch_reviews_for_signer!,
       :query_to_list_launch_reviews_for_signer
     ]},
    {3..5, [:can_list_launch_reviews_for_signer, :can_list_launch_reviews_for_signer?]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.LaunchDraft, [
    {0..2,
     [
       :changeset_to_create_stocks_launch_draft,
       :create_stocks_launch_draft,
       :create_stocks_launch_draft!,
       :get_my_stocks_launch_draft,
       :get_my_stocks_launch_draft!,
       :query_to_get_my_stocks_launch_draft
     ]},
    {1..3,
     [
       :autosave_stocks_terms,
       :autosave_stocks_terms!,
       :autosave_stocks_token_details,
       :autosave_stocks_token_details!,
       :can_create_stocks_launch_draft,
       :can_create_stocks_launch_draft?,
       :can_get_my_stocks_launch_draft,
       :can_get_my_stocks_launch_draft?,
       :changeset_to_autosave_stocks_terms,
       :changeset_to_autosave_stocks_token_details,
       :changeset_to_clear_stocks_launch_draft,
       :clear_stocks_launch_draft,
       :clear_stocks_launch_draft!,
       :get_my_stocks_launch_draft_by_id,
       :get_my_stocks_launch_draft_by_id!,
       :get_my_stocks_launch_draft_for_update,
       :get_my_stocks_launch_draft_for_update!,
       :query_to_get_my_stocks_launch_draft_by_id,
       :query_to_get_my_stocks_launch_draft_for_update
     ]},
    {2..4,
     [
       :attach_stocks_launch_draft_image,
       :attach_stocks_launch_draft_image!,
       :can_autosave_stocks_terms,
       :can_autosave_stocks_terms?,
       :can_autosave_stocks_token_details,
       :can_autosave_stocks_token_details?,
       :can_clear_stocks_launch_draft,
       :can_clear_stocks_launch_draft?,
       :can_get_my_stocks_launch_draft_by_id,
       :can_get_my_stocks_launch_draft_by_id?,
       :can_get_my_stocks_launch_draft_for_update,
       :can_get_my_stocks_launch_draft_for_update?,
       :changeset_to_attach_stocks_launch_draft_image,
       :changeset_to_choose_stocks_launch_chain,
       :choose_stocks_launch_chain,
       :choose_stocks_launch_chain!
     ]},
    {3..5,
     [
       :can_attach_stocks_launch_draft_image,
       :can_attach_stocks_launch_draft_image?,
       :can_choose_stocks_launch_chain,
       :can_choose_stocks_launch_chain?,
       :query_to_stocks_launch_draft_naming_listed_launch
     ]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.LaunchDraftImage, [
    {1..3,
     [
       :query_to_stock_launch_draft_image_colors,
       :stock_launch_draft_image_colors,
       :stock_launch_draft_image_colors!
     ]},
    {2..4,
     [
       :can_stock_launch_draft_image_colors,
       :can_stock_launch_draft_image_colors?,
       :get_my_stock_launch_draft_image_by_id,
       :get_my_stock_launch_draft_image_by_id!,
       :get_my_stock_launch_draft_image_for_reuse,
       :get_my_stock_launch_draft_image_for_reuse!,
       :get_public_stock_launch_draft_image,
       :get_public_stock_launch_draft_image!,
       :query_to_get_my_stock_launch_draft_image_by_id,
       :query_to_get_my_stock_launch_draft_image_for_reuse,
       :query_to_get_public_stock_launch_draft_image
     ]},
    {3..5,
     [
       :can_get_my_stock_launch_draft_image_by_id,
       :can_get_my_stock_launch_draft_image_by_id?,
       :can_get_my_stock_launch_draft_image_for_reuse,
       :can_get_my_stock_launch_draft_image_for_reuse?,
       :can_get_public_stock_launch_draft_image,
       :can_get_public_stock_launch_draft_image?
     ]},
    {4..6,
     [
       :changeset_to_create_stock_launch_draft_image,
       :create_stock_launch_draft_image,
       :create_stock_launch_draft_image!
     ]},
    {5..7, [:can_create_stock_launch_draft_image, :can_create_stock_launch_draft_image?]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.LaunchOperation, [
    {1..3,
     [
       :changeset_to_verify_stocks_launch_review,
       :get_stocks_launch_review_by_action_id,
       :get_stocks_launch_review_by_action_id!,
       :lock_stocks_launch_review,
       :lock_stocks_launch_review!,
       :query_to_get_stocks_launch_review_by_action_id,
       :query_to_lock_stocks_launch_review,
       :verify_stocks_launch_review,
       :verify_stocks_launch_review!
     ]},
    {2..4,
     [
       :can_get_stocks_launch_review_by_action_id,
       :can_get_stocks_launch_review_by_action_id?,
       :can_lock_stocks_launch_review,
       :can_lock_stocks_launch_review?,
       :can_verify_stocks_launch_review,
       :can_verify_stocks_launch_review?,
       :list_stocks_launch_reviews_for_signer,
       :list_stocks_launch_reviews_for_signer!,
       :query_to_list_stocks_launch_reviews_for_signer
     ]},
    {3..5,
     [:can_list_stocks_launch_reviews_for_signer, :can_list_stocks_launch_reviews_for_signer?]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.Stock, [
    {0..2,
     [:changeset_to_record_stock_admission, :record_stock_admission, :record_stock_admission!]},
    {1..3,
     [
       :can_record_stock_admission,
       :can_record_stock_admission?,
       :chain_stocks,
       :chain_stocks!,
       :changeset_to_withdraw_stock_admission,
       :launch_currency_stocks,
       :launch_currency_stocks!,
       :query_to_chain_stocks,
       :query_to_launch_currency_stocks,
       :withdraw_stock_admission,
       :withdraw_stock_admission!
     ]},
    {2..4,
     [
       :can_chain_stocks,
       :can_chain_stocks?,
       :can_launch_currency_stocks,
       :can_launch_currency_stocks?,
       :can_withdraw_stock_admission,
       :can_withdraw_stock_admission?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.AdmissionScan, [
    {0..2,
     [
       :advance_stock_admission_scan,
       :advance_stock_admission_scan!,
       :changeset_to_advance_stock_admission_scan
     ]},
    {1..3, [:can_advance_stock_admission_scan, :can_advance_stock_admission_scan?]},
    {3..5, [:query_to_stock_admission_scan, :stock_admission_scan, :stock_admission_scan!]},
    {4..6, [:can_stock_admission_scan, :can_stock_admission_scan?]}
  ])

  delegate_interface(Regents.Autolaunch.Stocks.StockCandidate, [
    {0..2, [:changeset_to_list_stock_candidate, :list_stock_candidate, :list_stock_candidate!]},
    {1..3,
     [
       :can_list_stock_candidate,
       :can_list_stock_candidate?,
       :chain_stock_candidates,
       :chain_stock_candidates!,
       :changeset_to_mark_stock_candidate_tried,
       :changeset_to_unlist_stock_candidate,
       :mark_stock_candidate_tried,
       :mark_stock_candidate_tried!,
       :query_to_chain_stock_candidates,
       :unlist_stock_candidate,
       :unlist_stock_candidate!
     ]},
    {2..4,
     [
       :can_chain_stock_candidates,
       :can_chain_stock_candidates?,
       :can_mark_stock_candidate_tried,
       :can_mark_stock_candidate_tried?,
       :can_unlist_stock_candidate,
       :can_unlist_stock_candidate?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.Token, [
    {0..2,
     [
       :list_listed_tokens,
       :list_listed_tokens!,
       :list_tokens,
       :list_tokens!,
       :query_to_list_listed_tokens,
       :query_to_list_tokens
     ]},
    {1..3,
     [
       :can_list_listed_tokens,
       :can_list_listed_tokens?,
       :can_list_tokens,
       :can_list_tokens?,
       :get_listed_token,
       :get_listed_token!,
       :get_public_token,
       :get_public_token!,
       :get_public_token_by_auction,
       :get_public_token_by_auction!,
       :get_robinhood_token,
       :get_robinhood_token!,
       :get_token_for_projection,
       :get_token_for_projection!,
       :query_to_get_listed_token,
       :query_to_get_public_token,
       :query_to_get_public_token_by_auction,
       :query_to_get_robinhood_token,
       :query_to_get_token_for_projection
     ]},
    {2..4,
     [
       :can_get_listed_token,
       :can_get_listed_token?,
       :can_get_public_token,
       :can_get_public_token?,
       :can_get_public_token_by_auction,
       :can_get_public_token_by_auction?,
       :can_get_robinhood_token,
       :can_get_robinhood_token?,
       :can_get_token_for_projection,
       :can_get_token_for_projection?
     ]},
    {4..6,
     [:changeset_to_set_subject_token_price, :set_subject_token_price, :set_subject_token_price!]},
    {5..7, [:can_set_subject_token_price, :can_set_subject_token_price?]}
  ])

  delegate_interface(Regents.Autolaunch.Bid, [
    {1..3,
     [
       :get_agent_bid_position,
       :get_agent_bid_position!,
       :get_my_bid_position,
       :get_my_bid_position!,
       :list_agent_wallet_bid_positions,
       :list_agent_wallet_bid_positions!,
       :list_wallet_bid_positions,
       :list_wallet_bid_positions!,
       :list_wallet_bids_to_settle,
       :list_wallet_bids_to_settle!,
       :query_to_get_agent_bid_position,
       :query_to_get_my_bid_position,
       :query_to_list_agent_wallet_bid_positions,
       :query_to_list_wallet_bid_positions,
       :query_to_list_wallet_bids_to_settle
     ]},
    {2..4,
     [
       :can_get_agent_bid_position,
       :can_get_agent_bid_position?,
       :can_get_my_bid_position,
       :can_get_my_bid_position?,
       :can_list_agent_wallet_bid_positions,
       :can_list_agent_wallet_bid_positions?,
       :can_list_wallet_bid_positions,
       :can_list_wallet_bid_positions?,
       :can_list_wallet_bids_to_settle,
       :can_list_wallet_bids_to_settle?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.TreasurySecurityReport, [
    {1..3,
     [
       :get_treasury_security_report,
       :get_treasury_security_report!,
       :list_treasury_security_reports,
       :list_treasury_security_reports!,
       :query_to_get_treasury_security_report,
       :query_to_list_treasury_security_reports
     ]},
    {2..4,
     [
       :can_get_treasury_security_report,
       :can_get_treasury_security_report?,
       :can_list_treasury_security_reports,
       :can_list_treasury_security_reports?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.AgentBid, [
    {0..2, [:prepare_bid, :prepare_bid!, :prepare_bid_settlement, :prepare_bid_settlement!]},
    {1..3,
     [
       :can_prepare_bid,
       :can_prepare_bid?,
       :can_prepare_bid_settlement,
       :can_prepare_bid_settlement?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.AgentRobinhoodBid, [
    {0..2,
     [
       :prepare_robinhood_bid,
       :prepare_robinhood_bid!,
       :prepare_robinhood_bid_settlement,
       :prepare_robinhood_bid_settlement!
     ]},
    {1..3,
     [
       :can_prepare_robinhood_bid,
       :can_prepare_robinhood_bid?,
       :can_prepare_robinhood_bid_settlement,
       :can_prepare_robinhood_bid_settlement?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.AgentLaunch, [
    {0..2, [:prepare_launch, :prepare_launch!]},
    {1..3, [:can_prepare_launch, :can_prepare_launch?]}
  ])

  delegate_interface(Regents.Autolaunch.AgentFinish, [
    {0..2, [:prepare_finish, :prepare_finish!]},
    {1..3, [:can_prepare_finish, :can_prepare_finish?]}
  ])

  delegate_interface(Regents.Autolaunch.AgentSwap, [
    {0..2, [:prepare_swap, :prepare_swap!]},
    {1..3, [:can_prepare_swap, :can_prepare_swap?]}
  ])

  delegate_interface(Regents.Autolaunch.AgentPayment, [
    {0..2, [:prepare_payment, :prepare_payment!]},
    {1..3, [:can_prepare_payment, :can_prepare_payment?]}
  ])

  delegate_interface(Regents.Autolaunch.AgentStake, [
    {0..2, [:prepare_stake, :prepare_stake!]},
    {1..3, [:can_prepare_stake, :can_prepare_stake?]}
  ])

  delegate_interface(Regents.Autolaunch.Robinhood.LaunchReview, [
    {0..2,
     [
       :changeset_to_record_robinhood_launch_review,
       :record_robinhood_launch_review,
       :record_robinhood_launch_review!
     ]},
    {1..3,
     [
       :adopt_robinhood_launch_review,
       :adopt_robinhood_launch_review!,
       :can_record_robinhood_launch_review,
       :can_record_robinhood_launch_review?,
       :changeset_to_adopt_robinhood_launch_review
     ]},
    {2..4, [:can_adopt_robinhood_launch_review, :can_adopt_robinhood_launch_review?]},
    {5..7,
     [
       :matching_robinhood_launch_review,
       :matching_robinhood_launch_review!,
       :query_to_matching_robinhood_launch_review
     ]},
    {6..8, [:can_matching_robinhood_launch_review, :can_matching_robinhood_launch_review?]}
  ])

  delegate_interface(Regents.Autolaunch.LaunchDiscovery, [
    {0..2,
     [:changeset_to_record_launch_discovery, :record_launch_discovery, :record_launch_discovery!]},
    {1..3, [:can_record_launch_discovery, :can_record_launch_discovery?]},
    {2..4,
     [
       :query_to_recorded_launch_discoveries,
       :recorded_launch_discoveries,
       :recorded_launch_discoveries!
     ]},
    {3..5, [:can_recorded_launch_discoveries, :can_recorded_launch_discoveries?]}
  ])

  delegate_interface(Regents.Autolaunch.AuctionFinish, [
    {0..2,
     [:changeset_to_record_auction_finish, :record_auction_finish, :record_auction_finish!]},
    {1..3, [:can_record_auction_finish, :can_record_auction_finish?]},
    {2..4,
     [
       :query_to_recorded_auction_finishes,
       :recorded_auction_finishes,
       :recorded_auction_finishes!
     ]},
    {3..5, [:can_recorded_auction_finishes, :can_recorded_auction_finishes?]}
  ])

  delegate_interface(Regents.Autolaunch.AuctionFinish.Transaction, [
    {0..2,
     [
       :changeset_to_record_auction_finish_transaction,
       :record_auction_finish_transaction,
       :record_auction_finish_transaction!
     ]},
    {1..3,
     [
       :can_record_auction_finish_transaction,
       :can_record_auction_finish_transaction?,
       :query_to_unsettled_auction_finish_transaction,
       :unsettled_auction_finish_transaction,
       :unsettled_auction_finish_transaction!
     ]},
    {2..4,
     [
       :can_unsettled_auction_finish_transaction,
       :can_unsettled_auction_finish_transaction?,
       :changeset_to_settle_auction_finish_transaction,
       :highest_auction_finish_nonce,
       :highest_auction_finish_nonce!,
       :query_to_highest_auction_finish_nonce,
       :settle_auction_finish_transaction,
       :settle_auction_finish_transaction!
     ]},
    {3..5,
     [
       :can_highest_auction_finish_nonce,
       :can_highest_auction_finish_nonce?,
       :can_settle_auction_finish_transaction,
       :can_settle_auction_finish_transaction?
     ]}
  ])

  delegate_interface(Regents.Autolaunch.XConnection, [
    {0..2, [:list_my_x_connections, :list_my_x_connections!, :query_to_list_my_x_connections]},
    {1..3, [:can_list_my_x_connections, :can_list_my_x_connections?]}
  ])
end
