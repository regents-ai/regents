defmodule Regents.Autolaunch do
  @moduledoc false
  use Boundary,
    top_level?: true,
    deps: [Regents, Regents.Chain, Regents.Stake],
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
      BidSlippage,
      Chain.Abi,
      Chain.Calls,
      Chain.Client,
      Chain.Lifecycle,
      Chain.Multicall,
      Chain.Rpc,
      ChainHead,
      CoveredCalls,
      CoveredCalls.Answer,
      CoveredCalls.Book,
      CoveredCalls.Chain,
      CoveredCalls.Deployment,
      CoveredCalls.Market,
      CoveredCalls.Positions,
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
      Exposure.Ledger,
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
      LaunchedDrafts,
      Listings,
      MarketIntelligence,
      MarketIntelligence.Refresher,
      MemestockLanes,
      Opportunities,
      Pool,
      Prelaunch,
      PriceFeedHistory,
      PublicIdentity,
      ReadFailedError,
      ReadFailure,
      RegentFacts,
      Robinhood.Discovery,
      Robinhood.Lab,
      Robinhood.Launchpad,
      Robinhood.Pool,
      Robinhood.Positions,
      Robinhood.StockBidActions,
      Robinhood.StockBidSettlementActions,
      Robinhood.StocksLaunchActions,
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
      Trade.Answer,
      Trade.Catalog,
      Trade.Quote,
      Trade.Spreads,
      Trade.Steps,
      Trade.Strategy,
      TreasurySecurity,
      UnavailableError,
      UsdRates,
      WalletHistory,
      XOAuth
    ]

  use Ash.Domain, otp_app: :regents, extensions: [AshAi]

  @tool_opts [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]
  @bulk_atomic [bulk_options: [strategy: :atomic, return_errors?: true]]
  @payment_link_resource Module.concat(__MODULE__, "PaymentLink")
  @launch_draft_image_resource Module.concat(__MODULE__, "LaunchDraftImage")
  @launch_operation Module.concat(__MODULE__, "LaunchOperation")

  alias __MODULE__, as: AL
  alias Regents.Autolaunch.{Lab, Robinhood, Stocks}

  tools do
    tool :prepare_swap, AL.AgentSwap, :prepare do
      title("Prepare a Base swap")

      description "Review one exact-input buy or sell of a listed token on Base mainnet and return unsigned wallet steps. Only the person's verified linked wallet signs and sends each step."

      annotations(@tool_opts)
    end

    tool :prepare_payment, AL.AgentPayment, :prepare do
      title("Prepare a Base revenue payment")

      description "Review one payment or sweep into a listed Revstake token's revenue split on Base mainnet and return unsigned wallet steps. Only the person's verified linked wallet signs and sends each step."

      annotations(@tool_opts)
    end
  end

  resources do
    resource AL.BidActivity do
      define :auction_bids, action: :for_auction, args: [:auction_id]
      define :auction_bid, action: :for_bid, args: [:auction_id, :bid_id], not_found_error?: false
      define :recent_bid_activity, action: :recent
    end

    resource AL.BidSettlement do
      define :bid_settlements, action: :for_bid, args: [:auction_id, :bid_id]
    end

    resource AL.TokenTrade do
      define :token_trades, action: :for_token, args: [:token_id]
      define :recent_token_trades, action: :recent
    end

    resource AL.TokenRevenue do
      define :token_revenue, action: :for_token, args: [:token_id]
    end

    resource AL.TokenStake

    resource AL.ShareVideoRequest do
      define :request_share_video, action: :request
      define :latest_share_video_request, action: :latest, args: [:key], not_found_error?: false

      define :own_share_video_requests,
        action: :own,
        args: ~w(human_account_id auction_id kind wallet)a

      define :own_market_share_video_requests,
        action: :own_market,
        args: ~w(human_account_id subject kind wallet)a

      define :share_video_mp4, action: :video, args: [:id]
      define :share_video_room, action: :room, args: [:bytes]
      define :hand_over_share_video, action: :hand_over
    end

    resource AL.AuctionReading do
      define :get_auction_reading, action: :read, get_by: [:auction_id], not_found_error?: false
      define :record_auction_reading, action: :record
      define :refresh_auction_reading, action: :refresh
      define :degrade_auction_reading, action: :degrade
    end

    resource AL.AuctionPricePoint do
      define :auction_price_points, action: :for_auction, args: [:auction_id]

      define :latest_price_point_before,
        action: :latest_before,
        args: ~w(auction_id block_number)a,
        not_found_error?: false
    end

    resource AL.LaunchDraft do
      define :create_launch_draft, action: :create_for_owner
      define :list_my_launch_drafts, action: :mine
      define :get_my_account_launch_draft, action: :mine_account_owned, not_found_error?: false
      define :get_my_launch_draft, action: :mine_by_id, args: [:id], not_found_error?: false

      define :get_my_launch_draft_for_update,
        action: :mine_by_id_for_update,
        args: [:id],
        not_found_error?: false

      define :autosave_launch_token_details, action: :autosave_token_details
      define :autosave_launch_treasury, action: :autosave_treasury
      define :confirm_launch_agent_treasury, action: :confirm_agent_treasury, args: [:treasury]
      define :attach_launch_draft_image, action: :attach_image, args: [:launch_draft_image_id]

      define :launch_draft_naming_listed_launch,
        action: :naming_listed_launch,
        args: ~w(human_account_id name symbol)a,
        functions: [:subject]

      define :clear_launch_draft, action: :clear, default_options: @bulk_atomic
    end

    resource @launch_draft_image_resource do
      define :create_launch_draft_image,
        action: :store_for_owner,
        args: ~w(bytes content_type original_filename launch_draft_id)a

      define :get_my_launch_draft_image_for_reuse,
        action: :mine_for_reuse,
        args: ~w(launch_draft_id digest)a,
        not_found_error?: false

      define :get_my_launch_draft_image_by_id,
        action: :mine_by_id,
        args: ~w(launch_draft_id id)a,
        not_found_error?: false

      define :get_public_launch_draft_image,
        action: :public_by_id_and_digest,
        args: ~w(id digest)a,
        not_found_error?: false

      define :launch_draft_image_colors, action: :public_colors, args: [:ids]
    end

    resource AL.Auction do
      define :auction_counts, action: :counts
      define :list_my_auctions, action: :by_creator
      define :sitemap_auctions, action: :sitemap
      define :get_public_auction, action: :public_by_id, args: [:id], not_found_error?: false
      define :get_listed_auction, action: :listed_by_id, args: [:id], not_found_error?: false

      define :get_robinhood_auction,
        action: :robinhood_by_address,
        args: [:auction_address],
        not_found_error?: false

      define :get_held_robinhood_auction,
        action: :robinhood_held_by_address,
        args: [:auction_address],
        not_found_error?: false

      define :list_auctions_by_path, action: :by_path, args: [:symbol, :tail]
      define :list_path_peers, action: :path_peers, args: [:symbols]
      define :record_launch_auction, action: :record_launch

      define :get_auction_by_chain_address,
        action: :by_chain_address,
        args: ~w(chain_id auction_address)a,
        not_found_error?: false

      define :get_lab_market_auction_for_update,
        action: :lab_by_id_for_update,
        args: [:id],
        not_found_error?: false

      define :refresh_lab_market_auction,
        action: :refresh_lab_market,
        args: ~w(state current_clearing_price)a

      define :bid_position, action: :bid_position, args: [:auction_id, :expected_signer]
    end

    resource @launch_operation do
      define :get_launch_review_by_action_id,
        action: :by_action_id,
        args: [:action_id],
        not_found_error?: false

      define :list_launch_reviews_for_signer,
        action: :for_signer_on_chain,
        args: [:signer, :chain_id]

      define :lock_launch_review, action: :by_id_for_update, args: [:id], not_found_error?: false
      define :verify_launch_review, action: :verify
    end

    resource Stocks.LaunchDraft do
      define :create_stocks_launch_draft, action: :create_for_owner
      define :get_my_stocks_launch_draft, action: :mine_account_owned, not_found_error?: false

      define :get_my_stocks_launch_draft_by_id,
        action: :mine_by_id,
        args: [:id],
        not_found_error?: false

      define :get_my_stocks_launch_draft_for_update,
        action: :mine_by_id_for_update,
        args: [:id],
        not_found_error?: false

      define :autosave_stocks_token_details, action: :autosave_token_details
      define :choose_stocks_launch_chain, action: :choose_chain, args: [:chain]
      define :autosave_stocks_terms, action: :autosave_terms

      define :attach_stocks_launch_draft_image,
        action: :attach_image,
        args: [:stock_launch_draft_image_id]

      define :stocks_launch_draft_naming_listed_launch,
        action: :naming_listed_launch,
        args: ~w(human_account_id name symbol)a,
        functions: [:subject]

      define :clear_stocks_launch_draft, action: :clear, default_options: @bulk_atomic
    end

    resource Stocks.LaunchDraftImage do
      define :create_stock_launch_draft_image,
        action: :store_for_owner,
        args: ~w(bytes content_type original_filename stock_launch_draft_id)a

      define :get_my_stock_launch_draft_image,
        action: :mine,
        args: [:stock_launch_draft_id],
        not_found_error?: false

      define :get_my_stock_launch_draft_image_for_reuse,
        action: :mine_for_reuse,
        args: ~w(stock_launch_draft_id digest)a,
        not_found_error?: false

      define :get_my_stock_launch_draft_image_by_id,
        action: :mine_by_id,
        args: ~w(stock_launch_draft_id id)a,
        not_found_error?: false

      define :get_public_stock_launch_draft_image,
        action: :public_by_id_and_digest,
        args: ~w(id digest)a,
        not_found_error?: false

      define :stock_launch_draft_image_colors, action: :public_colors, args: [:ids]
    end

    resource Stocks.LaunchOperation do
      define :get_stocks_launch_review_by_action_id,
        action: :by_action_id,
        args: [:action_id],
        not_found_error?: false

      define :list_stocks_launch_reviews_for_signer,
        action: :for_signer_on_chain,
        args: [:signer, :chain_id]

      define :lock_stocks_launch_review,
        action: :by_id_for_update,
        args: [:id],
        not_found_error?: false

      define :verify_stocks_launch_review, action: :verify
    end

    resource Stocks.Stock do
      define :chain_stocks, action: :on_chain, args: [:chain_id]
      define :launch_currency_stocks, action: :launch_currencies, args: [:chain_id]
      define :record_stock_admission, action: :record_admission
      define :withdraw_stock_admission, action: :withdraw_admission
    end

    resource Stocks.AdmissionScan do
      define :stock_admission_scan,
        action: :of_launchpad,
        args: ~w(chain_id launchpad run_id)a,
        not_found_error?: false

      define :advance_stock_admission_scan, action: :advance
    end

    resource Stocks.StockCandidate do
      define :chain_stock_candidates, action: :on_chain, args: [:chain_id]
      define :list_stock_candidate, action: :list
      define :unlist_stock_candidate, action: :unlist
      define :mark_stock_candidate_tried, action: :mark_tried
    end

    resource AL.Token do
      define :list_tokens, action: :list_public
      define :list_listed_tokens, action: :listed
      define :get_public_token, action: :public_by_id, args: [:id], not_found_error?: false
      define :get_listed_token, action: :listed_by_id, args: [:id], not_found_error?: false

      define :get_robinhood_token,
        action: :robinhood_by_address,
        args: [:token_address],
        not_found_error?: false

      define :get_public_token_by_auction,
        action: :public_by_auction,
        args: [:auction_id],
        not_found_error?: false

      define :get_token_for_projection,
        action: :projection_by_auction,
        args: [:auction_id],
        not_found_error?: false

      define :set_subject_token_price,
        action: :set_price_snapshot,
        args: ~w(price_quote price_source price_updated_at)a
    end

    resource AL.Subject
    resource @payment_link_resource
    resource AL.LaunchJob

    resource AL.Bid do
      define :list_wallet_bid_positions, action: :mine_by_wallets, args: [:wallet_addresses]

      define :list_agent_wallet_bid_positions,
        action: :agent_mine_by_wallet,
        args: [:wallet_address]

      define :list_wallet_bids_to_settle, action: :to_settle_by_wallets, args: [:wallet_addresses]
      define :get_my_bid_position, action: :owned_by_bid_id, args: [:bid_id]

      define :get_agent_bid_position,
        action: :agent_by_bid_id,
        args: [:bid_id],
        not_found_error?: false
    end

    resource AL.TreasurySecurityReport do
      define :list_treasury_security_reports, action: :for_address, args: [:address]
      define :get_treasury_security_report, action: :by_id, args: [:id], not_found_error?: false
    end

    resource AL.AgentBid do
      define :prepare_bid, action: :prepare
      define :prepare_bid_settlement, action: :settle
    end

    resource AL.AgentRobinhoodBid do
      define :prepare_robinhood_bid, action: :prepare
      define :prepare_robinhood_bid_settlement, action: :settle
    end

    resource(AL.AgentLaunch, do: define(:prepare_launch, action: :prepare))
    resource(AL.AgentFinish, do: define(:prepare_finish, action: :prepare))
    resource(AL.AgentSwap, do: define(:prepare_swap, action: :prepare))
    resource(AL.AgentPayment, do: define(:prepare_payment, action: :prepare))
    resource(AL.AgentStake, do: define(:prepare_stake, action: :prepare))

    resource Robinhood.LaunchReview do
      define :record_robinhood_launch_review, action: :record

      define :matching_robinhood_launch_review,
        action: :matching,
        args: ~w(chain_id signer name symbol stock)a,
        not_found_error?: false

      define :adopt_robinhood_launch_review, action: :adopt
    end

    resource AL.LaunchDiscovery do
      define :record_launch_discovery, action: :record
      define :recorded_launch_discoveries, action: :recorded, args: [:chain_id, :contract]
    end

    resource AL.AuctionFinish do
      define :record_auction_finish, action: :record
      define :recorded_auction_finishes, action: :recorded, args: [:chain_id, :contract]
    end

    resource AL.AuctionFinish.Transaction do
      define :record_auction_finish_transaction, action: :record

      define :unsettled_auction_finish_transaction,
        action: :unsettled,
        args: [:auction_finish_id],
        not_found_error?: false

      define :highest_auction_finish_nonce,
        action: :highest_nonce,
        args: [:chain_id, :signer],
        not_found_error?: false

      define :settle_auction_finish_transaction, action: :settle, args: [:outcome]
    end

    resource AL.XConnection do
      define :begin_x_connection_attempt, action: :begin_attempt
      define :record_x_connection_intent, action: :record_intent
      define :list_my_x_connections, action: :mine
      define :get_my_x_connection, action: :mine_by_role, args: [:role], not_found_error?: false

      define :get_my_x_connection_for_update,
        action: :mine_by_role_for_update,
        args: [:role],
        not_found_error?: false

      define :list_public_x_connections, action: :public_for_humans, args: [:human_account_ids]
      define :replace_x_connection_attempt, action: :replace_attempt
      define :complete_x_connection_attempt, action: :complete_attempt
      define :clear_x_connection_attempt, action: :clear_attempt

      define :cancel_x_connection_attempt,
        action: :cancel_attempt,
        args: ~w(intent_sequence intent_generation)a

      define :disconnect_x_connection,
        action: :disconnect,
        args: ~w(intent_sequence intent_generation)a
    end
  end

  def count_my_auctions!(opts),
    do:
      AL.Auction
      |> Ash.Query.for_read(:by_creator, %{}, opts)
      |> Ash.Query.unset([:limit, :sort])
      |> Ash.count!()

  def sketch_launch_draft(%AL.LaunchDraft{} = d, act, vals)
      when act in [:autosave_token_details, :autosave_treasury],
      do: sketch_draft(d, act, vals)

  def sketch_stocks_launch_draft(%Stocks.LaunchDraft{} = d, act, vals)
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
end
