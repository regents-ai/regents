defmodule Regents.Autolaunch.Stocks.StockCandidate.ReadMarket do
  @moduledoc false

  use Ash.Resource.Change

  require Logger

  alias Ash.Error.Unknown.UnknownError
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Multicall, Rpc}
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Stocks.GeckoTerminal

  @minimum_usd 10_000
  @feed_max_age_seconds 7 * 24 * 60 * 60
  @negative Integer.pow(2, 255)
  @chains %{8453 => :base, 4663 => :robinhood}
  @coinbase_stock_admin "38467be00970af18076fd08f6b4cf38ba91572b1"
  @beacon_slot "0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50"
  @robinhood_beacon "e10b6f6b275de231345c20d14ab812db62151b00"
  @unfound %{token: nil, pool: nil, venue: nil, liquidity_usd: nil}
  @actor %Regents.Account.Actors.System{}

  @impl true
  def change(changeset, _opts, _context) do
    Ash.Changeset.before_action(changeset, fn cs ->
      if Regents.ProductActivity.active?(:autolaunch), do: read_candidate(cs), else: cs
    end)
  end

  def issuer_token?(:base, token, sym, head, opts) do
    if token =~ ~r/\A0xb20{20}[0-9a-f]{18}\z/ do
      with {:ok, true} <- coinbase_stock_admin?(token, head, opts),
           do: named?(token, sym, head, opts)
    else
      {:ok, false}
    end
  end

  def issuer_token?(:robinhood, token, sym, head, opts) do
    with {:ok, true} <- behind_robinhood_beacon?(token, head, opts),
         do: named?(token, sym, head, opts)
  end

  defp read_candidate(cs) do
    with {:ok, _} <- Regents.Autolaunch.mark_stock_candidate_tried(cs.data, actor: @actor),
         {:ok, facts} <- reading(cs.data) do
      now = DateTime.utc_now()
      Ash.Changeset.force_change_attributes(cs, Map.merge(facts, %{read_at: now, tried_at: now}))
    else
      {:error, {:gecko_terminal, r}} ->
        Logger.warning(
          "stock candidate #{cs.data.ticker} not read: GeckoTerminal answered #{inspect(r)}"
        )

        cs

      {:error, :chain_unavailable} ->
        Logger.warning("stock candidate #{cs.data.ticker} not read: a chain read failed")
        cs

      {:error, r} ->
        Ash.Changeset.add_error(
          cs,
          UnknownError.exception(error: "stock candidate read failed: #{inspect(r)}")
        )
    end
  end

  defp reading(c) do
    with {:ok, pad} <- pad(c.chain_id),
         opts = Keyword.put(pad.opts, :log_scope, "stock candidates"),
         {:ok, pools} <- dollar_pools(c),
         {:ok, head} <- Rpc.latest_block(opts),
         {:ok, true} <- feed_answers?(c.feed, head, opts),
         {:ok, pool} <- issuers_pool(pools, c, head, opts) do
      {:ok, found(pool)}
    else
      {:ok, false} -> {:ok, Map.put(@unfound, :status, :feed_silent)}
      {:error, r} -> {:error, r}
    end
  end

  defp pad(cid) do
    case Enum.find(
           Launchpads.configured(),
           &(&1.launchpad in [:base_memestock, :robinhood_memestock] and &1.chain_id == cid)
         ) do
      nil -> {:error, :chain_not_configured}
      p -> {:ok, p}
    end
  end

  defp feed_answers?(feed, head, opts) do
    with {:ok, [_, ans, _, upd, _]} <-
           Rpc.call_words(feed, LabAbi.selector("latestRoundData()"), head, 5, opts) do
      {:ok, ans > 0 and ans < @negative and head.timestamp - upd <= @feed_max_age_seconds}
    end
  end

  defp dollar_pools(c) do
    {net, dollar} = GeckoTerminal.network(c.chain_id)
    q = URI.encode_www_form(symbol(c))

    case GeckoTerminal.get_once("/search/pools?query=#{q}&network=#{net}&page=1") do
      {:ok, %{"data" => pools}} when is_list(pools) ->
        {:ok,
         pools
         |> Enum.flat_map(&dollar_pool(&1, net, dollar))
         |> Enum.sort_by(& &1.liquidity_usd, {:desc, Decimal})}

      {:ok, _} ->
        {:error, :unexpected_answer}

      {:error, r} ->
        {:error, {:gecko_terminal, r}}
    end
  end

  defp dollar_pool(%{"attributes" => attrs} = pool, net, dollar) do
    with [_, _] = pair <- GeckoTerminal.pair(pool),
         [tok] <- pair -- ["#{net}_#{dollar}"],
         [^net, addr] <- String.split(tok, "_", parts: 2),
         true <- addr =~ ~r/\A0x[0-9a-f]{40}\z/,
         %{"address" => pa, "reserve_in_usd" => u} when is_binary(pa) and is_binary(u) <- attrs,
         true <- u =~ ~r/\A[0-9]{1,12}(\.[0-9]{1,18})?\z/ do
      venue =
        case get_in(pool, ["relationships", "dex", "data", "id"]) do
          v when is_binary(v) -> v
          _ -> nil
        end

      [
        %{
          token: addr,
          pool: pa,
          venue: venue,
          liquidity_usd: u |> Decimal.new() |> Decimal.round(2)
        }
      ]
    else
      _ -> []
    end
  end

  defp dollar_pool(_, _, _), do: []

  defp issuers_pool(pools, c, head, opts) do
    chain = Map.fetch!(@chains, c.chain_id)
    sym = symbol(c)

    pools
    |> Enum.uniq_by(& &1.token)
    |> Enum.reduce_while({:ok, nil}, fn pool, {:ok, nil} ->
      case issuer_token?(chain, pool.token, sym, head, opts) do
        {:ok, true} -> {:halt, {:ok, pool}}
        {:ok, false} -> {:cont, {:ok, nil}}
        {:error, r} -> {:halt, {:error, r}}
      end
    end)
  end

  defp coinbase_stock_admin?(tok, head, opts) do
    call =
      LabAbi.selector("hasRole(bytes32,address)") <>
        String.duplicate("0", 88) <> @coinbase_stock_admin

    case Multicall.read([{tok, call}], head, opts) do
      {:ok, [<<1::256>>]} -> {:ok, true}
      {:ok, [_]} -> {:ok, false}
      {:error, r} -> {:error, r}
    end
  end

  defp behind_robinhood_beacon?(tok, head, opts) do
    case Rpc.request(
           "eth_getStorageAt",
           [tok, @beacon_slot, %{blockHash: head.hash, requireCanonical: true}],
           opts
         ) do
      {:ok, "0x" <> w} when byte_size(w) == 64 ->
        {:ok, String.downcase(binary_part(w, 24, 40)) == @robinhood_beacon}

      {:ok, _} ->
        {:error, :invalid_chain_response}

      {:error, r} ->
        {:error, r}
    end
  end

  defp named?(tok, sym, head, opts) do
    with {:ok, name} <- Rpc.call_string(tok, LabAbi.selector("symbol()"), head, opts),
         do: {:ok, name == sym}
  end

  defp symbol(%{chain_id: cid, ticker: t}),
    do: if(Map.fetch!(@chains, cid) == :base, do: t <> "c", else: t)

  defp found(nil), do: Map.put(@unfound, :status, :no_dollar_pool)

  defp found(p),
    do:
      Map.put(
        p,
        :status,
        if(Decimal.gt?(p.liquidity_usd, @minimum_usd), do: :qualifies, else: :thin_pool)
      )
end
