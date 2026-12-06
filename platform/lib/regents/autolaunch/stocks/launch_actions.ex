defmodule Regents.Autolaunch.Stocks.LaunchActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations,
    only: [address: 2, chain: 1, refusable: 1, unavailable: 1]

  alias RegentChain.{Address, Review}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.{Abi, Client, LogScanner, Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc, LaunchChain, LaunchLinks}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  alias Regents.Autolaunch.Stocks.{Amounts, Assets, FeeSchedule, Lab, LaunchDraft}
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @new_decimals 18
  @auction_inventory 497_500_000 * Integer.pow(10, 18)
  @schedules %{
    {:base, :v2} => %{
      opens: 300,
      length: 43_200,
      claim: 64,
      pool: 128,
      vesting: {:blocks, 1_296_000}
    },
    {:base, :v3} => %{
      opens: 3_000,
      length: 431_991,
      claim: 640,
      pool: 1_280,
      vesting: {:seconds, 2_592_000}
    },
    {:robinhood, :v2} => %{
      opens: 6_000,
      length: 864_000,
      claim: 1_280,
      pool: 2_560,
      vesting: {:blocks, 25_920_000}
    }
  }
  @tick_divisor 100
  @floor_price_q96 4_294_967_300
  @q96 Integer.pow(2, 96)
  @total_supply 1_000_000_000
  @metadata [name: 64, symbol: 16, description: 512, image: 256]

  def terms(chain, ticker) do
    s = schedule(chain)

    [
      {"Launch fee", "None"},
      {"Token decimals", "#{@new_decimals}"},
      {"Initial supply", "1,000,000,000 #{ticker}"},
      {"Sold at auction", "497,500,000 #{ticker} (49.75%)"},
      {"Pool reserve", "497,500,000 #{ticker} (49.75%)"},
      {"Starting price", "The lowest the auction accepts"},
      {"Minimum raise", "The whole sale at the fixed floor, rounded up"},
      {"Bidding opens", "#{schedule_copy(chain, s.opens)} after the launch is created"},
      {"Auction length", schedule_copy(chain, s.length)},
      {"Claims open", "#{schedule_copy(chain, s.claim)} after the auction ends"},
      {"Pool opens", "#{schedule_copy(chain, s.pool)} after the auction ends"},
      {"Creator allocation", "5,000,000 #{ticker} (0.5%)"},
      {"Vesting",
       "Released #{vesting_copy(chain, s.vesting)} from the pool opening; anyone can release it and it always goes to the creator"},
      {"Treasury", "None"},
      {"Pool pair", "#{ticker} and the stock it was launched against"}
    ] ++
      FeeSchedule.terms(chain) ++
      [
        {"Unsold tokens",
         "Rounding leftovers retired to the dead address; total supply stays unchanged"},
        {"Pool liquidity",
         "Opens at the auction's final price as liquidity at every price; any stock left over from rounding is added to the REGENT stakers' fee. Remaining reserve is locked as liquidity in #{ticker} alone, for prices above the opening token price. The fees the liquidity collects go to the token's staking"},
        {"If the minimum raise is not reached",
         "Every bidder takes back their full bid and every token, including the creator allocation, is retired to the dead address"}
      ]
  end

  def schedule_copy(ch, blks),
    do: "#{Amounts.grouped("#{blks}")} blocks, #{LaunchChain.time_estimate(ch, blks)}"

  defp vesting_copy(ch, {:blocks, b}), do: "block by block over #{schedule_copy(ch, b)}"
  defp vesting_copy(ch, v), do: release_words(ch, v)
  def schedule(ch, ver), do: Map.fetch!(@schedules, {ch, ver})
  def schedule(:base), do: schedule(:base, Lab.current!().version)
  def schedule(:robinhood), do: schedule(:robinhood, :v2)
  def release(ch, ver), do: release_words(ch, schedule(ch, ver).vesting)
  def release(ch), do: release_words(ch, schedule(ch).vesting)

  defp release_words(ch, {:blocks, b}),
    do: "block by block over #{LaunchChain.time_estimate(ch, b)}"

  defp release_words(_, {:seconds, s}), do: "steadily over #{div(s, 86_400)} days"

  def vesting_seconds(ch, ver) do
    {:seconds, s} = schedule(ch, ver).vesting
    s
  end

  def opening(dec) do
    p = Amounts.format_cca_price(@floor_price_q96, dec, @new_decimals)
    %{price: p, fdv: p |> Decimal.new(max_digits: :infinity) |> Decimal.mult(@total_supply)}
  end

  def required_stock_raised, do: div(@auction_inventory * @floor_price_q96 + @q96 - 1, @q96)
  def minimum_raise, do: required_stock_raised() + 1

  def prepare(:robinhood, draft_id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer}} <- LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, draft} <- owned_draft(draft_id, actor, :robinhood),
         {:ok, rev} <- review(draft, signer),
         {:ok, _} <- keep_robinhood(rev, actor),
         do: {:ok, rev}
  end

  def prepare(draft_id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer, lease: lease}} <-
           LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, draft} <- owned_draft(draft_id, actor, :base),
         {:ok, rev} <- review(draft, signer),
         {:ok, op} <- LaunchOperations.open(lease, draft.id, signer, rev),
         do: {:ok, reviewed(op)}
  end

  def review(%{chain: :base} = draft, signer) do
    with {:ok, f} <- launchable(draft),
         {:ok, c} <- LaunchOperations.lab(Lab, :stocks_unavailable),
         {:ok, snap} <- chain(snapshot(:base, f.stock)),
         {:ok, ex} <- executable(snap),
         do: {:ok, saved_review(draft, f, ex, signer, snap, c)}
  end

  def review(%{chain: :robinhood} = draft, signer) do
    with {:ok, f} <- launchable(draft),
         {:ok, c} <- LaunchOperations.lab(RobinhoodLab, :robinhood_unavailable),
         {:ok, snap} <- chain(snapshot(:robinhood, f.stock)),
         {:ok, ex} <- executable(snap),
         do: {:ok, robinhood_review(draft, f, ex, signer, snap, c)}
  end

  def kept(%{signer: signer, facts: f}),
    do: %{
      chain_id: RobinhoodLab.chain_id(),
      signer: signer,
      name: f["name"],
      symbol: f["symbol"],
      stock: f["stock"],
      telegram: f["telegram"],
      discord: f["discord"],
      links: f["links"]
    }

  def current(review, chain \\ :base)

  def current(%{facts: facts}, ch) do
    case chain(snapshot(ch, facts["stock"])) do
      {:ok, s} -> if standing?(s, facts), do: :current, else: :changed
      {:error, _} -> :unread
    end
  end

  defp keep_robinhood(rev, %Human{human_account_id: id}),
    do:
      Regents.Autolaunch.record_robinhood_launch_review(Map.put(kept(rev), :human_account_id, id),
        actor: %System{}
      )

  def standing?(%{paused: p, admission: a} = s, f),
    do:
      not p and a.admitted and s.launchpad == f["launchpad"] and
        "#{a.decimals}" == f["stock_decimals"] and a.route == f["route"]

  def launches_paused do
    with {:ok, c} <- Lab.current(),
         o = Lab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(o),
         do:
           LabRpc.abi_bool(
             Lab.address!(c, :launchpad),
             Lab.abi!(c, :launchpad),
             "launchesPaused()",
             [],
             blk,
             o
           )
  end

  def verify_launch(%{"signer" => signer, "step" => step, "facts" => facts}, hash) do
    with {:ok, c} <- Lab.current(),
         {:ok, out} <- LabRpc.outcome(Lab.rpc_opts(c), signer, step, hash) do
      StockVenue.verify_launch(
        %{
          lab: Lab,
          launchpad_key: :launchpad,
          event_sig: LabAbi.sig(:st_created),
          shape: &LabAbi.memestock_shape(:stocks, &1.version),
          record: &LabAbi.record/2,
          stock_field: :stock
        },
        out,
        signer,
        facts,
        c
      )
    end
  end

  def confirmed(%{signer: s, steps: [%{to: to, data: data}], facts: f}, hash) do
    res =
      with {:ok, c} <- RobinhoodLab.current(),
           o = RobinhoodLab.rpc_opts(c),
           {:ok, blk} <- Rpc.latest_block(o),
           {:ok, out} <- Rpc.canonical_outcome(hash, s, to, data, blk, o) do
        StockVenue.verify_launch(
          %{
            lab: RobinhoodLab,
            launchpad_key: :stocks_launchpad,
            event_sig: LabAbi.sig(:rh_created),
            shape: fn _ -> LabAbi.memestock_shape(:robinhood, :v2) end,
            record: &LabAbi.record/2,
            stock_field: :currency
          },
          out,
          s,
          f,
          c
        )
      end

    chain(res)
  end

  def launches(addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, c} <- LaunchOperations.lab(RobinhoodLab, :robinhood_unavailable),
         rpc = RobinhoodLab.rpc_opts(c),
         {:ok, blk} <- chain(Rpc.latest_block(rpc)),
         {:ok, logs} <-
           chain(
             StockVenue.address_logs(
               RobinhoodLab.address!(c, :stocks_launchpad),
               LabAbi.sig(:rh_created),
               s,
               blk,
               rpc
             )
           ),
         {:ok, ls} <- launch_records(logs, s, blk, c, rpc),
         do: {:ok, %{block: blk, launches: ls}}
  end

  defp snapshot(:base, stock),
    do:
      StockVenue.launch_snapshot(%{
        lab: Lab,
        launchpad_key: :launchpad,
        hook_key: :hook,
        stock: stock,
        strict?: false
      })

  defp snapshot(:robinhood, stock),
    do:
      StockVenue.launch_snapshot(%{
        lab: RobinhoodLab,
        launchpad_key: :stocks_launchpad,
        hook_key: :stocks_hook,
        stock: stock,
        strict?: true
      })

  defdelegate reviewed(op), to: LaunchOperations
  def executable(%{paused: true}), do: unavailable(:launches_paused)
  def executable(%{admission: %{admitted: false}}), do: unavailable(:stock_not_admitted)

  def executable(snap),
    do:
      {:ok,
       %{
         floor_price_q96: @floor_price_q96,
         tick_spacing_q96: div(@floor_price_q96, @tick_divisor),
         required_stock_raised: required_stock_raised(),
         stock_decimals: snap.admission.decimals
       }}

  def base_facts(ch, draft, f, ex, sched, snap, risk) do
    %{
      "draft_id" => draft.id,
      "name" => f.name,
      "symbol" => f.symbol,
      "description" => f.description,
      "website" => f.website,
      "telegram" => f.telegram,
      "discord" => f.discord,
      "links" => f.links,
      "image" => f.image,
      "stock" => f.stock,
      "stock_symbol" => f.stock_symbol,
      "agent_set_fields" => Enum.map(draft.agent_set_fields, &Atom.to_string/1),
      "stock_decimals" => "#{ex.stock_decimals}",
      "start_lead_blocks" => "#{sched.opens}",
      "auction_duration_blocks" => "#{sched.length}",
      "required_stock_raised" => "#{ex.required_stock_raised}",
      "floor_price_q96" => "#{ex.floor_price_q96}",
      "tick_spacing_q96" => "#{ex.tick_spacing_q96}",
      "launchpad" => snap.launchpad,
      "route" => snap.admission.route,
      "block_number" => snap.block.number,
      "block_hash" => snap.block.hash,
      "terms" => Enum.map(terms(ch, f.symbol), fn {l, v} -> [l, v] end),
      "risk" => risk
    }
  end

  def owned_draft(draft_id, actor, chain) do
    case Regents.Autolaunch.get_my_stocks_launch_draft_by_id(draft_id, actor: actor) do
      {:ok, %{chain: ^chain} = d} -> {:ok, d}
      {:ok, _} -> unavailable(:launch_draft_not_found)
      {:error, _} -> unavailable(:launch_draft_unavailable)
    end
  end

  defp saved_review(draft, f, ex, signer, snap, c) do
    facts =
      :base
      |> base_facts(draft, f, ex, schedule(:base, c.version), snap, risk_copy())
      |> Map.merge(%{
        "minimum_raise_units" => Rpc.format_units(minimum_raise(), ex.stock_decimals),
        "floor_price_executable" =>
          Amounts.format_cca_price(ex.floor_price_q96, ex.stock_decimals, @new_decimals),
        "hook" => snap.hook
      })

    %{
      "chain" => Client.chain(c),
      "signer" => signer,
      "step" => Review.step("launch", snap.launchpad, launch_data(f, c)),
      "facts" => facts
    }
    |> Jason.encode!()
    |> Jason.decode!()
  end

  def launch_data(f, c),
    do:
      LabAbi.encode(Lab.abi!(c, :launchpad), LabAbi.sig(:st_launch), [
        [f.name, f.symbol, f.description, f.website, f.image, f.stock]
      ])

  defp risk_copy do
    if Regents.Autolaunch.Lab.test_chain?(),
      do:
        "Your wallet creates this launch on a Base fork with test assets and no mainnet value. There is no launch fee.",
      else:
        "Your wallet creates this launch on Base. There is no launch fee. A launch cannot be undone."
  end

  def launchable(d) do
    with true <-
           LaunchDraft.token_details_complete?(d) || unavailable(:launch_metadata_incomplete),
         true <-
           Enum.all?(@metadata, fn {k, lim} -> byte_size(Map.fetch!(d, k)) <= lim end) ||
             unavailable(:launch_metadata_incomplete),
         {:ok, asset} <- Assets.fetch(d.stock_chain_id, d.stock_address || "") |> refusable(),
         {:ok, stk} <- address(asset.address, :stock_invalid) do
      {:ok,
       %{
         name: d.name,
         symbol: d.symbol,
         description: d.description,
         website: LaunchDraft.onchain_website(d),
         telegram: d.telegram,
         discord: d.discord,
         links: LaunchLinks.others(d),
         image: d.image,
         stock: stk,
         stock_symbol: asset.symbol
       }}
    end
  end

  defp robinhood_review(draft, f, ex, signer, snap, c) do
    sched = schedule(:robinhood)

    price =
      ex.floor_price_q96
      |> Amounts.format_cca_price(ex.stock_decimals, @new_decimals)
      |> Decimal.new(max_digits: :infinity)

    step =
      LabRpc.abi_step(
        "launch",
        snap.launchpad,
        RobinhoodLab.abi!(c, :stocks_launchpad),
        LabAbi.sig(:rh_launch),
        [[[f.name, f.symbol, f.description, f.website, f.image], f.stock]]
      )

    %{
      signer: signer,
      chain: Client.chain(c),
      steps: [step],
      facts: base_facts(:robinhood, draft, f, ex, sched, snap, rh_risk_copy()),
      review: [
        ["Launch fee", "None"],
        [
          "Minimum raise",
          "#{RegentFormat.token_amount(minimum_raise(), ex.stock_decimals)} #{f.stock_symbol}"
        ],
        [
          "Bidding opens",
          "#{schedule_copy(:robinhood, sched.opens)} after the launch is created"
        ],
        ["Auction length", schedule_copy(:robinhood, sched.length)],
        [
          "Starting price",
          "#{RegentFormat.amount(price)} #{f.stock_symbol} per token, the lowest the auction accepts"
        ]
      ]
    }
  end

  defp rh_risk_copy do
    net =
      if RobinhoodLab.test_chain?(),
        do: "the local Robinhood lab with test assets and no mainnet value",
        else: "Robinhood Chain (chain #{RobinhoodLab.chain_id()})"

    "Your wallet creates this launch on #{net}. There is no launch fee."
  end

  defp launch_records(logs, signer, blk, c, rpc) do
    lp = RobinhoodLab.address!(c, :stocks_launchpad)
    abi = RobinhoodLab.abi!(c, :stocks_launchpad)
    {sig, shape} = {LabAbi.sig(:rh_created), LabAbi.memestock_shape(:robinhood, :v2)}

    LogScanner.map_ok(logs, fn log ->
      with {:ok, cr} <- StockVenue.launch_created([log], abi, sig, lp),
           true <- Address.equal?(cr.launcher, signer),
           {:ok, ws} <-
             LabRpc.abi_words(
               lp,
               abi,
               "launches(uint256)",
               [cr.launch_id],
               shape.record_words,
               blk,
               rpc
             ),
           {:ok, l} <- launch_record(cr, LabAbi.record(shape, ws)) do
        {:ok, l}
      else
        {:error, :chain_unavailable} -> unavailable(:chain_unavailable)
        _ -> unavailable(:invalid_chain_response)
      end
    end)
  end

  defp launch_record(cr, r) do
    with {:ok, lr} <- Abi.word_address(r.launcher),
         {:ok, nt} <- Abi.word_address(r.new_token),
         {:ok, stk} <- Abi.word_address(r.currency),
         {:ok, a} <- Abi.word_address(r.auction),
         true <-
           Address.equal?(lr, cr.launcher) and Address.equal?(nt, cr.new_token) and
             Address.equal?(stk, cr.stock) and Address.equal?(a, cr.auction) and
             r.start_block == cr.start_block and r.end_block == cr.end_block,
         {:ok, lc} <- LabAbi.lifecycle(r.lifecycle) do
      {:ok,
       %{
         "launch_id" => "#{cr.launch_id}",
         "launcher" => lr,
         "new_token" => nt,
         "stock" => stk,
         "auction" => a,
         "start_block" => "#{r.start_block}",
         "end_block" => "#{r.end_block}",
         "claim_block" => "#{r.claim_block}",
         "migration_block" => "#{r.migration_block}",
         "lifecycle" => "#{lc}"
       }}
    else
      _ -> :error
    end
  end
end
