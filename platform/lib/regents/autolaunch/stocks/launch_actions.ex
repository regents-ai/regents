defmodule Regents.Autolaunch.Stocks.LaunchActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.{Client, Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc, LaunchChain, LaunchLinks}
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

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

  def prepare(draft_id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer, lease: lease}} <-
           LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, draft} <- owned_draft(draft_id, actor, :base),
         {:ok, rev} <- review(draft, signer),
         {:ok, op} <- open(lease, draft, signer, rev),
         do: {:ok, reviewed(op)}
  end

  def review(%{chain: :base} = draft, signer) do
    with {:ok, f} <- launchable(draft),
         {:ok, c} <- stocks_lab(),
         {:ok, snap} <- chain(snapshot(f.stock)),
         {:ok, ex} <- executable(snap),
         do: {:ok, saved_review(draft, f, ex, signer, snap, c)}
  end

  def current(%{facts: facts}) do
    case chain(snapshot(facts["stock"])) do
      {:ok, s} -> if standing?(s, facts), do: :current, else: :changed
      {:error, _} -> :unread
    end
  end

  def standing?(%{paused: p, admission: a} = s, f),
    do:
      not p and a.admitted and s.launchpad == f["launchpad"] and
        "#{a.decimals}" == f["stock_decimals"] and a.route == f["route"]

  def launches_paused do
    with {:ok, c} <- Lab.current(),
         o = Lab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(o),
         do:
           Rpc.call_bool(
             Lab.address!(c, :launchpad),
             LabAbi.encode(Lab.abi!(c, :launchpad), "launchesPaused()", []),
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
          event_sig: StocksLabAbi.launch_created_signature(),
          shape: &StocksLabAbi.shape(&1.version),
          record: &StocksLabAbi.record/2,
          stock_field: :stock
        },
        out,
        signer,
        facts,
        c
      )
    end
  end

  defp snapshot(stock),
    do:
      StockVenue.launch_snapshot(%{
        lab: Lab,
        launchpad_key: :launchpad,
        hook_key: :hook,
        stock: stock,
        strict?: false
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
      LabAbi.encode(Lab.abi!(c, :launchpad), StocksLabAbi.launch_signature(), [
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

  defp stocks_lab do
    case Lab.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(:stocks_unavailable)
    end
  end

  defp open(lease, draft, signer, rev) do
    LaunchOperations.transact(lease, fn acct ->
      case LaunchOperations.signer_matches(acct, signer) do
        :ok ->
          LaunchOperations.create(acct, %{
            action_id: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower),
            launch_draft_id: draft.id,
            review: rev,
            signer: signer,
            step: :launch
          })

        err ->
          err
      end
    end)
  end

  defp refusable({:error, r}), do: unavailable(r)
  defp refusable(r), do: r
end
