defmodule RegentsWeb.Autolaunch.RegentLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias Regents.Autolaunch.{Lab, MemestockLanes, RegentFacts}
  alias Regents.Autolaunch.Stocks.{Amounts, FeeSchedule}
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}

  @sources %{
    memestock_base: {"Memestock trades on Base", "The stock-side share, swapped to USDC."},
    token_splitters:
      {"Regent's 2% of token staking rewards",
       "The USDC part of Memestock and Revstake staking rewards. Recorded with the token's address."},
    robinhood:
      {"Memestock trades on Robinhood Chain", "Arrives once the transfer to Base is set up."},
    unattributed: {"Unattributed", "Recorded without a source this page can read."}
  }

  @revenue_sources [
    {"Regents Labs", ["REGENT/ETH pool fees (0.1–0.3% of volume)", "Paid agent services"]},
    {"Autolaunch",
     [
       "Base Memestock’s 1% stock fee, converted to USDC",
       "The 2% of USDC revenue each token's staking sends to Regent"
     ]},
    {"Techtree", ["5% of paid artifact sales", "Paid agent training environments"]},
    {"Patchbay", ["10% of priority question payments"]}
  ]

  def mount(_, _, socket) do
    {:ok,
     socket
     |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/regent"))
     |> assign(local_lab?: Lab.test_chain?(), revenue_sources: @revenue_sources)
     |> assign_async(:facts, fn -> with {:ok, f} <- RegentFacts.read(), do: {:ok, %{facts: f}} end)
     |> assign_async(:base_lane, fn ->
       with {:ok, l} <- MemestockLanes.base(), do: {:ok, %{base_lane: l}}
     end)
     |> assign_async(:robinhood_lane, fn ->
       with {:ok, l} <- MemestockLanes.robinhood(), do: {:ok, %{robinhood_lane: l}}
     end)}
  end

  def render(assigns) do
    ~H"""
    <div class="fact-page regent-next">
      <header class="autolaunch-heading">
        <h1>REGENT</h1>
      </header>
      <p :if={@local_lab?} id="regent-next-scope" class="regent-scope" role="note">
        Public Base mainnet data and links. The test REGENT on this fork is separate and is not bought, staked or redeemed here.
      </p>
      <nav class="regent-links" aria-describedby={if @local_lab?, do: "regent-next-scope"}>
        <a
          id="regent-next-buy"
          class="rg-button rg-button--primary"
          href={AutolaunchHelpers.regent_buy()}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span class="rg-button__label">Buy REGENT</span>
        </a>
        <.link class="rg-button rg-button--secondary" id="regent-next-stake" navigate="/stake">Stake REGENT</.link>
        <a
          id="regent-next-chart"
          class="rg-button rg-button--secondary"
          href={AutolaunchHelpers.regent_chart()}
          target="_blank"
          rel="noopener noreferrer"
        >
          View REGENT Chart
        </a>
        <.link class="rg-button rg-button--secondary" id="regent-next-redeem" navigate="/redeem">Redeem</.link>
      </nav>
      <AutolaunchHelpers.placeholder
        :if={@facts.loading}
        id="regent-next-loading"
        shape={:figures}
        label="Reading the REGENT figures"
      />
      <p :if={@facts.failed} id="regent-next-unavailable" class="regent-status">
        REGENT figures are unavailable right now.
      </p>
      <div :if={@facts.ok?} class="regent-next-layout">
        <.deposit_allocation facts={@facts.result} />
        <.next_split facts={@facts.result} />
        <.emissions facts={@facts.result} />
        <.deposits_by_source facts={@facts.result} />
        <.memestock_sources
          facts={@facts.result}
          base_lane={@base_lane}
          robinhood_lane={@robinhood_lane}
        />
        <section
          id="regent-next-yours"
          class="regent-next-card"
          aria-labelledby="regent-next-yours-title"
        >
          <header class="regent-next-card__head">
            <h2 id="regent-next-yours-title">Your rewards</h2>
          </header>
          <p>
            Stake, unstake, claim or compound from your own wallet. Every step needs your signature.
          </p>
          <p class="regent-next-muted">
            Your USDC and REGENT rewards are not shown here. They are on the staking page.
          </p>
          <.link class="regent-next-link" navigate="/stake">See your rewards on Stake</.link>
        </section>
      </div>
      <dl :if={@facts.ok?} id="regent-next-supply" class="regent-figures">
        <div>
          <dt>REGENT staked</dt><dd>
            <TokenDisplay.amount amount={@facts.result.total_staked} unit="REGENT" />
          </dd>
        </div>
        <div>
          <dt>Circulating REGENT</dt><dd>
            <TokenDisplay.amount amount={@facts.result.circulating_supply} unit="REGENT" />
          </dd>
        </div>
        <div>
          <dt>Circulating market cap</dt><dd>{market_cap(@facts.result)}</dd>
        </div>
        <div>
          <dt>Total REGENT</dt><dd>
            <TokenDisplay.amount amount={@facts.result.total_supply} unit="REGENT" />
          </dd>
        </div>
      </dl>
      <section class="fact-page__section" aria-labelledby="regent-next-products">
        <h2 id="regent-next-products">Revenue</h2>
        <table class="fact-table">
          <thead>
            <tr>
              <th scope="col">Product</th><th scope="col">Pays in</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{product, streams} <- @revenue_sources}>
              <th scope="row">{product}</th>
              <td data-label="Pays in">
                <span :for={stream <- streams} class="regent-stream">{stream}</span>
              </td>
            </tr>
          </tbody>
        </table>
        <p>
          Revstake's 1% collected in REGENT reaches REGENT staking as REGENT; its launch-token fees go to the Regent Safe. The 2% each token's staking sends to Regent also goes to the Safe when it is in launch tokens or paired tokens. Robinhood's REGENT stakers' fee, in USDG, is held on Robinhood Chain until the transfer to Base is set up.
        </p>
      </section>
      <.circulating :if={@facts.ok?} facts={@facts.result} />
      <.contracts :if={@facts.ok?} facts={@facts.result} />
    </div>
    """
  end

  defp circulating(assigns) do
    ~H"""
    <section class="fact-page__section" aria-labelledby="regent-circulating">
      <h2 id="regent-circulating">Circulating supply</h2>
      <p :if={@facts.staked_share_bps != :unavailable} id="regent-staked-share">
        <strong class="fact-page__hi">{percent(@facts.staked_share_bps)}</strong>
        of circulating REGENT is staked.
      </p>
      <div :if={@facts.staked_share_bps != :unavailable} class="regent-share" aria-hidden="true">
        <span style={"width: #{percent(@facts.staked_share_bps)}"}></span>
      </div>
      <table class="fact-table">
        <thead>
          <tr>
            <th scope="col">Not circulating</th><th scope="col" class="fact-table__amount">Amount</th><th scope="col">
              When it circulates
            </th>
          </tr>
        </thead>
        <tbody>
          <tr :for={h <- holdings(@facts)}>
            <th scope="row">
              <a
                href={"https://basescan.org/address/#{h.address}"}
                target="_blank"
                rel="noopener noreferrer"
              >{h.name}</a>
            </th>
            <td data-label="Amount" class="fact-table__amount">
              <TokenDisplay.amount amount={h.amount} unit="REGENT" />
            </td>
            <td data-label="When it circulates">{h.release}</td>
          </tr>
        </tbody>
      </table>
      <p>
        Circulating REGENT is the total less these four. Read at Base block {Amounts.grouped(
          Integer.to_string(@facts.block_number)
        )}.
      </p>
    </section>
    """
  end

  defp contracts(assigns) do
    ~H"""
    <details class="fact-more">
      <summary>Show details</summary>
      <dl class="fact-more__body regent-contracts">
        <dt>REGENT token</dt>
        <dd>
          <a
            href={"https://basescan.org/token/#{@facts.token_address}"}
            target="_blank"
            rel="noopener noreferrer"
          >{@facts.token_address}</a>
        </dd>
        <dt>Staking contract</dt>
        <dd>
          <a
            href={"https://basescan.org/address/#{@facts.staking_address}"}
            target="_blank"
            rel="noopener noreferrer"
          >{@facts.staking_address}</a>
        </dd>
        <dt>Updated</dt>
        <dd>Figures are read from Base every five minutes.</dd>
      </dl>
    </details>
    """
  end

  defp holdings(f),
    do: [
      %{
        name: "Clanker vault",
        address: f.clanker_vault.address,
        amount: f.clanker_vault.amount,
        release:
          "Locked until #{day(f.clanker_vault.locked_until)}, then released gradually until #{day(f.clanker_vault.vested_by)}."
      },
      %{
        name: "Regent treasury",
        address: f.treasury.address,
        amount: f.treasury.amount,
        release: "Held by Regent. No release date."
      },
      %{
        name: "Animata redeemer",
        address: f.animata_redeemer.address,
        amount: f.animata_redeemer.amount,
        release:
          "As Animata I and II holders redeem: 5 million REGENT per token, over seven days."
      },
      %{
        name: "Staking rewards",
        address: f.reward_inventory.address,
        amount: f.reward_inventory.amount,
        release: "Paid to stakers as REGENT emissions."
      }
    ]

  defp day(%DateTime{} = at), do: Calendar.strftime(at, "%-d %b %Y")
  defp market_cap(%{price_usd: :unavailable}), do: "Unavailable"

  defp market_cap(%{price_usd: p, circulating_supply: c}),
    do: p |> Decimal.new() |> Decimal.mult(Decimal.new(c)) |> UsdValue.dollars()

  defp percent(bps), do: "#{bps |> Decimal.new() |> Decimal.div(100) |> Decimal.round(2)}%"

  defp deposit_allocation(assigns) do
    f = assigns.facts

    assigns =
      assign(assigns,
        block: grouped(f.block_number),
        parts: parts(f.usdc_received_lifetime, f.usdc_credited_lifetime, f.usdc_treasury_lifetime)
      )

    ~H"""
    <.card id="regent-next-allocation" title="Where the USDC went" status="Since staking opened">
      <p class="regent-next-lead">
        Every USDC deposit is split when it arrives. Only the stakers' part is staking rewards.
      </p>
      <dl class="regent-next-figures">
        <div>
          <dt>Received</dt><dd>{usdc(@facts.usdc_received_lifetime)}</dd>
          <dd class="regent-next-figures__note">Every deposit into REGENT staking.</dd>
        </div>
        <div>
          <dt>Credited to stakers</dt>
          <dd class="regent-next-figures__stakers">{usdc(@facts.usdc_credited_lifetime)}</dd>
          <dd class="regent-next-figures__note">
            Shared by everyone staked when each deposit arrived.
          </dd>
        </div>
        <div>
          <dt>To Regent's treasury</dt><dd>{usdc(@facts.usdc_treasury_lifetime)}</dd>
          <dd class="regent-next-figures__note">Received less what was credited to stakers.</dd>
        </div>
      </dl>
      <.split_bar :if={@parts} id="regent-next-allocation" parts={@parts} />
      <p class="regent-next-source">
        Received and credited read from the staking contract at Base block {@block}; the treasury figure is worked out from them.
      </p>
    </.card>
    """
  end

  defp deposits_by_source(%{facts: %{deposits_7d: :unavailable}} = assigns) do
    ~H"""
    <.card id="regent-next-sources" title="The last seven days, by source">
      <p class="regent-next-muted">
        Unavailable: the deposit history could not be read just now. The totals above still stand.
      </p>
    </.card>
    """
  end

  defp deposits_by_source(assigns) do
    d = assigns.facts.deposits_7d

    assigns =
      assign(assigns,
        deposits: d,
        from: grouped(d.from_block),
        to: grouped(d.to_block),
        parts: parts(d.total.received, d.total.stakers, d.total.treasury)
      )

    ~H"""
    <.card id="regent-next-sources" title="The last seven days, by source" status="USDC only">
      <p class="regent-next-lead">
        {if @deposits.count == 1, do: "One deposit", else: "#{grouped(@deposits.count)} deposits"} recorded in the last seven days: blocks {@from} to {@to}.
      </p>
      <table class="regent-next-table">
        <thead>
          <tr>
            <th scope="col">Source</th>
            <th scope="col" class="regent-next-table__amount">Received</th>
            <th scope="col" class="regent-next-table__amount">To stakers</th>
            <th scope="col" class="regent-next-table__amount">To treasury</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{src, alloc} <- @deposits.sources}>
            <th scope="row">{elem(source_copy(src), 0)}<small>{elem(source_copy(src), 1)}</small></th>
            <.amount_cells alloc={alloc} />
          </tr>
        </tbody>
        <tfoot>
          <tr>
            <th scope="row">All deposits</th><.amount_cells alloc={@deposits.total} />
          </tr>
        </tfoot>
      </table>
      <.split_bar :if={@parts} id="regent-next-sources" parts={@parts} />
      <p class="regent-next-source">
        Each deposit's split as the staking contract recorded it, added up from its own records at
        Base block {@to}. The window is counted in blocks, not clock time. A source is named only
        from the tag its depositor recorded.
      </p>
    </.card>
    """
  end

  defp amount_cells(assigns) do
    ~H"""
    <td data-label="Received" class="regent-next-table__amount">{usdc(@alloc.received)}</td>
    <td data-label="To stakers" class="regent-next-table__amount">{usdc(@alloc.stakers)}</td>
    <td data-label="To treasury" class="regent-next-table__amount">{usdc(@alloc.treasury)}</td>
    """
  end

  defp next_split(%{facts: %{staked_denominator_share: :unavailable}} = assigns) do
    ~H"""
    <.card id="regent-next-split" title="How the next deposit splits">
      <p>Stakers share the USDC paid into staking. Each staker's cut is their share of all REGENT.</p>
      <p class="regent-next-muted">
        Unavailable: the staking contract's count of all REGENT could not be read.
      </p>
    </.card>
    """
  end

  defp next_split(assigns) do
    s = assigns.facts.staked_denominator_share

    assigns =
      assign(assigns,
        block: grouped(assigns.facts.block_number),
        staked: share_percent(s),
        parts: [
          %{key: :stakers, label: "Stakers", share: s},
          %{key: :treasury, label: "Regent's treasury", share: Decimal.sub(1, s)}
        ]
      )

    ~H"""
    <.card id="regent-next-split" title="How the next deposit splits" status="Right now">
      <p>Stakers share the USDC paid into staking. Each staker's cut is their share of all REGENT.</p>
      <p>
        <TokenDisplay.amount amount={@facts.total_staked} unit="REGENT" /> is staked, of the
        <TokenDisplay.amount amount={@facts.revenue_share_denominator} unit="REGENT" /> the staking
        contract counts as all REGENT. So the next deposit would go {@staked} to stakers and the
        rest to Regent's treasury.
      </p>
      <.split_bar id="regent-next-split" parts={@parts} />
      <p class="regent-next-source">
        Worked out from the stake read at Base block {@block}. This is a share of all REGENT, not of
        circulating REGENT, and it moves whenever anyone stakes or unstakes.
      </p>
    </.card>
    """
  end

  defp memestock_sources(assigns) do
    assigns =
      assign(assigns,
        base_rate: FeeSchedule.lane(:base, :v2, :regent).rate,
        robinhood_rate: FeeSchedule.lane(:robinhood, :v2, :regent).rate,
        base_7d: source_received(assigns.facts, :memestock_base),
        robinhood_7d: source_received(assigns.facts, :robinhood)
      )

    ~H"""
    <.card id="regent-next-memestock" title="Memestock's share, chain by chain">
      <p class="regent-next-lead">
        Every Memestock trade pays a share of its stock amount for REGENT stakers. Each chain's share
        moves through its own stages, in its own asset.
      </p>
      <div class="regent-next-lanes">
        <section class="regent-next-lane" aria-labelledby="regent-next-lane-base">
          <h3 id="regent-next-lane-base">On Base</h3>
          <ol class="regent-next-stages">
            <li>
              <strong>Charged on each trade</strong>
              <span>{@base_rate} of the stock amount, before fees, waits in the pool as the stock.</span>
              <.lane_line :let={l} lane={@base_lane}>
                <.stocks label="Waiting now" amounts={l.waiting} none="Nothing waiting now." />
              </.lane_line>
            </li>
            <li>
              <strong>Swapped to USDC and paid into REGENT staking</strong>
              <span>Regent's settling wallet does both in one step.</span>
              <.lane_line :let={l} lane={@base_lane}>
                <.stocks
                  label="Swapped so far"
                  amounts={l.converted}
                  none="Nothing swapped yet."
                  dollars={usdc(l.paid_usdc)}
                />
              </.lane_line>
              <.seven_day amount={@base_7d} />
            </li>
          </ol>
        </section>
        <section class="regent-next-lane" aria-labelledby="regent-next-lane-robinhood">
          <h3 id="regent-next-lane-robinhood">On Robinhood Chain</h3>
          <ol class="regent-next-stages">
            <li>
              <strong>Charged on each trade</strong>
              <span>{@robinhood_rate} of the stock amount, before fees, waits in the pool as the stock.</span>
              <.lane_line :let={l} lane={@robinhood_lane}>
                <.stocks label="Waiting now" amounts={l.waiting} none="Nothing waiting now." />
              </.lane_line>
            </li>
            <li>
              <strong>Swapped to USDG, held on Robinhood Chain</strong>
              <span>It is held there as USDG until it moves to Base, and is not added to any USDC figure on this page.</span>
              <.lane_line :let={l} lane={@robinhood_lane}>
                <.stocks
                  label="Swapped so far"
                  amounts={l.converted}
                  none="Nothing swapped yet."
                  dollars={"#{dollars(l.collected_usdg)} USDG"}
                />
              </.lane_line>
              <.lane_line :let={l} lane={@robinhood_lane}>
                Held now: {dollars(l.held_usdg)} USDG.
              </.lane_line>
            </li>
            <li>
              <strong>Moved to Base</strong>
              <.lane_line :let={l} lane={@robinhood_lane}>
                {if l.bridge == :not_set_up,
                  do: "Not set up yet.",
                  else:
                    "Sent so far: #{dollars(l.bridge.sent_usdg)} USDG. Arrived, waiting to be paid in: #{usdc(l.bridge.arrived_usdc)}."}
              </.lane_line>
            </li>
            <li>
              <strong>Paid into REGENT staking</strong>
              <.lane_line :let={l} lane={@robinhood_lane}>
                {if l.bridge == :not_set_up,
                  do: "Nothing paid in yet.",
                  else: "Paid in so far: #{usdc(l.bridge.paid_usdc)}."}
              </.lane_line>
              <.seven_day amount={@robinhood_7d} />
            </li>
          </ol>
        </section>
      </div>
      <p class="regent-next-source">
        Rates from the fee schedule every Memestock launch uses. Amounts paid in over seven days
        read from the staking contract's records at Base block {grouped(@facts.block_number)}. {lane_blocks(
          @base_lane,
          @robinhood_lane
        )}
      </p>
    </.card>
    """
  end

  defp seven_day(assigns) do
    ~H"""
    <span :if={@amount}>{usdc(@amount)} paid in over the last seven days.</span>
    <span :if={!@amount} class="regent-next-muted">Unavailable: the deposit history could not be read just now.</span>
    """
  end

  defp lane_line(assigns) do
    ~H"""
    <span :if={@lane.loading} class="regent-next-muted">Reading the chain…</span>
    <span :if={@lane.failed} class="regent-next-muted">Unavailable just now.</span>
    <span :if={@lane.ok? && @lane.result}>{render_slot(@inner_block, @lane.result)}</span>
    <span :if={@lane.ok? && !@lane.result} class="regent-next-muted">Memestock isn’t running on this chain yet.</span>
    """
  end

  defp stocks(%{amounts: []} = assigns), do: ~H"{@none}"

  defp stocks(assigns) do
    ~H"""
    {@label}:
    <%= for {s, i} <- Enum.with_index(@amounts) do %>
      {if i > 0, do: ", "}<TokenDisplay.tokens amount={s.amount} unit={s.symbol} />
    <% end %>
    {if @dollars, do: ", for #{@dollars}"}.
    """
  end

  defp lane_blocks(%{ok?: true, result: %{block: b}}, %{ok?: true, result: %{block: rh}}),
    do: "Stage amounts read at Base block #{grouped(b)} and Robinhood Chain block #{grouped(rh)}."

  defp lane_blocks(%{ok?: true, result: %{block: b}}, _),
    do: "Stage amounts on Base read at block #{grouped(b)}."

  defp lane_blocks(_, %{ok?: true, result: %{block: rh}}),
    do: "Stage amounts on Robinhood Chain read at block #{grouped(rh)}."

  defp lane_blocks(_, _), do: nil

  defp emissions(assigns) do
    ~H"""
    <.card id="regent-next-emissions" title="REGENT emissions" status="Paid in REGENT">
      <p>
        Currently <strong>{@facts.emission_apr_percent}%</strong>
        a year, paid in REGENT while the reward supply lasts. The rate can change.
      </p>
      <dl class="regent-next-rows">
        <div>
          <dt>Reward supply left</dt>
          <dd><TokenDisplay.amount amount={@facts.reward_inventory.amount} unit="REGENT" /></dd>
        </div>
      </dl>
      <p class="regent-next-source">
        Read from the staking contract at Base block {grouped(@facts.block_number)}. Emissions are a separate stream
        from the USDC above and are never added to it.
      </p>
    </.card>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :status, :string, default: nil
  slot :inner_block, required: true

  defp card(assigns) do
    ~H"""
    <section id={@id} class="regent-next-card" aria-labelledby={"#{@id}-title"}>
      <header class="regent-next-card__head">
        <h2 id={"#{@id}-title"}>{@title}</h2>
        <Regent.Primitives.status :if={@status}>{@status}</Regent.Primitives.status>
      </header>
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp split_bar(assigns) do
    ~H"""
    <div class="regent-next-split">
      <div class="regent-next-bar" aria-hidden="true">
        <span
          :for={p <- @parts}
          :if={Decimal.gt?(p.share, 0)}
          class={"regent-next-bar__part regent-next-bar__part--#{p.key}"}
          style={"width: #{width(p.share)}%"}
        ></span>
      </div>
      <ul class="regent-next-legend">
        <li :for={p <- @parts} class={"regent-next-legend__#{p.key}"}>
          {p.label} <strong>{share_percent(p.share)}</strong>
        </li>
      </ul>
    </div>
    """
  end

  defp parts(received, stakers, treasury) do
    whole = Decimal.new(received)

    if Decimal.gt?(whole, 0) do
      [
        %{key: :stakers, label: "Stakers", share: Decimal.div(Decimal.new(stakers), whole)},
        %{
          key: :treasury,
          label: "Regent's treasury",
          share: Decimal.div(Decimal.new(treasury), whole)
        }
      ]
    end
  end

  defp source_received(%{deposits_7d: %{sources: sources}}, src),
    do: sources |> Map.new() |> Map.fetch!(src) |> Map.fetch!(:received)

  defp source_received(_, _), do: nil
  defp source_copy({:tag, text}), do: {"Labelled “#{text}”", "Labelled by whoever sent it."}
  defp source_copy(key), do: Map.fetch!(@sources, key)
  defp usdc(amount), do: "#{dollars(amount)} USDC"
  defp dollars(amount), do: amount |> Decimal.new() |> RegentFormat.amount()

  defp share_percent(f),
    do:
      (f
       |> Decimal.mult(100)
       |> Decimal.round(2)
       |> Decimal.normalize()
       |> Decimal.to_string(:normal)) <> "%"

  defp width(s),
    do:
      s
      |> Decimal.mult(100)
      |> Decimal.max(Decimal.new("0.5"))
      |> Decimal.round(2)
      |> Decimal.to_string(:normal)

  defp grouped(n), do: Amounts.grouped(Integer.to_string(n))
end
