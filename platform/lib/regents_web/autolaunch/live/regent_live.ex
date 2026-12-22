defmodule RegentsWeb.Autolaunch.RegentLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [spend_page_read: 1, wallet_auth: 1]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.{Lab, MemestockLanes, Pool, RegentFacts}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.FeeSchedule
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.BoundedTask
  alias RegentsWeb.Autolaunch.{BreakUiFixtures, Paths, PublicDocuments, TokenDisplay, UsdValue}
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers

  @shown [filter: [auction: [hidden: false]]]
  @concurrency 4
  @read_timeout Application.compile_env!(:regents, :convert_read_timeout)
  @sources_page_size 25
  @convert_page_size 25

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

  def mount(params, _session, socket) do
    tab = tab_from_socket(socket)
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign(PublicDocuments.page(path_for(tab)))
       |> assign(
         active_tab: tab,
         local_lab?: Lab.test_chain?(),
         revenue_sources: @revenue_sources,
         sources_limit: @sources_page_size,
         convert_limits: %{},
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.regent(break_mode))}
    else
      {:ok,
       socket
       |> assign(PublicDocuments.page(path_for(tab)))
       |> assign(
         active_tab: tab,
         local_lab?: Lab.test_chain?(),
         revenue_sources: @revenue_sources,
         facts: %AsyncResult{},
         base_lane: %AsyncResult{},
         robinhood_lane: %AsyncResult{},
         overview_loaded?: false,
         convert_base: %AsyncResult{},
         convert_robinhood: %AsyncResult{},
         convert_base_names: nil,
         convert_robinhood_names: nil,
         convert_loaded?: false,
         sources_limit: @sources_page_size,
         convert_limits: %{},
         break_ui_mode: :demo
       )
       |> ensure_tab_loaded(tab)}
    end
  end

  def handle_params(params, _uri, socket) do
    tab = tab_from_socket(socket)
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    if BreakUiFixtures.active?(break_mode) do
      socket =
        socket
        |> assign(active_tab: tab)
        |> assign(PublicDocuments.page(path_for(tab)))
        |> maybe_apply_regent_break_mode(break_mode)

      {:noreply, socket}
    else
      {:noreply,
       socket
       |> assign(active_tab: tab)
       |> assign(PublicDocuments.page(path_for(tab)))
       |> ensure_tab_loaded(tab)}
    end
  end

  defp maybe_apply_regent_break_mode(socket, break_mode) do
    if break_mode != socket.assigns[:break_ui_mode] do
      socket |> assign(break_ui_mode: break_mode) |> assign(BreakUiFixtures.regent(break_mode))
    else
      socket
    end
  end

  def handle_event("switch_tab", %{"tab" => tab}, socket) do
    target = if tab == "convert", do: :convert, else: :regent

    if connected?(socket) do
      {:noreply, push_patch(socket, to: path_for(target))}
    else
      {:noreply,
       socket
       |> assign(active_tab: target)
       |> assign(PublicDocuments.page(path_for(target)))
       |> ensure_tab_loaded(target)}
    end
  end

  def handle_event("reload", _, socket) do
    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]) do
      {:noreply, socket}
    else
      if spend_page_read(socket) == :ok,
        do: {:noreply, load_converter(socket, false)},
        else: {:noreply, socket}
    end
  end

  def handle_event("show_more_sources", _, socket) do
    limit = Map.get(socket.assigns, :sources_limit, @sources_page_size)
    {:noreply, assign(socket, :sources_limit, limit + @sources_page_size)}
  end

  def handle_event("show_more_convert", %{"chain" => id}, socket) when is_binary(id) do
    limits =
      Map.update(
        socket.assigns[:convert_limits] || %{},
        id,
        @convert_page_size * 2,
        &(&1 + @convert_page_size)
      )

    {:noreply, assign(socket, :convert_limits, limits)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_info(:reload_pool, socket), do: {:noreply, load_converter(socket, false)}
  def handle_info(_, socket), do: {:noreply, socket}

  defp ensure_tab_loaded(%{assigns: %{overview_loaded?: false}} = socket, :regent) do
    socket
    |> assign(overview_loaded?: true)
    |> assign_ok(:facts, &RegentFacts.read/0)
    |> assign_ok(:base_lane, &MemestockLanes.base/0)
    |> assign_ok(:robinhood_lane, &MemestockLanes.robinhood/0)
  end

  defp ensure_tab_loaded(%{assigns: %{convert_loaded?: false}} = socket, :convert) do
    socket
    |> assign(convert_loaded?: true)
    |> load_converter(true)
  end

  defp ensure_tab_loaded(socket, _tab), do: socket

  defp tab_from_socket(%{assigns: %{live_action: :convert}}), do: :convert
  defp tab_from_socket(_), do: :regent

  defp path_for(:convert), do: "/autolaunch/convert"
  defp path_for(:regent), do: "/autolaunch/regent"

  defp assign_ok(s, k, fun),
    do: assign_async(s, k, fn -> with {:ok, v} <- fun.(), do: {:ok, %{k => v}} end)

  def render(assigns) do
    active_tab =
      assigns[:active_tab] || if(assigns[:live_action] == :convert, do: :convert, else: :regent)

    if active_tab == :convert do
      render_convert(assign(assigns, active_tab: :convert))
    else
      render_overview(assign(assigns, active_tab: :regent))
    end
  end

  defp render_overview(assigns) do
    assigns =
      assign(assigns, :sources_limit, Map.get(assigns, :sources_limit, @sources_page_size))

    ~H"""
    <div class="fact-page regent-next">
      <header class="autolaunch-heading">
        <h1>REGENT</h1>
      </header>
      <.regent_tabs active={:regent} />
      <p :if={@local_lab?} id="regent-next-scope" class="regent-scope" role="note">
        Public Base mainnet data and links. The test REGENT on this fork is separate and is not bought, staked or redeemed here.
      </p>
      <nav class="regent-links" aria-describedby={if @local_lab?, do: "regent-next-scope"}>
        <.ext
          id="regent-next-buy"
          class="rg-button rg-button--primary"
          href={AutolaunchHelpers.regent_buy()}
        >
          <span class="rg-button__label">Buy REGENT</span>
        </.ext>
        <.link class="rg-button rg-button--secondary" id="regent-next-stake" navigate="/stake">Stake REGENT</.link>
        <.ext
          id="regent-next-chart"
          class="rg-button rg-button--secondary"
          href={AutolaunchHelpers.regent_chart()}
        >
          View REGENT Chart
        </.ext>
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
        <.deposits_by_source
          facts={@facts.result}
          limit={@sources_limit}
        />
        <.memestock_sources
          facts={@facts.result}
          base_lane={@base_lane}
          robinhood_lane={@robinhood_lane}
        />
        <.card id="regent-next-yours" title="Your rewards">
          <p>
            Stake, unstake, claim or compound from your own wallet. Every step needs your signature.
          </p>
          <p class="regent-next-muted">
            Your USDC and REGENT rewards are not shown here. They are on the staking page.
          </p>
          <.link class="regent-next-link" navigate="/stake">See your rewards on Stake</.link>
        </.card>
      </div>
      <dl :if={@facts.ok?} id="regent-next-supply" class="regent-figures">
        <div :for={{label, val} <- supply_rows(@facts.result)}>
          <dt>{label}</dt>
          <dd>
            <TokenDisplay.amount :if={is_tuple(val)} amount={elem(val, 1)} unit="REGENT" />
            <span :if={is_binary(val)}>{val}</span>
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
              <td data-label="Pays in"><span :for={s <- streams} class="regent-stream">{s}</span></td>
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
        <span style={"width: #{clamped_percent(@facts.staked_share_bps)}"}></span>
      </div>
      <div class="fact-table__scroll">
        <table class="fact-table">
          <thead>
            <tr>
              <th scope="col">Not circulating</th>
              <th scope="col" class="fact-table__amount">Amount</th>
              <th scope="col">When it circulates</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={h <- holdings(@facts)}>
              <th scope="row">
                <.ext href={"https://basescan.org/address/#{h.address}"}>{h.name}</.ext>
              </th>
              <td data-label="Amount" class="fact-table__amount">
                <TokenDisplay.amount amount={h.amount} unit="REGENT" />
              </td>
              <td data-label="When it circulates">{h.release}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p>
        Circulating REGENT is the total less these four. Read at Base block {grouped(
          @facts.block_number
        )}.
      </p>
    </section>
    """
  end

  defp contracts(assigns) do
    ~H"""
    <details
      id="regent-contracts-details"
      class="fact-more"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary>Show details</summary>
      <dl class="fact-more__body regent-contracts">
        <%= for {label, path, addr} <- [{"REGENT token", "token", @facts.token_address}, {"Staking contract", "address", @facts.staking_address}] do %>
          <dt>{label}</dt>
          <dd>
            <.ext href={"https://basescan.org/#{path}/#{addr}"}>{addr}</.ext>
          </dd>
        <% end %>
        <dt>Updated</dt><dd>Figures are read from Base every five minutes.</dd>
      </dl>
    </details>
    """
  end

  defp deposit_allocation(assigns) do
    f = assigns.facts

    assigns =
      assign(assigns,
        block: grouped(f.block_number),
        parts:
          parts(f.usdc_received_lifetime, f.usdc_credited_lifetime, f.usdc_treasury_lifetime),
        rows: [
          {"Received", usdc(f.usdc_received_lifetime), nil, "Every deposit into REGENT staking."},
          {"Credited to stakers", usdc(f.usdc_credited_lifetime), "regent-next-figures__stakers",
           "Shared by everyone staked when each deposit arrived."},
          {"To Regent's treasury", usdc(f.usdc_treasury_lifetime), nil,
           "Received less what was credited to stakers."}
        ]
      )

    ~H"""
    <.card id="regent-next-allocation" title="Where the USDC went" status="Since staking opened">
      <p class="regent-next-lead">
        Every USDC deposit is split when it arrives. Only the stakers' part is staking rewards.
      </p>
      <dl class="regent-next-figures">
        <div :for={{dt, val, cls, note} <- @rows}>
          <dt>{dt}</dt><dd class={cls}>{val}</dd><dd class="regent-next-figures__note">{note}</dd>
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
    limit = Map.get(assigns, :limit, @sources_page_size)
    visible_sources = Enum.take(d.sources, limit)
    total_sources = length(d.sources)

    assigns =
      assign(assigns,
        deposits: d,
        visible_sources: visible_sources,
        total_sources: total_sources,
        from: grouped(d.from_block),
        to: grouped(d.to_block),
        parts: parts(d.total.received, d.total.stakers, d.total.treasury)
      )

    ~H"""
    <.card id="regent-next-sources" title="The last seven days, by source" status="USDC only">
      <p class="regent-next-lead">
        {if @deposits.count == 1, do: "One deposit", else: "#{grouped(@deposits.count)} deposits"} recorded in the last seven days: blocks {@from} to {@to}.
      </p>
      <div class="regent-next-table__scroll">
        <table class="regent-next-table">
          <thead>
            <tr>
              <th scope="col">Source</th>
              <th
                :for={h <- ["Received", "To stakers", "To treasury"]}
                scope="col"
                class="regent-next-table__amount"
              >
                {h}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{src, alloc} <- @visible_sources}>
              <th scope="row">
                {elem(source_copy(src), 0)}<small>{elem(source_copy(src), 1)}</small>
              </th>
              <.amount_cells alloc={alloc} />
            </tr>
          </tbody>
          <tfoot>
            <tr>
              <th scope="row">All deposits</th><.amount_cells alloc={@deposits.total} />
            </tr>
          </tfoot>
        </table>
      </div>
      <div :if={@total_sources > length(@visible_sources)} class="market-list__more">
        <p class="regent-next-muted">
          Showing 1–{grouped(length(@visible_sources))} of {grouped(@total_sources)} {AutolaunchHelpers.pluralize(
            @total_sources,
            "source",
            "sources"
          )}.
        </p>
        <Regent.Primitives.button type="button" variant="secondary" phx-click="show_more_sources">
          Show more sources
        </Regent.Primitives.button>
      </div>
      <.split_bar :if={@parts} id="regent-next-sources" parts={@parts} />
      <p class="regent-next-source">
        Each deposit's split as the staking contract recorded it, added up from its own records at Base block {@to}. The window is counted in blocks, not clock time. A source is named only from the tag its depositor recorded.
      </p>
    </.card>
    """
  end

  defp amount_cells(assigns) do
    ~H"""
    <td
      :for={
        {lbl, k} <- [{"Received", :received}, {"To stakers", :stakers}, {"To treasury", :treasury}]
      }
      data-label={lbl}
      class="regent-next-table__amount"
    >
      {usdc(Map.fetch!(@alloc, k))}
    </td>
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
    {s, treasury} = split_shares(assigns.facts.staked_denominator_share)

    assigns =
      assign(assigns,
        block: grouped(assigns.facts.block_number),
        staked: share_percent(s),
        parts: [
          %{key: :stakers, label: "Stakers", share: s},
          %{key: :treasury, label: "Regent's treasury", share: treasury}
        ]
      )

    ~H"""
    <.card id="regent-next-split" title="How the next deposit splits" status="Right now">
      <p>Stakers share the USDC paid into staking. Each staker's cut is their share of all REGENT.</p>
      <p>
        <TokenDisplay.amount amount={@facts.total_staked} unit="REGENT" /> is staked, of the
        <TokenDisplay.amount amount={@facts.revenue_share_denominator} unit="REGENT" /> the staking
        contract counts as all REGENT. So the next deposit would go {@staked} to stakers and the rest to Regent's treasury.
      </p>
      <.split_bar id="regent-next-split" parts={@parts} />
      <p class="regent-next-source">
        Worked out from the stake read at Base block {@block}. This is a share of all REGENT, not of circulating REGENT, and it moves whenever anyone stakes or unstakes.
      </p>
    </.card>
    """
  end

  defp memestock_sources(assigns) do
    ~H"""
    <.card id="regent-next-memestock" title="Memestock's share, chain by chain">
      <p class="regent-next-lead">
        Every Memestock trade pays a share of its stock amount for REGENT stakers. Each chain's share moves through its own stages, in its own asset.
      </p>
      <div class="regent-next-lanes">
        <.memestock_lane
          :for={
            {id, h, c, lane, src} <- [
              {"base", "On Base", :base, @base_lane, :memestock_base},
              {"robinhood", "On Robinhood Chain", :robinhood, @robinhood_lane, :robinhood}
            ]
          }
          id={id}
          heading={h}
          chain={c}
          lane={lane}
          seven_day={source_received(@facts, src)}
        />
      </div>
      <p class="regent-next-source">
        Rates from the fee schedule every Memestock launch uses. Amounts paid in over seven days read from the staking contract's records at Base block {grouped(
          @facts.block_number
        )}. {lane_blocks(@base_lane, @robinhood_lane)}
      </p>
    </.card>
    """
  end

  defp memestock_lane(assigns) do
    assigns = assign(assigns, rate: FeeSchedule.lane(assigns.chain, :v2, :regent).rate)

    ~H"""
    <section class="regent-next-lane" aria-labelledby={"regent-next-lane-#{@id}"}>
      <h3 id={"regent-next-lane-#{@id}"}>{@heading}</h3>
      <ol class="regent-next-stages">
        <li>
          <strong>Charged on each trade</strong>
          <span>{@rate} of the stock amount, before fees, waits in the pool as the stock.</span>
          <.lane_line :let={l} lane={@lane}>
            <.stocks label="Waiting now" amounts={l.waiting} none="Nothing waiting now." />
          </.lane_line>
        </li>
        <%= if @chain == :base do %>
          <li>
            <strong>Swapped to USDC and paid into REGENT staking</strong>
            <span>Regent's settling wallet does both in one step.</span>
            <.lane_line :let={l} lane={@lane}>
              <.stocks
                label="Swapped so far"
                amounts={l.converted}
                none="Nothing swapped yet."
                dollars={usdc(l.paid_usdc)}
              />
            </.lane_line>
            <.seven_day amount={@seven_day} />
          </li>
        <% else %>
          <li>
            <strong>Swapped to USDG, held on Robinhood Chain</strong>
            <span>It is held there as USDG until it moves to Base, and is not added to any USDC figure on this page.</span>
            <.lane_line :let={l} lane={@lane}>
              <.stocks
                label="Swapped so far"
                amounts={l.converted}
                none="Nothing swapped yet."
                dollars={"#{dollars(l.collected_usdg)} USDG"}
              />
            </.lane_line>
            <.lane_line :let={l} lane={@lane}>Held now: {dollars(l.held_usdg)} USDG.</.lane_line>
          </li>
          <li>
            <strong>Moved to Base</strong>
            <.lane_line :let={l} lane={@lane}>
              {if l.bridge == :not_set_up,
                do: "Not set up yet.",
                else:
                  "Sent so far: #{dollars(l.bridge.sent_usdg)} USDG. Arrived, waiting to be paid in: #{usdc(l.bridge.arrived_usdc)}."}
            </.lane_line>
          </li>
          <li>
            <strong>Paid into REGENT staking</strong>
            <.lane_line :let={l} lane={@lane}>
              {if l.bridge == :not_set_up,
                do: "Nothing paid in yet.",
                else: "Paid in so far: #{usdc(l.bridge.paid_usdc)}."}
            </.lane_line>
            <.seven_day amount={@seven_day} />
          </li>
        <% end %>
      </ol>
    </section>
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
    {shown, rest} = Enum.split(assigns.amounts, 12)
    assigns = assign(assigns, shown: shown, rest: rest)

    ~H"""
    {@label}:
    <%= for {s, i} <- Enum.with_index(@shown) do %>
      {if i > 0, do: ", "}<TokenDisplay.tokens amount={s.amount} unit={s.symbol} />
    <% end %>
    {if @rest != [], do: " (+#{grouped(length(@rest))} more)"}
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
        Currently
        <strong title={"#{@facts.emission_apr_percent}%"}>{AutolaunchHelpers.round_decimal(
          @facts.emission_apr_percent,
          2
        )}%</strong> a year, paid in REGENT while the reward supply lasts. The rate can change.
      </p>
      <dl class="regent-next-rows">
        <div>
          <dt>Reward supply left</dt><dd>
            <TokenDisplay.amount amount={@facts.reward_inventory.amount} unit="REGENT" />
          </dd>
        </div>
      </dl>
      <p class="regent-next-source">
        Read from the staking contract at Base block {grouped(@facts.block_number)}. Emissions are a separate stream from the USDC above and are never added to it.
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

  attr :href, :string, required: true
  attr :rest, :global
  slot :inner_block, required: true

  defp ext(assigns),
    do:
      ~H'<a href={@href} target="_blank" rel="noopener noreferrer" {@rest}>{render_slot(@inner_block)}</a>'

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

  defp supply_rows(f),
    do: [
      {"REGENT staked", {:tok, f.total_staked}},
      {"Circulating REGENT", {:tok, f.circulating_supply}},
      {"Circulating market cap", market_cap(f)},
      {"Total REGENT", {:tok, f.total_supply}}
    ]

  defp holdings(f) do
    for {name, item, release} <- [
          {"Clanker vault", f.clanker_vault,
           clanker_release(f.clanker_vault.locked_until, f.clanker_vault.vested_by)},
          {"Regent treasury", f.treasury, "Held by Regent. No release date."},
          {"Animata redeemer", f.animata_redeemer,
           "As Animata I and II holders redeem: 5 million REGENT per token, over seven days."},
          {"Staking rewards", f.reward_inventory, "Paid to stakers as REGENT emissions."}
        ],
        do: %{name: name, address: item.address, amount: item.amount, release: release}
  end

  defp clanker_release(locked_until, vested_by) do
    case {day(locked_until), day(vested_by)} do
      {"—", "—"} -> "Release schedule unavailable."
      {"—", v} -> "Released gradually until #{v}."
      {l, "—"} -> "Locked until #{l}."
      {l, v} -> "Locked until #{l}, then released gradually until #{v}."
    end
  end

  def clamp_share(%Decimal{} = share) do
    share
    |> Decimal.max(Decimal.new(0))
    |> Decimal.min(Decimal.new(1))
  end

  def clamp_share(share) when is_integer(share), do: share |> Decimal.new() |> clamp_share()
  def clamp_share(share) when is_float(share), do: share |> Decimal.from_float() |> clamp_share()

  def clamp_share(share) when is_binary(share) do
    case Decimal.parse(String.trim(share)) do
      {d, ""} -> clamp_share(d)
      _ -> Decimal.new(0)
    end
  end

  def clamp_share(_), do: Decimal.new(0)

  def split_shares(staked_share) do
    s = clamp_share(staked_share)
    {s, Decimal.sub(Decimal.new(1), s)}
  end

  def clamp_share_bps(bps) when is_integer(bps), do: bps |> max(0) |> min(10_000)

  def clamp_share_bps(%Decimal{} = bps) do
    bps
    |> Decimal.max(Decimal.new(0))
    |> Decimal.min(Decimal.new(10_000))
  end

  def clamp_share_bps(bps) when is_binary(bps) do
    case Decimal.parse(String.trim(bps)) do
      {d, ""} -> clamp_share_bps(d)
      _ -> 0
    end
  end

  def clamp_share_bps(_), do: 0

  def format_share_bps(bps), do: percent(bps)

  defp parts(received, stakers, treasury) do
    whole = Decimal.new(received)

    if Decimal.gt?(whole, 0) do
      stakers_share = clamp_share(Decimal.div(Decimal.new(stakers), whole))
      raw_treasury = clamp_share(Decimal.div(Decimal.new(treasury), whole))
      treasury_share = Decimal.min(raw_treasury, Decimal.sub(Decimal.new(1), stakers_share))

      [
        %{key: :stakers, label: "Stakers", share: stakers_share},
        %{key: :treasury, label: "Regent's treasury", share: treasury_share}
      ]
    end
  end

  defp day(%DateTime{} = at) do
    if AutolaunchHelpers.valid_timestamp?(at), do: Calendar.strftime(at, "%-d %b %Y"), else: "—"
  end

  defp day(_), do: "—"
  defp market_cap(%{price_usd: :unavailable}), do: "Unavailable"

  defp market_cap(%{price_usd: p, circulating_supply: c}),
    do: p |> Decimal.new() |> Decimal.mult(Decimal.new(c)) |> UsdValue.dollars()

  defp percent(bps) do
    pct =
      bps
      |> clamp_share_bps()
      |> Decimal.new()
      |> Decimal.div(100)
      |> Decimal.round(2)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
      |> AutolaunchHelpers.grouped_decimal_str()

    "#{pct}%"
  end

  defp clamped_percent(bps), do: percent(bps)

  defp source_received(%{deposits_7d: %{sources: sources}}, src) do
    case Map.get(Map.new(sources), src) do
      %{received: r} -> r
      _ -> nil
    end
  end

  defp source_received(_, _), do: nil
  defp source_copy({:tag, text}), do: {"Labelled “#{text}”", "Labelled by whoever sent it."}
  defp source_copy(key), do: Map.get(@sources, key, {"Other", "Recorded onchain."})
  defp usdc(amount), do: "#{dollars(amount)} USDC"
  defp dollars(amount), do: amount |> Decimal.new() |> RegentFormat.amount()

  def share_percent(f) do
    pct =
      f
      |> clamp_share()
      |> Decimal.mult(100)
      |> Decimal.round(2)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)

    "#{pct}%"
  end

  defp width(s) do
    s
    |> clamp_share()
    |> Decimal.mult(100)
    |> Decimal.round(2)
    |> Decimal.to_string(:normal)
  end

  defp grouped(n), do: AutolaunchHelpers.grouped_int(n)

  attr :active, :atom, required: true

  defp regent_tabs(assigns) do
    ~H"""
    <nav id="regent-tabs" class="autolaunch-tabs autolaunch-tabs--bar" aria-label="REGENT views">
      <.link patch={~p"/autolaunch/regent"} aria-current={@active == :regent && "page"}>Overview</.link>
      <.link patch={~p"/autolaunch/convert"} aria-current={@active == :convert && "page"}>Fee Converter</.link>
    </nav>
    """
  end

  defp convert_chains(assigns) do
    break_active? = BreakUiFixtures.active?(assigns[:break_ui_mode])
    base_test? = Lab.test_chain?()
    rh_test? = RobinhoodLab.test_chain?()

    [
      {"convert-base", if(base_test?, do: "Base test network", else: "Base"),
       if(base_test?, do: "test", else: "base"), assigns[:convert_base] || %AsyncResult{},
       assigns[:convert_base_names], StocksLab.configured?() or break_active?},
      {"convert-robinhood", if(rh_test?, do: "Robinhood test network", else: "Robinhood Chain"),
       if(rh_test?, do: "test", else: "robinhood"), assigns[:convert_robinhood] || %AsyncResult{},
       assigns[:convert_robinhood_names], RobinhoodLab.configured?() or break_active?}
    ]
  end

  defp render_convert(assigns) do
    auth_assigns =
      Map.update(assigns, :account_control, %{kind: :signed_out}, &(&1 || %{kind: :signed_out}))

    assigns =
      assign(assigns,
        auth: wallet_auth(auth_assigns),
        chains: convert_chains(assigns),
        convert_limits: assigns[:convert_limits] || %{}
      )

    ~H"""
    <article id="autolaunch-convert" class="autolaunch-page">
      <header class="autolaunch-heading">
        <Regent.Structure.section_bar>
          <h1 class="rg-section-bar__label">REGENT Fees</h1>
        </Regent.Structure.section_bar>
        <div>
          <Regent.Primitives.button phx-click="reload" variant="secondary">Refresh</Regent.Primitives.button>
        </div>
      </header>
      <.regent_tabs active={:convert} />
      <.convert_chain
        :for={{id, title, ac, rows, names, open?} <- @chains}
        id={id}
        title={title}
        address_chain={ac}
        rows={rows}
        pending_names={names}
        open?={open?}
        auth={@auth}
        limit={Map.get(@convert_limits, id, 25)}
      />
    </article>
    """
  end

  defp convert_chain(assigns) do
    ~H"""
    <section id={@id} class="autolaunch-convert" aria-label={@title}>
      <h2 class="autolaunch-convert__title">{@title}</h2>
      <p :if={!@open?}>Memestock launches are not open on this network yet.</p>
      <%= if @open? && @rows.loading && is_nil(@rows.result) && is_list(@pending_names) && @pending_names != [] do %>
        <p class="autolaunch-convert__muted autolaunch-convert__wallet" role="status">
          Reading converter wallet…
        </p>
        <div :for={name <- @pending_names} class="autolaunch-convert__row" aria-hidden="true">
          <h3 class="autolaunch-convert__name">
            <span class="autolaunch-convert__pending-name">{name}</span>
          </h3>
          <p class="autolaunch-convert__muted">Reading fees…</p>
        </div>
      <% end %>
      <p :if={@open? && (@rows.failed || is_nil(@pending_names)) && is_nil(@rows.result)} role="alert">
        The launches could not be read just now.
      </p>
      <p :if={
        @open? &&
          (@rows.result == [] || (@rows.loading && @pending_names == [] && is_nil(@rows.result)))
      }>
        No Memestock token has graduated yet.
      </p>
      <p :if={converter(@rows.result)} class="autolaunch-convert__muted autolaunch-convert__wallet">
        Converter wallet
        <Regent.Primitives.address
          id={"#{@id}-converter"}
          address={converter(@rows.result)}
          chain={@address_chain}
        />
      </p>
      <p
        :if={is_list(@rows.result) && @rows.result != [] && !converter(@rows.result)}
        class="autolaunch-convert__muted autolaunch-convert__wallet"
      >
        Converter wallet unavailable.
      </p>
      <% all_rows = @rows.result || [] %>
      <% visible_rows = Enum.take(all_rows, @limit) %>
      <div :for={row <- visible_rows} id={"#{row.id}-row"} class="autolaunch-convert__row">
        <h3 class="autolaunch-convert__name">
          <.link navigate={row.href} title={"#{row.name} · #{row.symbol}"}>{row.name} · {row.symbol}</.link>
        </h3>
        <p
          :if={match?({:ok, _}, row.pool)}
          class="autolaunch-convert__muted"
          title={waiting_exact(row.pool)}
        >
          {waiting(row.pool)}
        </p>
        <p :if={match?({:error, _}, row.pool)} class="autolaunch-convert__muted" role="alert">
          This launch's fees could not be read just now.
        </p>
        <.live_component
          :if={match?({:ok, _}, row.pool)}
          module={RegentsWeb.Autolaunch.ConvertComponent}
          id={row.id}
          title={"REGENT's share of #{row.symbol}"}
          launch={row.launch}
          pool={elem(row.pool, 1)}
          {@auth}
        />
      </div>
      <div :if={length(all_rows) > length(visible_rows)} class="market-list__more">
        <p class="autolaunch-convert__muted">
          Showing 1–{AutolaunchHelpers.grouped_int(length(visible_rows))} of {AutolaunchHelpers.grouped_int(
            length(all_rows)
          )} {AutolaunchHelpers.pluralize(length(all_rows), "launch", "launches")} by waiting fees.
        </p>
        <Regent.Primitives.button
          type="button"
          variant="secondary"
          phx-click="show_more_convert"
          phx-value-chain={@id}
        >
          Show more
        </Regent.Primitives.button>
      </div>
    </section>
    """
  end

  defp load_converter(socket, reset?),
    do: Enum.reduce([:base, :robinhood], socket, &load_convert_chain(&2, &1, reset?))

  defp load_convert_chain(s, chain, reset?) do
    tokens = chain_tokens(chain)
    async_key = if chain == :base, do: :convert_base, else: :convert_robinhood
    names_key = if chain == :base, do: :convert_base_names, else: :convert_robinhood_names

    s
    |> assign(names_key, convert_names(tokens))
    |> assign_async(
      async_key,
      fn -> with {:ok, t} <- tokens, do: {:ok, %{async_key => chain_rows(chain, t)}} end,
      reset: reset?
    )
  end

  defp convert_names({:ok, tokens}), do: Enum.map(tokens, &"#{&1.name} · #{&1.symbol}")
  defp convert_names({:error, _}), do: nil

  defp chain_tokens(:base) do
    if StocksLab.configured?() do
      with {:ok, tokens} <- Regents.Autolaunch.list_tokens(actor: nil, query: @shown),
           do:
             {:ok,
              Enum.filter(tokens, &match?(%{auction: %{kind: :stocks, state: :graduated}}, &1))}
    else
      {:ok, []}
    end
  end

  defp chain_tokens(:robinhood) do
    if RobinhoodLab.configured?() do
      with {:ok, tokens} <- Regents.Autolaunch.list_listed_tokens(actor: nil, query: @shown),
           do: {:ok, Enum.filter(tokens, &RobinhoodLab.chain?(&1.auction.chain_id))}
    else
      {:ok, []}
    end
  end

  defp chain_rows(chain, tokens) do
    {reader, key_fn} =
      if chain == :base,
        do: {&Pool.read(&1.auction, history?: false), &"convert-base-#{&1.auction.id}"},
        else:
          {&Pool.read_robinhood(&1.auction, history?: false),
           &"convert-robinhood-#{&1.auction.auction_address}"}

    tokens
    |> BoundedTask.async_stream(reader,
      max_concurrency: @concurrency,
      timeout: @read_timeout,
      on_timeout: :kill_task
    )
    |> Enum.zip_with(tokens, fn
      {:ok, pool}, t -> build_convert_row(chain, key_fn.(t), t, pool)
      {:exit, :timeout}, t -> build_convert_row(chain, key_fn.(t), t, {:error, :timeout})
      {:exit, _reason}, t -> build_convert_row(chain, key_fn.(t), t, {:error, :unavailable})
    end)
    |> Enum.sort_by(&waiting_amount/1, {:desc, Decimal})
  end

  defp build_convert_row(chain, id, t, pool),
    do: %{
      id: id,
      name: t.name,
      symbol: t.symbol,
      href: Paths.token(t.auction),
      launch: %{chain: chain, auction: t.auction},
      pool: pool
    }

  defp waiting_amount(%{pool: {:ok, p}}), do: Decimal.new(p.fees.regent.accrued)
  defp waiting_amount(_), do: Decimal.new(-1)

  defp waiting({:ok, p}),
    do: "#{AutolaunchHelpers.compact_amount(p.fees.regent.accrued)} #{p.currency.symbol} waiting"

  defp waiting_exact({:ok, p}), do: "#{p.fees.regent.accrued} #{p.currency.symbol} waiting"

  defp converter(rows) when is_list(rows) do
    Enum.find_value(rows, fn
      %{pool: {:ok, p}} -> p.fees.regent.converter
      _ -> nil
    end)
  end

  defp converter(_), do: nil
end
