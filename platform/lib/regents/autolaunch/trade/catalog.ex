defmodule Regents.Autolaunch.Trade.StockPool do
  @moduledoc false
  alias RegentChain.Address

  @usdc "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  @usdc_bytes elem(Address.decode(@usdc), 1)
  @clone_prefix "3d602d80600a3d3981f3363d3d373d3d3d363d73"
  @clone_suffix "5af43d82803e903d91602b57fd5bf3"
  @meta_factory "0x9cb220581b91b0c83223012fe69688b92ad07a76"
  @meta_factory_bytes elem(Address.decode(@meta_factory), 1)
  @meta_init_hash (@clone_prefix <> "1642634c8cb1c9f1b84c9a1a08534f8c3f4e89f8" <> @clone_suffix)
                  |> Base.decode16!(case: :lower)
                  |> ExKeccak.hash_256()
  @v3_factory "0xf8f2eb4940cfe7d13603dddd87f123820fc061ef"
  @v3_factory_bytes elem(Address.decode(@v3_factory), 1)
  @v3_init_hash (@clone_prefix <> "c770898522d2a9c8da7a10d63989b6b58305b665" <> @clone_suffix)
                |> Base.decode16!(case: :lower)
                |> ExKeccak.hash_256()
  @deployments [
    {@meta_factory, @meta_factory_bytes, @meta_init_hash, "Aerodrome Slipstream MetaDEX"},
    {@v3_factory, @v3_factory_bytes, @v3_init_hash, "Aerodrome Slipstream V3"}
  ]

  def verified(%{"chain_id" => 8453, "decimals" => 8, "token_address" => token, "pools" => pools}) do
    for {:ok, stock} <- [Address.decode(token)],
        {factory, fbytes, ihash, venue} <- @deployments,
        spacing <- [1, 10],
        expected = create2_address(fbytes, ihash, stock, @usdc_bytes, spacing),
        pool <- pools,
        pool["kind"] == "contract" and pool["quote_address"] == @usdc and
          pool["identifier"] == expected,
        match?({amt, ""} when amt > 0, Float.parse(pool["liquidity_usd"] || "")),
        do: {expected, %{"tick_spacing" => spacing, "factory" => factory, "venue" => venue}}
  end

  def verified(_), do: []

  def meta_address(a, b, spacing)
      when is_binary(a) and is_binary(b) and is_integer(spacing) and spacing > 0 do
    with {:ok, ba} <- Address.decode(a), {:ok, bb} <- Address.decode(b), true <- ba != bb do
      {:ok, create2_address(@meta_factory_bytes, @meta_init_hash, ba, bb, spacing)}
    else
      _ -> :error
    end
  end

  def meta_address(_, _, _), do: :error

  defp create2_address(fbytes, ihash, ba, bb, spacing) do
    [t0, t1] = Enum.sort([ba, bb])
    salt = ExKeccak.hash_256(<<0::96, t0::binary, 0::96, t1::binary, spacing::256>>)

    <<_::96, addr::binary-size(20)>> =
      ExKeccak.hash_256(<<0xFF, fbytes::binary, salt::binary, ihash::binary>>)

    Address.encode(addr)
  end
end

defmodule Regents.Autolaunch.Trade.Catalog do
  @moduledoc false
  alias RegentChain.{Address, Call}
  alias Regents.Autolaunch.Chain.{DefiCodec, Multicall}
  alias Regents.Autolaunch.Lab
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  @native_eth_address "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
  @usdc_address "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  @weth_address "0x4200000000000000000000000000000000000006"
  @erc20_cache :autolaunch_stocks_assets
  @erc20_ttl_ms :timer.minutes(10)

  @robinhood_path Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json")
  @external_resource @robinhood_path
  @robinhood_manifest @robinhood_path |> File.read!() |> Jason.decode!()
  @usdg_address @robinhood_manifest |> get_in(["addresses", "usdg"]) |> String.downcase()

  @base_routers %{
    weth: @weth_address,
    uniswap_v3_quoter: "0x3d4e44eb1374240ce5f1b871ab261cd16335b76a",
    uniswap_v3_router: "0x2626664c2603336e57b271c5c0b26f421741e481",
    aerodrome_cl_quoter: "0x254cf9e1e6e233aa1ac962cb9b05b2cfeaae15b0",
    aerodrome_cl_router: "0xbe6d8f0d05cc4be24d5167a3ef062215be6d18a5",
    aerodrome_cl_v3_quoter: "0x514c8b5f54112481e28028f1166bd78501089259",
    aerodrome_cl_v3_router: "0x698cb2b6dd822994581fea6ea4fc755d1363a92f",
    aerodrome_meta_quoter: "0x1ddfec5058180c207f55bb77d95acdd0d8227868",
    aerodrome_meta_router: "0x9ee35bf1bd69a03c6f0393582030fce8bb93d418",
    aerodrome_v2_router: "0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43",
    aerodrome_v2_factory: "0x420dd381b31aef6683db6b902084cb0ffece40da"
  }

  @base_native_eth %{
    chain: :base,
    chain_id: 8453,
    symbol: "ETH",
    name: "Ether",
    address: @native_eth_address,
    wrapped: @weth_address,
    decimals: 18,
    category: "crypto",
    native?: true,
    route: nil
  }

  # All Base mainnet ERC-20 addresses verified on-chain via symbol()/decimals()/name() on 2026-12-06.
  @base_seed [
    {"USDC", "USD Coin", @usdc_address, 6, "stablecoin"},
    {"WETH", "Wrapped Ether", @weth_address, 18, "crypto"},
    {"cbBTC", "Coinbase Wrapped BTC", "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf", 8, "crypto"},
    {"cbETH", "Coinbase Wrapped Staked ETH", "0x2ae3f1ec7f1f5012cfeab0185bfc7aa3cf0dec22", 18,
     "lst"},
    {"wstETH", "Wrapped stETH", "0xc1cba3fcea344f92d9239c08c0568f6f2f0ee452", 18, "lst"},
    {"EURC", "Euro Coin", "0x60a3e35cc302bfa44cb288bc5a4f316fdb1adb42", 6, "stablecoin"},
    {"AERO", "Aerodrome", "0x940181a94a35a4569e4529a3cdfb74e38fd98631", 18, "defi"},
    {"MORPHO", "Morpho Token", "0xbaa5cc21fd487b8fcc2f632f3f4e8d37262a0842", 18, "defi"},
    {"WELL", "WELL", "0xa88594d404727625a9437c3f886c7643872296ae", 18, "defi"},
    {"USDS", "USDS Stablecoin", "0x820c137fa70c8691f0e44dc420a5e53c168921dc", 18, "stablecoin"},
    {"sUSDS", "Savings USDS", "0x5875eee11cf8398102fdad704c9e96607675467a", 18, "stablecoin"},
    {"DAI", "Dai Stablecoin", "0x50c5725949a6f0c72e6c4a641f24049a917db0cb", 18, "stablecoin"},
    {"USDT", "Tether USD", "0xfde4c96c8593536e31f229ea8f37b2ada2699bb2", 6, "stablecoin"},
    {"weETH", "Wrapped eETH", "0x04c0599ae5a44757c0af6f9ec3b93da8976c150a", 18, "lst"},
    {"rETH", "Rocket Pool ETH", "0xb6fe221fe9eef5aba221c348ba20a1bf5e73624c", 18, "lst"},
    {"tBTC", "Base tBTC v2", "0x236aa50979d5f3de3bd1eeb40e81137f22ab794b", 18, "crypto"},
    {"VIRTUAL", "Virtual Protocol", "0x0b3e328455c4059eeb9e3f84b5543f74e24e7e1b", 18, "ai"},
    {"ZORA", "Zora", "0x1111111111166b7fe7bd91427724b487980afc69", 18, "defi"},
    {"DEGEN", "Degen", "0x4ed4e862860bed51a9570b96d89af5e1b0efefed", 18, "defi"},
    {"CLANKER", "tokenbot", "0x1bc0c42215582d5a085795f4badbac3ff36d1bcb", 18, "ai"},
    {"BNKR", "BankrCoin", "0x22af33fe49fd1fa80c7149773dde5890d3c76f3b", 18, "ai"}
  ]

  @stocks_path Application.app_dir(:regents, "priv/autolaunch/stocks/upcoming-2026-11-30.json")
  @external_resource @stocks_path
  @stock_rows @stocks_path |> File.read!() |> Jason.decode!() |> Map.fetch!("stocks")
  @routed_stocks for row <- @stock_rows,
                     pools = Regents.Autolaunch.Trade.StockPool.verified(row),
                     pools != [],
                     do: {row, pools}
  @stock_pools Map.new(Enum.flat_map(@routed_stocks, &elem(&1, 1)))

  @base_assets [@base_native_eth] ++
                 for(
                   {sym, name, addr, dec, cat} <- @base_seed,
                   do: %{
                     chain: :base,
                     chain_id: 8453,
                     symbol: sym,
                     name: name,
                     address: addr,
                     decimals: dec,
                     category: cat,
                     native?: false,
                     route: nil
                   }
                 ) ++
                 for(
                   {row, _} <- @routed_stocks,
                   do: %{
                     chain: :base,
                     chain_id: 8453,
                     symbol: row["symbol"],
                     name: row["name"],
                     address: String.downcase(row["token_address"]),
                     decimals: 8,
                     category: "stock",
                     native?: false,
                     route: nil
                   }
                 )

  @usdg_asset %{
    chain: :robinhood,
    chain_id: 4663,
    symbol: "USDG",
    name: "Global Dollar",
    address: @usdg_address,
    decimals: 6,
    category: "stablecoin",
    native?: false,
    route: nil
  }

  @robinhood_stocks for(
                      stock <- Map.get(@robinhood_manifest, "stocks", []),
                      stock["launch_admission"] == "admitted" and is_binary(stock["route"]),
                      do: %{
                        chain: :robinhood,
                        chain_id: 4663,
                        symbol: stock["symbol"],
                        name: stock["name"],
                        address: String.downcase(stock["address"]),
                        decimals: stock["decimals"] || 18,
                        category: "stock",
                        native?: false,
                        route: String.downcase(stock["route"])
                      }
                    )

  @robinhood_assets [@usdg_asset | @robinhood_stocks]

  @stock_pairs for(
                 {%{"ticker" => ticker, "symbol" => base}, _} <- @routed_stocks,
                 %{symbol: rh} <- @robinhood_stocks,
                 ticker == rh,
                 do: %{ticker: ticker, base_symbol: base, robinhood_symbol: rh}
               )
               |> Enum.sort_by(& &1.ticker)

  def stock_pairs, do: @stock_pairs
  def enabled?, do: Lab.configured?() or RobinhoodLab.configured?()
  def base_routers, do: @base_routers
  def native_address, do: @native_eth_address
  def usdc_address, do: @usdc_address
  def weth_address, do: @weth_address
  def native?(%{native?: true}), do: true
  def native?(_), do: false
  def pool_address(%{native?: true, wrapped: wrapped}), do: wrapped
  def pool_address(%{address: address}), do: address
  def stock_pool(pool), do: Map.merge(pool, Map.get(@stock_pools, pool["identifier"], %{}))
  def usdg, do: @usdg_asset

  def active_chains do
    chains = if Lab.configured?(), do: [:base], else: []
    if RobinhoodLab.configured?(), do: chains ++ [:robinhood], else: chains
  end

  def chain_name(:base), do: "Base"
  def chain_name(:robinhood), do: "Robinhood Chain"

  def chain_info(:base),
    do: %{
      id: "base",
      chain_id: 8453,
      name: "Base",
      venues: ["Uniswap V3", "Aerodrome Slipstream", "Aerodrome V2"],
      asset_count: length(@base_assets)
    }

  def chain_info(:robinhood),
    do: %{
      id: "robinhood",
      chain_id: 4663,
      name: "Robinhood Chain",
      venues: ["Robinhood 24/7 Stock Route"],
      asset_count: length(@robinhood_assets)
    }

  def normalize_chain(c) when c in [:base, "base", "Base", "8453", 8453], do: {:ok, :base}

  def normalize_chain(c) when c in [:robinhood, "robinhood", "Robinhood", "4663", 4663],
    do: {:ok, :robinhood}

  def normalize_chain(_), do: {:error, :unknown_chain}
  def normalize_filter(v) when v in [nil, "", :all, "all"], do: {:ok, :all}
  def normalize_filter(v), do: normalize_chain(v)
  def assets(:all), do: Enum.flat_map(active_chains(), &assets/1)
  def assets(:base), do: @base_assets
  def assets(:robinhood), do: @robinhood_assets

  def find_asset(chain, identifier) when is_binary(identifier) do
    target = identifier |> String.trim() |> String.downcase()

    case Enum.find(assets(chain), &(String.downcase(&1.symbol) == target or &1.address == target)) do
      nil -> {:error, :unknown_asset}
      asset -> {:ok, asset}
    end
  end

  def find_asset(_, _), do: {:error, :unknown_asset}

  def resolve_asset(chain, identifier, block \\ nil, opts \\ nil)

  def resolve_asset(chain, identifier, block, opts) when is_binary(identifier) do
    case find_asset(chain, identifier) do
      {:ok, asset} ->
        {:ok, asset}

      {:error, :unknown_asset} when chain == :base ->
        resolve_base_erc20(identifier, block, opts)

      other ->
        other
    end
  end

  def resolve_asset(_, _, _, _), do: {:error, :unknown_asset}

  defp resolve_base_erc20(identifier, block, opts) do
    with {:ok, addr} <- Address.normalize(String.trim(identifier)),
         true <- addr != @native_eth_address do
      case cached_erc20(addr) do
        {:ok, asset} -> {:ok, asset}
        :miss -> fetch_base_erc20(addr, block, opts)
      end
    else
      _ -> {:error, :unknown_asset}
    end
  end

  defp fetch_base_erc20(addr, block, opts) do
    with {:ok, {blk, rpc_opts}} <- resolve_block_opts(block, opts),
         reads = [
           {addr, Call.encode("symbol()", [])},
           {addr, Call.encode("name()", [])},
           {addr, Call.encode("decimals()", [])}
         ],
         {:ok, [raw_sym, raw_name, raw_dec]} <- Multicall.read(reads, blk, rpc_opts),
         {:ok, dec} when dec in 0..18 <- DefiCodec.uint(raw_dec),
         {:ok, sym} <- decode_token_text(raw_sym, 1..24) do
      name =
        case decode_token_text(raw_name, 1..64) do
          {:ok, text} -> text
          _ -> sym
        end

      asset = %{
        chain: :base,
        chain_id: 8453,
        symbol: sym,
        name: name,
        address: addr,
        decimals: dec,
        category: "custom",
        native?: false,
        route: nil
      }

      put_cached_erc20(addr, asset)
      {:ok, asset}
    else
      _ -> {:error, :unknown_asset}
    end
  end

  defp resolve_block_opts(block, opts) when is_map(block) and is_list(opts),
    do: {:ok, {block, opts}}

  defp resolve_block_opts(_, _) do
    with {:ok, lab} <- lab(:base),
         opts = rpc_opts(:base, lab),
         {:ok, blk} <- Regents.Autolaunch.Chain.Rpc.latest_block(opts) do
      {:ok, {blk, opts}}
    end
  end

  defp decode_token_text(raw, range) do
    text =
      case DefiCodec.string(raw) do
        {:ok, str} ->
          str

        _ ->
          if is_binary(raw) and byte_size(raw) == 32 do
            raw |> String.trim_trailing(<<0>>)
          end
      end

    with true <- is_binary(text) and String.valid?(text),
         clean = String.trim(text),
         true <- byte_size(clean) in range and String.printable?(clean) do
      {:ok, clean}
    else
      _ -> :error
    end
  end

  defp cached_erc20(addr) do
    if Process.whereis(@erc20_cache) do
      case Cachex.get(@erc20_cache, {:base_erc20, addr}) do
        {:ok, %{} = asset} -> {:ok, asset}
        _ -> :miss
      end
    else
      :miss
    end
  end

  defp put_cached_erc20(addr, asset) do
    if Process.whereis(@erc20_cache) do
      Cachex.put(@erc20_cache, {:base_erc20, addr}, asset, ttl: @erc20_ttl_ms)
    end

    :ok
  end

  def lab(:base), do: unwrap_lab(Lab.current())
  def lab(:robinhood), do: unwrap_lab(RobinhoodLab.current())
  defp unwrap_lab({:ok, lab}), do: {:ok, lab}
  defp unwrap_lab({:error, _}), do: {:error, :chain_unavailable}
  def rpc_opts(:base, lab), do: Lab.rpc_opts(lab, "autolaunch trade")
  def rpc_opts(:robinhood, lab), do: RobinhoodLab.rpc_opts(lab)
end
