defmodule Regents.Autolaunch.Robinhood.Launchpad do
  @moduledoc false
  require Logger

  alias Regents.Autolaunch.Auction.MarketState
  alias Regents.Autolaunch.{AuctionFigures, LabAbi}
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Rpc}
  alias Regents.Autolaunch.Robinhood.{BlockClock, Lab}
  alias Regents.Autolaunch.Stocks.Assets

  @transient [:chain_unavailable, :invalid_block_header, :wrong_chain]

  def head do
    with {:ok, cfg} <- Lab.current(),
         opts = Lab.rpc_opts(cfg),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, clock} <- BlockClock.read(block, opts),
         do: {:ok, %{config: cfg, opts: opts, chain_id: cfg.chain_id, block: block, clock: clock}}
  end

  def next_launch_id(h), do: launchpad_uint(h, current(h), "nextLaunchId()", [])
  def launch(h, id), do: read_launch(h, current(h), id)
  def terms(h, auction, price), do: AuctionFigures.read_terms(auction, price, h.block, h.opts)

  def auctions(h) do
    Enum.reduce_while(Lab.versions(h.config), {:ok, []}, fn ver, {:ok, acc} ->
      case launchpad_auctions(h, ver) do
        {:ok, list} -> {:cont, {:ok, acc ++ list}}
        err -> {:halt, err}
      end
    end)
  end

  def market(h, %{auction_address: addr, contracts_version: ver}) do
    with {:ok, c} <- Lab.contracts(h.config, ver),
         {:ok, id} <- launchpad_uint(h, c, "launchIdOfAuction(address)", [addr]),
         {:ok, rec} <- launch_record(h, c, id),
         {:ok, min_r} <- Rpc.call_bool(addr, auction_call(h, "isGraduated()"), h.block, h.opts),
         {:ok, clr} <- Rpc.call_uint(addr, auction_call(h, "clearingPrice()"), h.block, h.opts),
         {:ok, raised} <-
           Rpc.call_uint(addr, auction_call(h, "currencyRaised()"), h.block, h.opts) do
      {:ok,
       %{
         launch_id: id,
         lifecycle: rec.lifecycle,
         start_block: rec.start_block,
         end_block: rec.end_block,
         minimum_reached: min_r,
         clearing_price_q96: clr,
         currency_raised: raised,
         pool:
           if LabAbi.graduated?(rec.lifecycle) do
             %{
               pool_id: "0x" <> DefiCodec.hex_pad(rec.pool_id, 64),
               token: DefiCodec.word_address(rec.new_token),
               stock: DefiCodec.word_address(rec.currency),
               splitter: DefiCodec.word_address(rec.splitter),
               lp_token_id: rec.lp_token_id,
               locker: c.locker
             }
           end
       }}
    end
  end

  def price_quote(h, pool, stock_dec) do
    Regents.Autolaunch.Pool.pool_price_quote(
      %{
        pool_manager: Lab.address!(h.config, :pool_manager),
        pool_id: pool.pool_id,
        token: pool.token,
        currency: pool.stock,
        currency_decimals: stock_dec
      },
      h.block,
      h.opts
    )
  end

  defp launchpad_auctions(h, ver) do
    with {:ok, c} <- Lab.contracts(h.config, ver),
         {:ok, next_id} <- launchpad_uint(h, c, "nextLaunchId()", []),
         do: reduce_auctions(h, c, next_id)
  end

  defp reduce_auctions(h, c, next_id) do
    Enum.reduce_while(1..(next_id - 1)//1, {:ok, []}, fn id, {:ok, acc} ->
      case auction(h, c, id) do
        {:ok, a} ->
          {:cont, {:ok, [a | acc]}}

        {:error, reason} when reason in @transient ->
          {:halt, {:error, reason}}

        {:error, reason} ->
          Logger.warning("Skipping unreadable Robinhood launch #{id}: #{inspect(reason)}")
          {:cont, {:ok, acc}}
      end
    end)
  end

  defp auction(h, c, id) do
    with {:ok, l} <- read_launch(h, c, id),
         {:ok, clr} <-
           Rpc.call_uint(l.auction, auction_call(h, "clearingPrice()"), h.block, h.opts) do
      {:ok,
       Map.merge(l, %{
         state: MarketState.observed(l.lifecycle, h.clock, l.start_block, l.end_block),
         clearing_price_q96: clr
       })}
    end
  end

  defp read_launch(h, c, id) do
    with {:ok, rec} <- launch_record(h, c, id),
         {:ok, launcher} <- Abi.word_address(rec.launcher),
         {:ok, token} <- Abi.word_address(rec.new_token),
         {:ok, stock_addr} <- Abi.word_address(rec.currency),
         {:ok, auction} <- Abi.word_address(rec.auction),
         {:ok, stock} <- Assets.fetch(h.chain_id, stock_addr),
         {:ok, name} <- token_string(h, token, "name()"),
         {:ok, sym} <- token_string(h, token, "symbol()"),
         {:ok, meta} <- metadata(h, token) do
      {:ok,
       %{
         launch_id: id,
         launcher: launcher,
         token: token,
         auction: auction,
         launchpad: c.launchpad,
         contracts_version: c.version,
         stock: stock,
         name: name,
         symbol: sym,
         description: clean_meta_string(meta["description"]),
         website: clean_meta_string(meta["website"]),
         image: clean_meta_string(meta["image"]),
         start_block: rec.start_block,
         end_block: rec.end_block,
         lifecycle: rec.lifecycle
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, r} -> {:error, r}
    end
  end

  defp metadata(h, token) do
    case token_string(h, token, "tokenURI()") do
      {:ok, "data:application/json;base64," <> enc} ->
        case decode_metadata_json(enc) do
          {:ok, %{} = meta} -> {:ok, meta}
          _ -> {:ok, %{}}
        end

      {:ok, _other} ->
        {:ok, %{}}

      {:error, r} when r in @transient ->
        {:error, r}

      {:error, _malformed} ->
        {:ok, %{}}
    end
  end

  defp decode_metadata_json(enc) do
    with {:ok, json} <- Base.decode64(enc),
         {:ok, %{} = meta} <- json |> String.replace_invalid("") |> Jason.decode() do
      {:ok, meta}
    end
  end

  defp token_string(h, tok, sig) do
    case Rpc.call_bytes(tok, LabAbi.selector(sig), h.block, h.opts) do
      {:ok, bytes} -> {:ok, String.replace_invalid(bytes, "")}
      {:error, _} = err -> err
    end
  end

  defp clean_meta_string(v) when is_binary(v), do: String.replace_invalid(v, "")
  defp clean_meta_string(_), do: nil
  defp auction_call(h, sig), do: LabAbi.encode(Lab.abi!(h.config, :auction), sig, [])

  defp current(h) do
    {:ok, c} = Lab.contracts(h.config, :v2)
    c
  end

  defp launch_record(h, c, id) do
    with {:ok, w} <-
           Rpc.call_words(
             c.launchpad,
             LabAbi.encode(c.abis["launchpad"], "launches(uint256)", [id]),
             h.block,
             c.record_words,
             h.opts
           ),
         do: {:ok, LabAbi.record(c, w)}
  end

  defp launchpad_uint(h, c, sig, args),
    do: Rpc.call_uint(c.launchpad, LabAbi.encode(c.abis["launchpad"], sig, args), h.block, h.opts)
end
