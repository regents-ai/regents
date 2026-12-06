defmodule RegentsWeb.Autolaunch.Components.RegentNext do
  @moduledoc false
  use Phoenix.Component

  alias Regents.Autolaunch.Stocks.{Amounts, FeeSchedule}
  alias RegentsWeb.Autolaunch.TokenDisplay

  @sources %{
    memestock_base: {"Memestock trades on Base", "The stock-side share, swapped to USDC."},
    token_splitters:
      {"Regent's 2% of token staking rewards",
       "The USDC part of Memestock and Revstake staking rewards. Recorded with the token's address."},
    robinhood:
      {"Memestock trades on Robinhood Chain", "Arrives once the transfer to Base is set up."},
    unattributed: {"Unattributed", "Recorded without a source this page can read."}
  }

  attr :facts, :map, required: true

  def deposit_allocation(assigns) do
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
          <dt>Received</dt><dd>{usdc(@facts.usdc_received_lifetime)}</dd><dd class="regent-next-figures__note">
            Every deposit into REGENT staking.
          </dd>
        </div>
        <div>
          <dt>Credited to stakers</dt><dd class="regent-next-figures__stakers">
            {usdc(@facts.usdc_credited_lifetime)}
          </dd><dd class="regent-next-figures__note">
            Shared by everyone staked when each deposit arrived.
          </dd>
        </div>
        <div>
          <dt>To Regent's treasury</dt><dd>{usdc(@facts.usdc_treasury_lifetime)}</dd><dd class="regent-next-figures__note">
            Received less what was credited to stakers.
          </dd>
        </div>
      </dl>
      <.split_bar :if={@parts} id="regent-next-allocation" parts={@parts} />
      <p class="regent-next-source">
        Received and credited read from the staking contract at Base block {@block}; the treasury figure is worked out from them.
      </p>
    </.card>
    """
  end

  attr :facts, :map, required: true

  def deposits_by_source(%{facts: %{deposits_7d: :unavailable}} = assigns) do
    ~H"""
    <.card id="regent-next-sources" title="The last seven days, by source">
      <p class="regent-next-muted">
        Unavailable: the deposit history could not be read just now. The totals above still stand.
      </p>
    </.card>
    """
  end

  def deposits_by_source(assigns) do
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

  attr :facts, :map, required: true

  def next_split(%{facts: %{staked_denominator_share: :unavailable}} = assigns) do
    ~H"""
    <.card id="regent-next-split" title="How the next deposit splits">
      <p>Stakers share the USDC paid into staking. Each staker's cut is their share of all REGENT.</p>
      <p class="regent-next-muted">
        Unavailable: the staking contract's count of all REGENT could not be read.
      </p>
    </.card>
    """
  end

  def next_split(assigns) do
    s = assigns.facts.staked_denominator_share

    assigns =
      assign(assigns,
        block: grouped(assigns.facts.block_number),
        staked: percent(s),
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

  attr :facts, :map, required: true
  attr :base_lane, Phoenix.LiveView.AsyncResult, required: true
  attr :robinhood_lane, Phoenix.LiveView.AsyncResult, required: true

  def memestock_sources(assigns) do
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

  attr :label, :string, required: true
  attr :amounts, :list, required: true
  attr :none, :string, required: true
  attr :dollars, :string, default: nil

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

  attr :facts, :map, required: true

  def emissions(assigns) do
    ~H"""
    <.card id="regent-next-emissions" title="REGENT emissions" status="Paid in REGENT">
      <p>
        Currently <strong>{@facts.emission_apr_percent}%</strong>
        a year, paid in REGENT while the reward supply lasts. The rate can change.
      </p>
      <dl class="regent-next-rows">
        <div>
          <dt>Reward supply left</dt><dd>
            <TokenDisplay.amount amount={@facts.reward_inventory.amount} unit="REGENT" />
          </dd>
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
          {p.label} <strong>{percent(p.share)}</strong>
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

  defp percent(f),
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
