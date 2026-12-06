defmodule RegentsWeb.Autolaunch.MarketAnswer do
  @moduledoc false
  alias RegentAgentAccess.RateLimit
  alias RegentChain.Address
  alias Regents.Autolaunch.{AuctionFigures, ReadFailure, Search, TreasurySecurity}
  alias Regents.Autolaunch.Robinhood.Lab
  alias Regents.Autolaunch.Stocks.Directory
  alias Regents.RateLimiter
  alias RegentsWeb.Autolaunch.Components.BidPlaced
  alias RegentsWeb.Autolaunch.{HomeMarket, Paths, Refusal, UsdValue}

  @cache :autolaunch_public_auctions
  @filters ~w(q chain kind x ens github limit after)
  @page_params %{"auctions" => ~w(state sort) ++ @filters, "tokens" => @filters}
  @page_limits %{"auctions" => 50, "tokens" => 100}

  def cache, do: @cache

  def list_limit(key),
    do:
      RateLimit.init(
        policy: "auction-list",
        limit: 6,
        window: 60,
        admit: &RateLimiter.admit/3,
        key: key
      )

  def params(args), do: Map.new(args, fn {k, v} -> {Atom.to_string(k), to_string(v)} end)

  def stocks(params) do
    case Directory.list(params) do
      {:ok, dir} -> {:ok, dir}
      {:error, _} -> invalid_query()
    end
  end

  def stock(symbol) do
    case Directory.show(symbol) do
      {:ok, stock} ->
        {:ok, stock}

      {:error, :stock_not_found} ->
        {:error,
         Refusal.new(
           :not_found,
           "stock_not_found",
           "Unknown stock symbol.",
           "Choose a symbol from GET /api/v1/autolaunch/stocks."
         )}
    end
  end

  def auctions(params) do
    case Cachex.fetch(@cache, params, &auction_page/1) do
      {kept, body} when kept in [:ok, :commit] -> {:ok, body}
      {:ignore, {:error, :invalid_query}} -> invalid_query()
      {:ignore, {:error, error}} -> failed("public auctions read", error)
      {:error, %Cachex.Error{} = raised} -> failed("public auctions read", raised)
      {:error, :no_cache} -> failed("public auctions cache", :no_cache)
    end
  end

  defp auction_page(params) do
    case read_page(params, "auctions") do
      {:ok, page} ->
        {:commit,
         %{
           data: Enum.map(page.records, &public_auction(&1, page.robinhood_unavailable)),
           pagination: page.pagination,
           robinhood_unavailable: page.robinhood_unavailable
         }}

      error ->
        {:ignore, error}
    end
  end

  def auction(%{"id" => id} = params) when map_size(params) == 1 do
    rh_unavail = Regents.Autolaunch.ChainHead.stale?("robinhood")

    case auction_entry(id) do
      {:ok, auction} ->
        {:ok, %{data: public_auction(auction, rh_unavail), robinhood_unavailable: rh_unavail}}

      :not_found ->
        auction_not_found()

      {:error, error} ->
        failed("public auction read", error)
    end
  end

  def auction(_), do: invalid_query()

  defp auction_entry(id) do
    case Ash.Type.UUID.cast_input(id, []) do
      {:ok, _} -> entry(Regents.Autolaunch.get_listed_auction(id, actor: nil))
      :error -> robinhood_entry(Address.normalize(id))
    end
  end

  defp robinhood_entry({:ok, addr}),
    do: entry(Regents.Autolaunch.get_robinhood_auction(addr, actor: nil))

  defp robinhood_entry(:error), do: :not_found
  defp entry({:ok, nil}), do: :not_found
  defp entry({:ok, a}), do: {:ok, a}
  defp entry({:error, e}), do: {:error, e}

  def bid_quote(%{"id" => id, "amount" => amount, "max_price" => max_price} = params)
      when map_size(params) == 3 do
    case Regents.Autolaunch.quote_auction_bid(id, amount, max_price) do
      {:ok, quote} ->
        {:ok, %{data: quote}}

      {:error, :auction_not_found} ->
        auction_not_found()

      {:error, :estimate_not_offered} ->
        {:error,
         Refusal.new(
           :unprocessable_entity,
           "estimate_not_offered",
           "Bid estimates cover Base auctions only. This auction is on Robinhood."
         )}

      {:error, :invalid_amount} ->
        invalid_decimal("invalid_amount", "amount")

      {:error, :invalid_max_price} ->
        invalid_decimal("invalid_max_price", "max_price")

      {:error, reason} when reason in [:database_unavailable, :price_unreadable] ->
        failed("bid quote read", reason)
    end
  end

  def bid_quote(_), do: invalid_query()

  def tokens(params) do
    case read_page(params, "tokens") do
      {:ok, page} ->
        rates = UsdValue.rates()

        {:ok,
         %{
           data: Enum.map(page.records, &public_token(&1, rates)),
           pagination: page.pagination,
           robinhood_unavailable: page.robinhood_unavailable
         }}

      {:error, :invalid_query} ->
        invalid_query()

      {:error, error} ->
        failed("public tokens read", error)
    end
  end

  def token(%{"id" => id} = params) when map_size(params) == 1 do
    case Ash.Type.UUID.cast_input(id, []) do
      {:ok, uuid} when is_binary(uuid) -> listed_token(uuid)
      _ -> invalid_query()
    end
  end

  def token(_), do: invalid_query()

  defp listed_token(uuid) do
    case read_token(uuid) do
      {:ok, nil} ->
        {:error, Refusal.new(:not_found, "not_found", "That token is not publicly listed.")}

      {:ok, {token, history}} ->
        {:ok, %{data: token_detail(token, UsdValue.rates(), history)}}

      {:error, error} ->
        failed("public token read", error)
    end
  end

  def treasury(%{"address" => addr} = params) when map_size(params) == 1 do
    case Regents.Autolaunch.current_treasury_security(addr, actor: nil) do
      {:ok, nil} -> {:error, Refusal.new(:not_found, "not_found", "Treasury report not found.")}
      {:ok, report} -> {:ok, %{data: TreasurySecurity.public_view(report)}}
      :error -> invalid_treasury()
      {:error, error} -> failed("treasury report read", error)
    end
  end

  def treasury(_), do: invalid_treasury()

  def invalid_query,
    do:
      {:error, Refusal.new(:bad_request, "invalid_request", "The query parameters are invalid.")}

  def invalid_treasury,
    do: {:error, Refusal.new(:bad_request, "invalid_request", "The treasury address is invalid.")}

  def invalid_decimal(code, field),
    do:
      {:error,
       Refusal.new(
         :unprocessable_entity,
         code,
         "#{field} must be a plain decimal string greater than zero, such as \"12.5\"."
       )}

  defp auction_not_found, do: {:error, Refusal.new(:not_found, "not_found", "Auction not found.")}

  defp failed(what, error) do
    ReadFailure.log(what, error)

    {:error,
     Refusal.new(:internal_server_error, "internal_error", "The request could not be completed.")}
  end

  defp public_auction(a, rh_unavail) do
    rh? = Lab.chain?(a.chain_id)

    %{
      id: a.id,
      chain: if(rh?, do: "robinhood", else: "base"),
      chain_id: a.chain_id,
      address: a.auction_address,
      url: Paths.auction_url(a),
      title: a.title,
      token_symbol: a.token_symbol,
      summary: a.summary,
      featured: a.featured,
      kind: if(a.kind == :agent, do: "revstake", else: "memestock"),
      state: to_string(a.state),
      opened_at: iso8601(a.opened_at),
      estimated_end_at: iso8601(a.estimated_end_at),
      quote_token: %{
        address: a.quote_token_address,
        symbol: a.quote_token_symbol,
        decimals: a.quote_token_decimals
      },
      clearing_price: AuctionFigures.stated(a.current_clearing_price),
      token_allocation: decimal(AuctionFigures.token_allocation(a)),
      bid_volume: decimal(a.bid_volume),
      bid_volume_usd: decimal(a.bid_volume_usd),
      minimum_raise: decimal(AuctionFigures.minimum(a)),
      currency_raised: decimal(a.currency_raised),
      percent_met: AuctionFigures.percent_met(a),
      minimum_reached: a.minimum_reached,
      record_updated_at: iso8601(a.updated_at),
      unavailable: unavailable(a, rh? and rh_unavail),
      treasury_security: TreasurySecurity.public_view(loaded_report(a))
    }
  end

  defp unavailable(a, rh_unreadable?) do
    raised = if rh_unreadable?, do: "chain_unreadable", else: "not_recorded_yet"

    [
      estimated_end_at: {a.estimated_end_at, "not_recorded_yet"},
      bid_volume: {a.bid_volume, "not_recorded_yet"},
      bid_volume_usd:
        {a.bid_volume_usd, if(a.bid_volume, do: "no_usd_price", else: "not_recorded_yet")},
      currency_raised: {a.currency_raised, raised},
      percent_met: {a.currency_raised, raised}
    ]
    |> Enum.filter(fn {_, {v, _}} -> is_nil(v) end)
    |> Map.new(fn {k, {_, r}} -> {k, r} end)
  end

  defp public_token(t, rates) do
    rate = UsdValue.auction_rate(rates, t.auction)
    a = t.auction

    %{
      id: t.id,
      chain: if(Lab.chain?(a.chain_id), do: "robinhood", else: "base"),
      chain_id: a.chain_id,
      address: a.token_address,
      url: Paths.token_url(a),
      auction_id: t.auction_id,
      subject_id: t.subject_id,
      name: t.name,
      symbol: t.symbol,
      summary: t.summary,
      graduated_at: DateTime.to_iso8601(t.graduated_at),
      top_rank: t.top_rank,
      quote_token: %{
        address: a.quote_token_address,
        symbol: a.quote_token_symbol,
        decimals: a.quote_token_decimals
      },
      price_quote: AuctionFigures.stated(t.price_quote),
      price_usd: usd(t.price_quote, rate),
      price_updated_at: t.price_updated_at,
      market_cap: AuctionFigures.stated(t.market_cap),
      market_cap_usd: usd(t.market_cap, rate),
      bid_volume: decimal(a.bid_volume),
      bid_volume_usd: decimal(a.bid_volume_usd),
      treasury_security: TreasurySecurity.public_view(loaded_report(t))
    }
  end

  defp usd(nil, _), do: nil
  defp usd(_, nil), do: nil
  defp usd(p, rate) when is_binary(p), do: usd(Decimal.new(p, max_digits: :infinity), rate)
  defp usd(amount, rate), do: AuctionFigures.stated(Decimal.mult(amount, rate))

  defp read_token(uuid) do
    with {:ok, %{} = token} <-
           Regents.Autolaunch.get_listed_token(uuid, actor: nil, load: [:market_cap]),
         {:ok, history} <- revenue_history(token),
         do: {:ok, {token, history}}
  end

  defp token_detail(t, rates, history) do
    Map.merge(public_token(t, rates), %{
      auction_url: Paths.auction_url(t.auction),
      token_supply: decimal(t.auction.token_supply),
      revenue_history: history
    })
  end

  defp revenue_history(%{auction: %{kind: :agent}} = token) do
    with {:ok, rows} <- Regents.Autolaunch.token_revenue(token.id, actor: nil) do
      {:ok,
       Enum.map(rows, fn r ->
         %{
           amount: decimal(r.amount),
           asset: r.asset_symbol,
           staker_share: decimal(r.staker_share),
           recorded_at: DateTime.to_iso8601(r.occurred_at),
           transaction_hash: r.transaction_hash,
           transaction_url: BidPlaced.transaction_url(:base, r.transaction_hash)
         }
       end)}
    end
  end

  defp revenue_history(_), do: {:ok, nil}
  defp decimal(nil), do: nil
  defp decimal(%Decimal{} = v), do: Decimal.to_string(v, :normal)
  defp iso8601(nil), do: nil
  defp iso8601(v), do: DateTime.to_iso8601(v)
  defp loaded_report(%{treasury_security_report: %Ash.NotLoaded{}}), do: nil
  defp loaded_report(%{treasury_security_report: r}), do: r
  defp loaded_report(_), do: nil

  defp read_page(params, view) do
    with {:ok, options, limit} <- page_options(params, view),
         {:ok, page} <- HomeMarket.read_records(options, params["after"], limit) do
      {:ok,
       %{
         records: page.records,
         robinhood_unavailable: Regents.Autolaunch.ChainHead.stale?("robinhood"),
         pagination: %{has_more: page.has_more, next_cursor: page.next_cursor}
       }}
    else
      {:error, %Ash.Error.Invalid{}} -> {:error, :invalid_query}
      error -> error
    end
  end

  defp page_options(params, view) do
    with true <-
           Enum.all?(params, fn {k, v} -> k in @page_params[view] and is_binary(v) end),
         {:ok, x} <- page_flag(params["x"]),
         {:ok, ens} <- page_flag(params["ens"]),
         {:ok, github} <- page_flag(params["github"]),
         {:ok, limit} <- page_limit(params["limit"], @page_limits[view]) do
      {:ok,
       %{
         view: view,
         q: Search.normalize(params["q"]),
         state: Map.get(params, "state", "all"),
         sort: Map.get(params, "sort", "newest"),
         chain: Map.get(params, "chain", "all"),
         kind: Map.get(params, "kind", "all"),
         x: x,
         ens: ens,
         github: github
       }, limit}
    else
      _ -> {:error, :invalid_query}
    end
  end

  defp page_flag(v) when v in [nil, "false"], do: {:ok, false}
  defp page_flag("true"), do: {:ok, true}
  defp page_flag(_), do: :error
  defp page_limit(nil, max), do: {:ok, max}

  defp page_limit(v, max) do
    case Integer.parse(v) do
      {n, ""} -> {:ok, n |> max(1) |> min(max)}
      _ -> :error
    end
  end
end
