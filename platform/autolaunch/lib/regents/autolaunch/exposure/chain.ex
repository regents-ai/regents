defmodule Regents.Autolaunch.Exposure.Chain do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Lab

  @statuses %{0 => :pending, 1 => :active, 2 => :ended}
  @end_reasons %{
    0 => nil,
    1 => :maturity,
    2 => :overnight_depleted,
    3 => :session_depleted,
    4 => :missing_print
  }
  @record_delay 3_600
  @head_specs [
    {:asset, "asset()", :address},
    {:overnight, "overnight()", :address},
    {:session, "session()", :address},
    {:oracle, "oracle()", :address},
    {:feed_id, "feedId()", :word_hex},
    {:terms_hash, "termsHash()", :word_hex},
    {:max_report_delay, "maxReportDelay()", :uint},
    {:deposit_cap, "depositCap()", :uint},
    {:boundary_count, "boundaryCount()", :uint},
    {:status, "status()", {:enum, @statuses}},
    {:end_reason, "endReason()", {:enum, @end_reasons}},
    {:settled, "settled()", :uint},
    {:price, "lastPriceWad()", :uint},
    {:night, "overnightLedgerWad()", :uint},
    {:accounted, "accountedAssets()", :uint}
  ]

  def latest(lab) do
    opts = Lab.rpc_opts(lab, "autolaunch exposure")
    with {:ok, blk} <- Rpc.latest_block(opts), do: {:ok, blk, opts}
  end

  def series(addr, cfg, blk, opts) do
    with {:ok, h} <- read_head(addr, blk, opts),
         {:ok, d} <- read_details(addr, h, cfg, blk, opts),
         {:ok, prints, pools} <- read_prints_and_pools(h, d, cfg, blk, opts) do
      terms =
        h
        |> Map.take([:asset, :oracle, :feed_id, :terms_hash, :max_report_delay, :deposit_cap])
        |> Map.merge(Map.take(d, [:boundaries, :feed, :phase, :stock, :overnight, :session]))

      state = %{
        status: h.status,
        end_reason: h.end_reason,
        settled: h.settled,
        price: h.price,
        night: h.night,
        day: h.price - h.night,
        accounted: h.accounted,
        held: d.held,
        supply: %{overnight: d.overnight_supply, session: d.session_supply}
      }

      {:ok,
       terms
       |> Map.merge(state)
       |> Map.merge(%{
         address: addr,
         block: blk.number,
         now: blk.timestamp,
         prints: prints,
         next: next(terms, state, blk),
         pools: pools
       })}
    end
  end

  defp read_head(addr, blk, opts) do
    reads = for {_, sig, _} <- @head_specs, do: {addr, Call.encode(sig, [])}
    specs = for {k, _, t} <- @head_specs, do: {k, t}

    with {:ok, ans} <- Multicall.read(reads, blk, opts),
         do: DefiCodec.decode_map(ans, specs, :refused)
  end

  defp read_details(addr, h, cfg, blk, opts) do
    b_reads =
      for i <- 0..(h.boundary_count - 1)//1, do: {addr, Call.encode("boundaries(uint256)", [i])}

    m_reads =
      [{h.oracle, Call.encode("feed()", [])}, {h.oracle, Call.encode("phase()", [])}] ++
        token_reads(h.asset) ++
        token_reads(h.overnight) ++
        token_reads(h.session) ++
        [
          {h.asset, Abi.encode_erc20("balance_of", [addr])},
          {h.overnight, Call.encode("totalSupply()", [])},
          {h.session, Call.encode("totalSupply()", [])},
          pool_call(cfg, h.overnight),
          pool_call(cfg, h.session)
        ]

    m_specs = [
      {:feed, :address},
      {:phase, :uint},
      {:s_sym, :string},
      {:s_name, :string},
      {:s_dec, :uint},
      {:o_sym, :string},
      {:o_name, :string},
      {:o_dec, :uint},
      {:e_sym, :string},
      {:e_name, :string},
      {:e_dec, :uint},
      {:held, :uint},
      {:overnight_supply, :uint},
      {:session_supply, :uint},
      {:overnight_pool, :optional_address},
      {:session_pool, :optional_address}
    ]

    with {:ok, ans} <- Multicall.read(b_reads ++ m_reads, blk, opts),
         {b_raws, m_raws} = Enum.split(ans, h.boundary_count),
         {:ok, bounds} <- DefiCodec.each(b_raws, &DefiCodec.uint(&1, :refused)),
         {:ok, m} <- DefiCodec.decode_map(m_raws, m_specs, :refused) do
      {:ok,
       %{
         boundaries: bounds,
         feed: m.feed,
         phase: m.phase,
         stock: %{address: h.asset, symbol: m.s_sym, name: m.s_name, decimals: m.s_dec},
         overnight: %{address: h.overnight, symbol: m.o_sym, name: m.o_name, decimals: m.o_dec},
         session: %{address: h.session, symbol: m.e_sym, name: m.e_name, decimals: m.e_dec},
         held: m.held,
         overnight_supply: m.overnight_supply,
         session_supply: m.session_supply,
         overnight_pool: m.overnight_pool,
         session_pool: m.session_pool
       }}
    end
  end

  defp token_reads(a),
    do: for(sig <- ~w|symbol() name() decimals()|, do: {a, Call.encode(sig, [])})

  defp pool_call(cfg, tok),
    do: {cfg.pool_factory, Call.encode("getPool(address,address,bool)", [tok, cfg.usdc, false])}

  defp read_prints_and_pools(h, d, cfg, blk, opts) do
    applied = d.boundaries |> Enum.take(h.settled) |> Enum.with_index()

    p_reads = Enum.flat_map(applied, fn {at, i} -> print_reads(h, at, i) end)
    {specs, existing, r_reads} = pool_reads(d, d.overnight_pool, d.session_pool)

    with {:ok, ans} <- read_optional_batch(p_reads ++ r_reads, blk, opts),
         {p_raws, r_raws} = Enum.split(ans, length(p_reads)),
         {:ok, rec} <- decode_prints(applied, p_raws),
         {:ok, pools} <- build_pools(specs, existing, r_raws, cfg.usdc) do
      steps = rec |> Enum.map(& &1.price) |> ledger_path()
      prints = Enum.zip_with(rec, steps, &Map.merge(&1, Map.take(&2, [:night, :day])))
      {:ok, prints, pools}
    end
  end

  def recorded(terms, at, i, blk, opts) do
    with {:ok, [pr, sr]} <- Multicall.read(print_reads(terms, at, i), blk, opts),
         do: decode_print({{at, i}, [pr, sr]})
  end

  defp print_reads(t, at, i) do
    open? = rem(i, 2) == 1

    [
      {t.oracle, Call.encode("getPrint(bytes32,uint64,bool)", [t.feed_id, at, open?])},
      {t.oracle, Call.encode("sourceOf(uint64,bool)", [at, open?])}
    ]
  end

  defp next(_, %{status: :ended}, _), do: nil

  defp next(t, s, blk) do
    at = Enum.at(t.boundaries, s.settled)

    %{
      index: s.settled,
      at: at,
      open?: rem(s.settled, 2) == 1,
      recordable_at: at + @record_delay,
      deadline: at + t.max_report_delay,
      due?: blk.timestamp >= at + @record_delay
    }
  end

  def pools(terms, cfg, blk, opts) do
    calls = [pool_call(cfg, terms.overnight.address), pool_call(cfg, terms.session.address)]

    with {:ok, [on_r, ses_r]} <- Multicall.read(calls, blk, opts),
         {:ok, on_p} <- DefiCodec.optional_address(on_r, :refused),
         {:ok, ses_p} <- DefiCodec.optional_address(ses_r, :refused),
         {specs, existing, res_calls} = pool_reads(terms, on_p, ses_p),
         {:ok, raws} <- read_optional_batch(res_calls, blk, opts),
         do: build_pools(specs, existing, raws, cfg.usdc)
  end

  defp pool_reads(t, on_p, ses_p) do
    specs = [{:overnight, on_p, t.overnight}, {:session, ses_p, t.session}]
    existing = Enum.filter(specs, &(not is_nil(elem(&1, 1))))
    {specs, existing, for({_, a, _} <- existing, do: {a, Call.encode("getReserves()", [])})}
  end

  defp build_pools(specs, existing, raws, usdc) do
    with {:ok, prices} <- decode_pool_prices(existing, raws, usdc) do
      {:ok,
       Map.new(specs, fn {leg, addr, _} ->
         {leg, addr && %{address: addr, usdc_per_token: prices[leg]}}
       end)}
    end
  end

  defp read_optional_batch([], _, _), do: {:ok, []}
  defp read_optional_batch(reads, blk, opts), do: Multicall.read(reads, blk, opts)

  def holdings(s, wallet, blk, opts) do
    reads = [
      {s.overnight.address, Abi.encode_erc20("balance_of", [wallet])},
      {s.session.address, Abi.encode_erc20("balance_of", [wallet])},
      {s.stock.address, Abi.encode_erc20("balance_of", [wallet])},
      {s.stock.address, Abi.encode_erc20("allowance", [wallet, s.address])}
    ]

    with {:ok, [on, ses, stk, allow]} <- DefiCodec.amounts(reads, blk, opts, :refused) do
      {:ok,
       %{
         wallet: wallet,
         overnight: on,
         session: ses,
         stock: stk,
         allowance: allow,
         redeemable: redeemable(s, on, ses)
       }}
    end
  end

  def redeemable(%{status: :ended} = s, on, ses),
    do: %{overnight: on, session: ses, paid: paid(s, on, ses)}

  def redeemable(s, on, ses) do
    p = min(on, ses)
    %{overnight: p, session: p, paid: paid(s, p, p)}
  end

  def paid(s, on, ses), do: s |> owed(on, ses) |> ledger_paid(s.held, s.accounted)
  def owed(_, 0, 0), do: 0
  def owed(%{status: :ended} = s, on, ses), do: ledger_owed(on, ses, s.price, s.night)
  def owed(_, p, p), do: p

  def ledger_paid(owed, balance, accounted) when balance < accounted,
    do: div(owed * balance, accounted)

  def ledger_paid(owed, _balance, _accounted), do: owed

  defp ledger_owed(on, ses, price, night) when on > ses,
    do: ses + div((on - ses) * night, price)

  defp ledger_owed(on, ses, price, night), do: on + div((ses - on) * (price - night), price)

  defp ledger_path(prices) do
    prices
    |> Enum.with_index()
    |> Enum.reduce_while({[], nil}, fn {price, i}, {applied, prev} ->
      step = apply_print(prev, i, price)
      {if(step.ended, do: :halt, else: :cont), {[step | applied], step}}
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp apply_print(nil, 0, p),
    do: ledger_step(0, p, div(p, 2), if(div(p, 2) == 0, do: :overnight_depleted))

  defp apply_print(%{price: last, night: n}, i, p) when rem(i, 2) == 1 do
    day = last - n

    if p <= day,
      do: ledger_step(i, p, 0, :overnight_depleted),
      else: ledger_step(i, p, p - day, nil)
  end

  defp apply_print(%{night: n}, i, p) do
    if p <= n, do: ledger_step(i, p, p, :session_depleted), else: ledger_step(i, p, n, nil)
  end

  defp ledger_step(i, p, n, ended), do: %{index: i, price: p, night: n, day: p - n, ended: ended}

  def round_in_force(s, at, blk, opts) do
    with {:ok, high} <- upper(s, 1, blk, opts),
         {:ok, round} <- search(s, at, 0, high, blk, opts),
         true <- round > 0 || {:error, :no_round},
         {:ok, upd} <- updated_at(s, round, blk, opts),
         do: {:ok, %{round: round, updated_at: upd}}
  end

  defp upper(s, high, blk, opts) do
    case updated_at(s, high, blk, opts) do
      {:ok, 0} -> {:ok, high}
      {:ok, _} -> upper(s, high * 2, blk, opts)
      err -> err
    end
  end

  defp search(_, _, low, high, _, _) when high - low <= 1, do: {:ok, low}

  defp search(s, at, low, high, blk, opts) do
    mid = low + div(high - low, 2)

    case updated_at(s, mid, blk, opts) do
      {:ok, upd} when upd != 0 and upd <= at -> search(s, at, mid, high, blk, opts)
      {:ok, _} -> search(s, at, low, mid, blk, opts)
      err -> err
    end
  end

  defp updated_at(s, round, blk, opts) do
    rid = Bitwise.bsl(s.phase, 64) + round

    with {:ok, [_, _, _, upd, _]} <-
           Rpc.call_words(s.feed, Call.encode("getRoundData(uint80)", [rid]), blk, 5, opts),
         do: {:ok, upd}
  end

  def trade_position(s, cfg, leg, w, blk, opts) do
    tok = Map.fetch!(s, leg).address

    reads = [
      pool_call(cfg, tok),
      {cfg.usdc, Abi.encode_erc20("balance_of", [w])},
      {cfg.usdc, Abi.encode_erc20("allowance", [w, cfg.router])},
      {tok, Abi.encode_erc20("balance_of", [w])},
      {tok, Abi.encode_erc20("allowance", [w, cfg.router])}
    ]

    specs = [
      {:pool, :optional_address},
      {:usdc, :uint},
      {:usdc_allowance, :uint},
      {:leg, :uint},
      {:leg_allowance, :uint}
    ]

    with {:ok, ans} <- Multicall.read(reads, blk, opts),
         do: DefiCodec.decode_map(ans, specs, :refused)
  end

  def amount_out(pool, amt, tok_in, blk, opts) do
    with {:ok, [r0, r1, _]} <-
           Rpc.call_words(pool, Call.encode("getReserves()", []), blk, 3, opts) do
      if r0 == 0 or r1 == 0,
        do: {:ok, nil},
        else:
          Rpc.call_uint(
            pool,
            Call.encode("getAmountOut(uint256,address)", [amt, tok_in]),
            blk,
            opts
          )
    end
  end

  def token_balance(tok, h, blk, opts),
    do: Rpc.call_uint(tok, Abi.encode_erc20("balance_of", [h]), blk, opts)

  defp decode_prints(app, raws),
    do: app |> Enum.zip(Enum.chunk_every(raws, 2)) |> DefiCodec.each(&decode_print/1)

  defp decode_print({{at, i}, [pr, sr]}) do
    with {:ok, [p, obs, fin]} <- DefiCodec.words(pr, 3, :refused),
         {:ok, [rid, upd]} <- DefiCodec.words(sr, 2, :refused) do
      {:ok,
       %{
         index: i,
         at: at,
         open?: rem(i, 2) == 1,
         price: p,
         observed_at: obs,
         finalized_at: fin,
         round_id: rid,
         updated_at: upd
       }}
    end
  end

  defp decode_pool_prices(existing, raws, usdc) do
    existing
    |> Enum.zip(raws)
    |> DefiCodec.each(fn {{leg, _, tok}, raw} ->
      with {:ok, [r0, r1, _]} <- DefiCodec.words(raw, 3, :refused),
           do: {:ok, {leg, pool_price(tok, usdc, r0, r1)}}
    end)
    |> case do
      {:ok, ps} -> {:ok, Map.new(ps)}
      err -> err
    end
  end

  defp pool_price(tok, usdc, r0, r1) do
    {held, d} =
      if String.downcase(tok.address) < String.downcase(usdc), do: {r0, r1}, else: {r1, r0}

    if held > 0 and d > 0, do: div(d * Integer.pow(10, tok.decimals), held)
  end
end
