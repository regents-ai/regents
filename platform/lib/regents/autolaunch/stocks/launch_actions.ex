defmodule Regents.Autolaunch.Stocks.LaunchActions do
  @moduledoc false

  import Regents.Autolaunch.Stocks.LaunchOperations,
    only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.{Client, Rpc}
  alias Regents.Autolaunch.{LabAbi, LaunchChain, LaunchLinks}
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

  alias Regents.Autolaunch.Stocks.{
    Amounts,
    Assets,
    FeeSchedule,
    Lab,
    LabLaunchChainClient,
    LaunchDraft,
    LaunchOperations
  }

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
      {"Token decimals", Integer.to_string(@new_decimals)},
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

  def schedule_copy(chain, blocks),
    do:
      "#{Amounts.grouped(Integer.to_string(blocks))} blocks, #{LaunchChain.time_estimate(chain, blocks)}"

  defp vesting_copy(chain, {:blocks, blocks}),
    do: "block by block over #{schedule_copy(chain, blocks)}"

  defp vesting_copy(chain, vesting), do: release_words(chain, vesting)

  def schedule(chain, version), do: Map.fetch!(@schedules, {chain, version})
  def schedule(:base), do: schedule(:base, Lab.current!().version)
  def schedule(:robinhood), do: schedule(:robinhood, :v2)

  def release(chain, version), do: release_words(chain, schedule(chain, version).vesting)
  def release(chain), do: release_words(chain, schedule(chain).vesting)

  defp release_words(chain, {:blocks, blocks}),
    do: "block by block over #{LaunchChain.time_estimate(chain, blocks)}"

  defp release_words(_chain, {:seconds, seconds}),
    do: "steadily over #{div(seconds, 86_400)} days"

  def vesting_seconds(chain, version) do
    {:seconds, seconds} = schedule(chain, version).vesting
    seconds
  end

  @spec opening(non_neg_integer()) :: %{price: String.t(), fdv: Decimal.t()}
  def opening(stock_decimals) do
    price = Amounts.format_cca_price(@floor_price_q96, stock_decimals, @new_decimals)

    %{
      price: price,
      fdv: price |> Decimal.new(max_digits: :infinity) |> Decimal.mult(@total_supply)
    }
  end

  def required_stock_raised, do: div(@auction_inventory * @floor_price_q96 + @q96 - 1, @q96)
  def minimum_raise, do: required_stock_raised() + 1

  @spec prepare(String.t(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(draft_id, address, opts) do
    with {:ok, %{actor: actor, signer: signer, lease: lease}} <-
           LaunchOperations.signed_in_wallet(address, opts),
         {:ok, draft} <- owned_draft(draft_id, actor),
         {:ok, review} <- review(draft, signer),
         {:ok, operation} <- open(lease, draft, signer, review) do
      {:ok, reviewed(operation)}
    end
  end

  @spec review(Ash.Resource.record(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(%{chain: :base} = draft, signer) do
    with {:ok, fields} <- launchable(draft),
         {:ok, config} <- stocks_lab(),
         {:ok, snapshot} <- chain(LabLaunchChainClient.snapshot(%{stock: fields.stock})),
         {:ok, executable} <- executable(snapshot),
         do: {:ok, saved_review(draft, fields, executable, signer, snapshot, config)}
  end

  @spec current(map()) :: :current | :changed | :unread
  def current(%{facts: facts}) do
    case chain(LabLaunchChainClient.snapshot(%{stock: facts["stock"]})) do
      {:ok, snapshot} -> if standing?(snapshot, facts), do: :current, else: :changed
      {:error, _} -> :unread
    end
  end

  def standing?(%{paused: paused, admission: admission} = snapshot, facts),
    do:
      not paused and admission.admitted and snapshot.launchpad == facts["launchpad"] and
        Integer.to_string(admission.decimals) == facts["stock_decimals"] and
        admission.route == facts["route"]

  @spec launches_paused() :: {:ok, boolean()} | {:error, atom()}
  def launches_paused, do: LabLaunchChainClient.launches_paused()

  defdelegate reviewed(operation), to: LaunchOperations

  def executable(%{paused: true}), do: unavailable(:launches_paused)
  def executable(%{admission: %{admitted: false}}), do: unavailable(:stock_not_admitted)

  def executable(snapshot) do
    {:ok,
     %{
       floor_price_q96: @floor_price_q96,
       tick_spacing_q96: div(@floor_price_q96, @tick_divisor),
       required_stock_raised: required_stock_raised(),
       stock_decimals: snapshot.admission.decimals
     }}
  end

  def base_facts(chain, draft, fields, executable, schedule, snapshot, risk) do
    %{
      "draft_id" => draft.id,
      "name" => fields.name,
      "symbol" => fields.symbol,
      "description" => fields.description,
      "website" => fields.website,
      "telegram" => fields.telegram,
      "discord" => fields.discord,
      "links" => fields.links,
      "image" => fields.image,
      "stock" => fields.stock,
      "stock_symbol" => fields.stock_symbol,
      "agent_set_fields" => Enum.map(draft.agent_set_fields, &Atom.to_string/1),
      "stock_decimals" => Integer.to_string(executable.stock_decimals),
      "start_lead_blocks" => Integer.to_string(schedule.opens),
      "auction_duration_blocks" => Integer.to_string(schedule.length),
      "required_stock_raised" => Integer.to_string(executable.required_stock_raised),
      "floor_price_q96" => Integer.to_string(executable.floor_price_q96),
      "tick_spacing_q96" => Integer.to_string(executable.tick_spacing_q96),
      "launchpad" => snapshot.launchpad,
      "route" => snapshot.admission.route,
      "block_number" => snapshot.block.number,
      "block_hash" => snapshot.block.hash,
      "terms" => Enum.map(terms(chain, fields.symbol), fn {label, value} -> [label, value] end),
      "risk" => risk
    }
  end

  defp saved_review(draft, fields, executable, signer, snapshot, config) do
    facts =
      :base
      |> base_facts(
        draft,
        fields,
        executable,
        schedule(:base, config.version),
        snapshot,
        risk_copy()
      )
      |> Map.merge(%{
        "minimum_raise_units" => Rpc.format_units(minimum_raise(), executable.stock_decimals),
        "floor_price_executable" =>
          Amounts.format_cca_price(
            executable.floor_price_q96,
            executable.stock_decimals,
            @new_decimals
          ),
        "hook" => snapshot.hook
      })

    %{
      "chain" => Client.chain(config),
      "signer" => signer,
      "step" => Review.step("launch", snapshot.launchpad, launch_data(fields, config)),
      "facts" => facts
    }
    |> Jason.encode!()
    |> Jason.decode!()
  end

  def launch_data(fields, config) do
    LabAbi.encode(Lab.abi!(config, :launchpad), StocksLabAbi.launch_signature(), [
      [
        fields.name,
        fields.symbol,
        fields.description,
        fields.website,
        fields.image,
        fields.stock
      ]
    ])
  end

  defp risk_copy do
    if Regents.Autolaunch.Lab.test_chain?(),
      do:
        "Your wallet creates this launch on a Base fork with test assets and no mainnet value. There is no launch fee.",
      else:
        "Your wallet creates this launch on Base. There is no launch fee. A launch cannot be undone."
  end

  defp owned_draft(draft_id, actor) do
    case Regents.Autolaunch.get_my_stocks_launch_draft_by_id(draft_id, actor: actor) do
      {:ok, %{chain: :base} = draft} -> {:ok, draft}
      {:ok, _} -> unavailable(:launch_draft_not_found)
      {:error, _} -> unavailable(:launch_draft_unavailable)
    end
  end

  def launchable(draft) do
    with true <-
           LaunchDraft.token_details_complete?(draft) || unavailable(:launch_metadata_incomplete),
         true <-
           Enum.all?(@metadata, fn {field, limit} ->
             byte_size(Map.fetch!(draft, field)) <= limit
           end) ||
             unavailable(:launch_metadata_incomplete),
         {:ok, asset} <-
           Assets.fetch(draft.stock_chain_id, draft.stock_address || "") |> refusable(),
         {:ok, stock} <- address(asset.address, :stock_invalid) do
      {:ok,
       %{
         name: draft.name,
         symbol: draft.symbol,
         description: draft.description,
         website: LaunchDraft.onchain_website(draft),
         telegram: draft.telegram,
         discord: draft.discord,
         links: LaunchLinks.others(draft),
         image: draft.image,
         stock: stock,
         stock_symbol: asset.symbol
       }}
    end
  end

  defp stocks_lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:stocks_unavailable)
    end
  end

  defp open(lease, draft, signer, review) do
    LaunchOperations.transact(lease, fn account ->
      with :ok <- LaunchOperations.signer_matches(account, signer) do
        LaunchOperations.create(account, %{
          action_id: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower),
          launch_draft_id: draft.id,
          review: review,
          signer: signer,
          step: :launch
        })
      end
    end)
  end

  defp refusable({:error, reason}), do: unavailable(reason)
  defp refusable(result), do: result
end
