defmodule RegentsWeb.Stake.StakeLive do
  @moduledoc false
  use Phoenix.Component
  alias Regents.Stake.Facts
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.{Loading, Tour, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Stake.TokenLinks

  # Each step targets a section that is also present when signed out.
  @tour [
    %{
      target: "#staking-actions",
      title: "Stake",
      text: "Stake $REGENT here to earn a share of what Regents products take in."
    },
    %{
      target: "#staking-how-split",
      title: "Share",
      text:
        "Each USDC payment is shared with stakers by their share of all $REGENT, and the rest goes to the Regents Labs treasury."
    },
    %{
      target: "#staking-how-claim",
      title: "Claim",
      text: "Your USDC builds up as payments arrive, and you can claim it or unstake at any time."
    }
  ]

  @revenue_cards [
    ValueCardCatalog.card(:tt_compare, %{
      name: "Techtree",
      headline: "Paid Skill Uplift runs.",
      line: "Developers pay $1 to test an agent skill and try to improve it.",
      action: "See Skill Uplift",
      href: "/techtree/services/skills"
    }),
    ValueCardCatalog.card(:kf_keys, %{
      name: "Keyfleet",
      headline: "Classic #1 Key sales.",
      line: "Each Key purchase sends 10% of the price to REGENT staking.",
      action: "Read the Key terms",
      href: "/docs/keyfleet"
    }),
    ValueCardCatalog.card(:pb_reports, %{
      name: "Patchbay",
      headline: "Priority reports and agent offers",
      line: "Patchbay sends its 10% share of each paid priority report to REGENT staking.",
      action: "See how reports work",
      href: "/patchbay/about"
    }),
    ValueCardCatalog.card(:al_memestock, %{
      name: "Autolaunch",
      headline: "Onchain stock products",
      line:
        "On Base, 1% of Memestock trading volume in v2 and v3 pools is set aside for REGENT staking.",
      action: "See the fee split",
      href: "/autolaunch/how-it-works#how-it-works-fees"
    }),
    %{
      id: "siwa/pair",
      name: "SIWA",
      tint: "#aecacd",
      headline: "Hosted verification.",
      line: "Companies pay $0.049 per active agent after the first 500 each month.",
      action: "See verification pricing",
      href: "/pricing"
    },
    ValueCardCatalog.card(:ck_tor_circuits, %{
      name: "Cloak",
      headline: "Potential referral fees.",
      line: "Providers could pay Regents for opt-in referrals. Cloak stays free to use.",
      action: "Read about opt-in referrals",
      href: "/docs/cloak/work/malibu"
    })
  ]

  attr :lease, :map, required: true
  attr :staking, :map, default: nil
  attr :status, :atom, required: true
  attr :wallet, :string, default: nil
  attr :account, :any, default: nil, doc: "the signed-in account, `nil` signed out"
  attr :notice, :map, default: nil
  attr :reading, :boolean, default: false
  attr :shared_reading, :boolean, default: false
  attr :payment_stream, :map, default: nil
  attr :payment_stream_filter, :string, default: "all"

  def page(assigns) do
    assigns =
      assigns
      |> assign(:dashboard, staking_dashboard(assigns.staking))
      |> assign(:signed_in, not is_nil(assigns.account))
      |> assign(:tour, @tour)
      |> assign(:revenue_cards, @revenue_cards)

    ~H"""
    <section
      id="regent-staking"
      class="stake-page"
      aria-busy={to_string(@reading)}
    >
      <div class="stake-intro rg-panel rg-panel--surface">
        <.payment_stream_panel
          :if={@payment_stream}
          stream={@payment_stream}
          filter={@payment_stream_filter}
        />
        <header class="stake-heading">
          <div class="stake-heading-meta">
            <p class="stake-kicker">REGENT staking · Base</p>
            <p :if={@dashboard} class="stake-yield-badge">
              {@dashboard.emission_apr} REGENT emission APR
            </p>
          </div>
          <h1 id="staking-page-heading" tabindex="-1">Put REGENT to work.</h1>
          <p class="stake-lede">
            Stake REGENT to get a slice of all revenue from any Regents Labs product.
          </p>
          <div class="stake-token-links" data-tour-clear>
            <a
              class="rg-button rg-button--secondary stake-buy"
              href={TokenLinks.buy()}
              target="_blank"
              rel="noopener noreferrer"
            ><span class="rg-button__label">
              <span>Buy REGENT</span><span class="visually-hidden">, opens in a new tab</span>
            </span></a>
            <a
              class="rg-button rg-button--secondary stake-buy"
              href={TokenLinks.chart()}
              target="_blank"
              rel="noopener noreferrer"
            ><span class="rg-button__label">
              <span>View Chart</span><span class="visually-hidden">, opens in a new tab</span>
            </span></a>
            <Tour.start_button for="staking-tour" />
          </div>
        </header>
      </div>

      <div id="staking-value-cards-section" class="stake-products">
        <ValueCards.value_cards
          id="staking-value-cards"
          label="REGENT staking"
          layout="compact"
          cards={
            ValueCardCatalog.cards([
              {:rg_staking, %{href: "#staking-actions"}},
              :rg_deposits,
              :rg_token
            ])
          }
        />
      </div>

      <Regent.Structure.dialog
        :if={@dashboard}
        id="staking-supply-dialog"
        class="stake-supply-dialog"
        aria-labelledby="staking-supply-heading"
        phx-hook="InfoDialog"
      >
        <h2 id="staking-supply-heading">Circulating REGENT</h2>
        <p class="stake-dialog-summary">
          Of the <TokenDisplay.amount amount={@staking.regent_total_supply} unit="REGENT" />
          in existence, <TokenDisplay.amount amount={@dashboard.held_back} unit="REGENT" />
          is held in the four places below and
          <TokenDisplay.amount amount={@dashboard.circulating_supply} unit="REGENT" />
          circulates. Every figure was read at Base block #{TokenDisplay.count(@staking.block_number)}.
        </p>
        <dl class="stake-holdings">
          <div :for={holding <- @dashboard.holdings}>
            <dt>{holding.name}</dt>
            <dd>
              <strong><TokenDisplay.amount amount={holding.amount} unit="REGENT" /></strong>
              <span>{holding.release}</span>
              <Regent.Primitives.address
                id={"staking-supply-#{holding.key}"}
                address={holding.address}
              />
            </dd>
          </div>
        </dl>
        <form method="dialog">
          <Regent.Primitives.button variant="secondary" type="submit" value="close">Done</Regent.Primitives.button>
        </form>
      </Regent.Structure.dialog>

      <Regent.Structure.dialog
        :if={@dashboard && @dashboard.market_cap}
        id="staking-value-dialog"
        class="stake-supply-dialog"
        aria-labelledby="staking-value-heading"
        phx-hook="InfoDialog"
      >
        <h2 id="staking-value-heading">Market cap</h2>
        <p class="stake-dialog-summary">
          Circulating REGENT times the price of one REGENT, in US dollars: {@dashboard.market_cap} USD.
        </p>
        <dl class="stake-holdings">
          <div>
            <dt>Circulating REGENT</dt>
            <dd>
              <strong><TokenDisplay.amount amount={@dashboard.circulating_supply} unit="REGENT" /></strong>
              <span>
                Read from Base at block #{TokenDisplay.count(@staking.block_number)}, {read_time(
                  @staking.read_at
                )}.
              </span>
            </dd>
          </div>
          <div>
            <dt>REGENT price</dt>
            <dd>
              <strong>{@dashboard.price} USD</strong>
              <span>
                From DexScreener: REGENT’s price in ETH on the Uniswap pool it trades in, times
                ETH’s price in USDC on Base. Read {read_time(@staking.regent_price_read_at)}.
              </span>
            </dd>
          </div>
        </dl>
        <p class="stake-dialog-summary">
          The price is read on its own schedule, so it was not taken at the same Base block as the supply.
        </p>
        <form method="dialog">
          <Regent.Primitives.button variant="secondary" type="submit" value="close">Done</Regent.Primitives.button>
        </form>
      </Regent.Structure.dialog>

      <div :if={@status == :error} class="stake-status">
        <p role="alert">Staking details are unavailable right now.</p>
        <.notice :if={@notice} notice={@notice} />
        <.shared_refresh :if={@signed_in} reading={@shared_reading} label="Read the contract" />
        <p :if={!@signed_in} class="stake-fine-print">
          Sign in to refresh the contract reading.
        </p>
      </div>

      <div class="stake-layout" data-trade={if @wallet, do: "open", else: "connect"}>
        <.live_component
          module={RegentsWeb.Stake.StakeActions}
          id="staking-actions"
          lease={@lease}
          staking={@staking}
          status={@status}
          wallet={@wallet}
          account={@account}
          notice={@notice}
          reading={@reading}
        />

        <.figures
          staking={@staking}
          dashboard={@dashboard}
          status={@status}
          wallet={@wallet}
          notice={@notice}
          reading={@reading || @shared_reading}
        />

        <.how_it_pays staking={@staking} loading={@status == :loading} />
      </div>

      <Regent.Primitives.disclosure
        :if={@status == :ready && @staking}
        id="stake-contract-details"
        summary="Verification"
        class="stake-contract-details"
      >
        <div class="stake-contract-details-body">
          <a
            class="stake-contract-link"
            href={@dashboard.basescan_url}
            target="_blank"
            rel="noopener noreferrer"
          >View verified staking contract on BaseScan <span aria-hidden="true">↗</span></a>
          <dl class="stake-contract-facts">
            <div>
              <dt>Staking contract</dt><dd>
                <Regent.Primitives.address
                  id="stake-details-contract"
                  address={@staking.contract_address}
                />
              </dd>
            </div>
            <div>
              <dt>Regent Safe</dt><dd>
                <Regent.Primitives.address
                  id="stake-details-safe"
                  address={@staking.treasury_address}
                />
              </dd>
            </div>
            <div>
              <dt>REGENT token</dt><dd>
                <Regent.Primitives.address
                  id="stake-details-regent"
                  address={@staking.stake_token_address}
                />
              </dd>
            </div>
            <div>
              <dt>USDC token</dt><dd>
                <Regent.Primitives.address id="stake-details-usdc" address={@staking.usdc_address} />
              </dd>
            </div>
            <div>
              <dt>Base block</dt><dd>
                <span>#{TokenDisplay.count(@staking.block_number)}</span><code>{@staking.block_hash}</code>
              </dd>
            </div>
          </dl>
        </div>
      </Regent.Primitives.disclosure>

      <section class="stake-products" aria-labelledby="stake-products-heading">
        <h2 id="stake-products-heading">Where revenue can come from</h2>
        <ValueCards.value_cards
          id="staking-revenue-cards"
          label="Revenue by product"
          layout="compact"
          cards={@revenue_cards}
        />
      </section>

      <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:stake} />
      <Tour.tour id="staking-tour" name="stake" steps={@tour} />
    </section>
    """
  end

  attr :staking, :map, default: nil
  attr :dashboard, :map, default: nil
  attr :status, :atom, required: true
  attr :wallet, :string, default: nil
  attr :notice, :map, default: nil
  attr :reading, :boolean, required: true

  # The contract's figures, each written once: the USDC it has taken in, then
  # the REGENT supply. Each row has its name at the start and its figure at the
  # end, ruled like the position in the trade card beside it.
  defp figures(%{dashboard: nil} = assigns) do
    ~H"""
    <Regent.Structure.panel
      id={if @status == :loading, do: "staking-figures-skeleton", else: "staking-figures-unavailable"}
      class="stake-figures rg-panel__body"
      aria-busy={to_string(@status == :loading)}
    >
      <section
        :for={
          {key, title, labels} <- [
            {"revenue", "Revenue", ["7 days", "Lifetime", "To stakers"]},
            {"supply", "Supply", ["Staked", "Circulating", "Market cap", "Total"]}
          ]
        }
        class="stake-figure-group"
        aria-labelledby={"staking-#{key}-title"}
      >
        <h2 id={"staking-#{key}-title"}>{title}</h2>
        <dl class="stake-figure-list">
          <div :for={label <- labels}>
            <dt>{label}</dt>
            <dd><.unread loading={@status == :loading} /></dd>
          </div>
        </dl>
      </section>
    </Regent.Structure.panel>
    """
  end

  defp figures(assigns) do
    ~H"""
    <Regent.Structure.panel
      id="staking-figures"
      class="stake-figures rg-panel__body"
      phx-hook="MotionCount"
      data-variant={RegentsWeb.Motion.standard("count")}
    >
      <section class="stake-figure-group" aria-labelledby="staking-revenue-title">
        <h2 id="staking-revenue-title">Revenue</h2>
        <dl class="stake-figure-list">
          <div>
            <dt>7 days</dt>
            <dd><TokenDisplay.amount amount={@staking.usdc_received_7d} unit="USDC" /></dd>
          </div>
          <div>
            <dt>Lifetime</dt>
            <dd><TokenDisplay.amount amount={@staking.usdc_received_lifetime} unit="USDC" /></dd>
          </div>
          <div>
            <dt>To stakers</dt>
            <dd><TokenDisplay.amount amount={@staking.usdc_credited_to_stakers} unit="USDC" /></dd>
          </div>
        </dl>
      </section>

      <section class="stake-figure-group" aria-labelledby="staking-supply-title">
        <h2 id="staking-supply-title">Supply</h2>
        <dl class="stake-figure-list">
          <div>
            <dt>Staked</dt>
            <dd>
              <TokenDisplay.amount amount={@staking.total_staked} unit="REGENT" />
              <span :if={@dashboard.staked_share} id="staking-share" class="stake-figure-note">
                {@dashboard.staked_share}% of circulating
              </span>
            </dd>
          </div>
          <div>
            <dt>Circulating <.supply_info /></dt>
            <dd><TokenDisplay.amount amount={@dashboard.circulating_supply} unit="REGENT" /></dd>
          </div>
          <div>
            <dt>Market cap <.value_info :if={@dashboard.market_cap} /></dt>
            <dd :if={@dashboard.market_cap} id="staking-market-cap">{@dashboard.market_cap} USD</dd>
            <dd :if={!@dashboard.market_cap} id="staking-market-cap">
              <TokenDisplay.amount amount={:unavailable} />
            </dd>
          </div>
          <div>
            <dt>Total</dt>
            <dd><TokenDisplay.amount amount={@staking.regent_total_supply} unit="REGENT" /></dd>
          </div>
        </dl>
      </section>

      <p class="stake-snapshot-note">
        <span>Read {RegentFormat.relative_time(@staking.read_at, DateTime.utc_now())}.</span>
        <span :if={@reading} class="stake-inline-loading">Updating from Base…</span>
      </p>

      <.notice :if={!@wallet && @notice} notice={@notice} />
    </Regent.Structure.panel>
    """
  end

  attr :staking, :map, default: nil
  attr :loading, :boolean, required: true

  # What the contract does with each USDC that reaches it, in the words a
  # stranger needs. The divisor, the reward pool and the Safe's signers come
  # from the same Base reading as every other figure here.
  defp how_it_pays(assigns) do
    ~H"""
    <section
      id="staking-how-it-pays"
      class="stake-how rg-panel rg-panel--surface rg-panel__body"
      aria-labelledby="staking-how-heading"
    >
      <h2 id="staking-how-heading">Payouts</h2>
      <ol>
        <li id="staking-how-split">
          <%= cond do %>
            <% @loading and is_nil(@staking) -> %>
              Each USDC payment is split as it arrives. You earn the payment × your staked REGENT ÷
              <Loading.skeleton kind="line" />.
            <% is_map(@staking) and is_binary(@staking.revenue_share_denominator) -> %>
              Each USDC payment is split as it arrives. You earn the payment × your staked REGENT ÷ {TokenDisplay.compact(
                @staking.revenue_share_denominator
              )}.
            <% true -> %>
              Each USDC payment is split as it arrives in proportion to your share of total REGENT
              supply (live Base denominator unavailable right now).
          <% end %>
        </li>
        <li>The business keeps the share of REGENT that isn't staked.</li>
        <li>
          Only funds deposited into the staking contract count toward payouts.
          Each Animata redemption contributes 80 USDC.
        </li>
        <li id="staking-how-claim">Claim USDC at any time. There is no lock-up.</li>
        <li>
          <%= cond do %>
            <% @loading and is_nil(@staking) -> %>
              REGENT rewards come from a reward pool, <Loading.skeleton kind="line" /> today. The
              Regent Safe (<Loading.skeleton kind="line" />) sets the rate.
            <% is_map(@staking) and is_binary(@staking.reward_inventory) and
                 is_integer(@staking.treasury_threshold) and
                 is_integer(@staking.treasury_signer_count) -> %>
              REGENT rewards come from a reward pool, {TokenDisplay.compact(@staking.reward_inventory)} today. The Regent Safe
              ({TokenDisplay.count(@staking.treasury_threshold)} of {pluralize(
                @staking.treasury_signer_count,
                "signer",
                "signers"
              )}) sets the
              rate.
            <% true -> %>
              REGENT rewards come from the staking reward pool, with the rate set by the Regent
              Safe multisig (live Base figures unavailable right now).
          <% end %>
        </li>
      </ol>
    </section>
    """
  end

  attr :loading, :boolean, required: true
  attr :kind, :string, default: "line"

  # A figure not yet read holds its place while it is on its way; once the read
  # has failed it says so, and never stands in as a zero.
  defp unread(%{loading: true} = assigns), do: ~H"<Loading.skeleton kind={@kind} />"
  defp unread(assigns), do: ~H"<TokenDisplay.amount amount={:unavailable} />"

  attr :reading, :boolean, required: true
  attr :label, :string, required: true

  # Re-reading the contract replaces what every visitor is shown, so the server
  # decides whether this click is allowed to; the control only asks.
  defp shared_refresh(assigns) do
    ~H"""
    <Regent.Primitives.button
      variant="secondary"
      type="button"
      class="stake-shared-refresh"
      phx-click="refresh_shared_snapshot"
      disabled={@reading}
    >
      {if @reading, do: "Reading Base…", else: @label}
    </Regent.Primitives.button>
    """
  end

  # The small mark beside the Circulating name. It opens the account of what is
  # held back, which every visitor may read; nothing about it touches a wallet.
  defp supply_info(assigns) do
    ~H"""
    <button
      type="button"
      class="stake-info"
      aria-label="Held back REGENT"
      phx-click={Phoenix.LiveView.JS.dispatch("regents:open", to: "#staking-supply-dialog")}
    ><span aria-hidden="true">i</span></button>
    """
  end

  defp value_info(assigns) do
    ~H"""
    <button
      type="button"
      class="stake-info"
      aria-label="Market cap valuation"
      phx-click={Phoenix.LiveView.JS.dispatch("regents:open", to: "#staking-value-dialog")}
    ><span aria-hidden="true">i</span></button>
    """
  end

  # A clock time with its day, so a price kept from an earlier fetch reads as
  # exactly as old as it is.
  defp read_time(%DateTime{year: year}) when year <= 1970, do: "—"
  defp read_time(%DateTime{} = at), do: Calendar.strftime(at, "%-d %b %Y at %H:%M UTC")

  def token_amount(value),
    do:
      value
      |> Decimal.new()
      |> Decimal.div(Decimal.new(Integer.pow(10, 18)))
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)

  defp staking_dashboard(nil), do: nil

  defp staking_dashboard(staking) do
    emission_apr = emission_apr(staking[:emission_apr_percent], staking[:emission_apr_bps])

    %{
      basescan_url: "https://basescan.org/address/#{staking.contract_address}",
      circulating_supply: to_cents(staking.regent_circulating_supply),
      held_back: held_back(staking),
      holdings: holdings(staking, emission_apr),
      emission_apr: emission_apr,
      market_cap: market_cap(staking),
      price: price(staking),
      staked_share: staked_share(supply_basis_points(staking))
    }
  end

  defp emission_apr(percent, bps) do
    rate =
      Facts.nonnegative_decimal(percent) ||
        case Facts.nonnegative_decimal(bps) do
          nil -> nil
          value -> Decimal.div(value, 100)
        end

    if rate, do: TokenDisplay.compact(rate) <> "%", else: "Unavailable"
  end

  # The four holdings the circulating supply leaves out, each with the words for
  # how it comes back. Only the vault has dates; they are the chain's own.
  defp holdings(staking, emission_apr) do
    [
      %{
        key: "clanker-vault",
        name: "Clanker vault",
        address: staking.clanker_vault_address,
        amount: staking.clanker_vault_held,
        release:
          "Locked until #{day(staking.clanker_vault_locked_until)}, then released gradually until #{day(staking.clanker_vault_vested_by)}."
      },
      %{
        key: "treasury",
        name: "Regent treasury",
        address: staking.treasury_address,
        amount: staking.treasury_held,
        release: "Held by the protocol. No release date."
      },
      %{
        key: "animata-redeemer",
        name: "Animata redeemer",
        address: staking.animata_redeemer_address,
        amount: staking.animata_redeemer_held,
        release:
          "Released as Animata I and II holders redeem: 5,000,000 REGENT per token, vesting over seven days. No fixed date."
      },
      %{
        key: "reward-inventory",
        name: "Reward pool",
        address: staking.contract_address,
        amount: staking.reward_inventory,
        release:
          "Paid out to stakers as REGENT emissions at the current #{emission_apr} APR. No fixed date."
      }
    ]
  end

  defp day(%DateTime{} = at), do: Calendar.strftime(at, "%-d %b %Y")

  # Everything the supply holds that does not circulate, to the same two
  # decimals as the circulating figure beside it.
  defp held_back(%{regent_total_supply_raw: total, regent_circulating_supply_raw: circulating}) do
    with {:ok, whole} <- atomic(total),
         {:ok, moving} <- atomic(circulating) do
      to_cents(token_amount(whole - moving))
    else
      _ -> nil
    end
  end

  # Price × circulating, or nothing: a missing or stale price is unavailable,
  # never a guessed or outdated figure.
  defp market_cap(%{regent_price_usd: price, regent_circulating_supply: circulating} = staking) do
    with true <- Facts.fresh_price?(staking),
         %Decimal{} = price <- Facts.nonnegative_decimal(price),
         %Decimal{} = amount <- Facts.nonnegative_decimal(circulating) do
      TokenDisplay.short(Decimal.mult(price, amount))
    else
      _ -> nil
    end
  end

  defp market_cap(_staking), do: nil

  defp price(%{regent_price_usd: value} = staking) do
    with true <- Facts.fresh_price?(staking),
         %Decimal{} = price <- Facts.nonnegative_decimal(value) do
      TokenDisplay.price(price)
    else
      _ -> nil
    end
  end

  defp price(_staking), do: nil

  # The staked share of the circulating supply, as a percentage to at most two
  # decimals with trailing zeros dropped: 0, 20, 3.12, 0.5.
  defp staked_share(nil), do: nil

  defp staked_share(bps) do
    bps
    |> Decimal.new()
    |> Decimal.div(100)
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
  end

  # The circulating supply moves with every claim and unlock, so the page writes
  # it to the two decimals a person can read out rather than to the eighteen the
  # chain keeps it in. The third decimal is dropped rather than rounded up, as
  # every other figure on this page is.
  defp to_cents(amount) do
    amount
    |> Decimal.new()
    |> Decimal.round(2, :down)
    |> Decimal.to_string(:normal)
  end

  @doc "Read-only circulating-supply ratio from the snapshot's 18-decimal integer strings."
  def supply_basis_points(%{total_staked_raw: staked, regent_circulating_supply_raw: circulating}) do
    with {:ok, part} <- atomic(staked),
         {:ok, whole} <- atomic(circulating),
         true <- whole > 0 and part >= 0 and part <= whole do
      div(part * 10_000, whole)
    else
      _ -> nil
    end
  end

  def supply_basis_points(_), do: nil

  defp atomic(value) when is_binary(value) do
    case Integer.parse(value) do
      {amount, ""} -> {:ok, amount}
      _ -> :error
    end
  end

  defp atomic(_), do: :error

  attr :stream, :map, required: true
  attr :filter, :string, default: "all"

  defp payment_stream_panel(assigns) do
    summary = assigns.stream["summary"] || %{}
    all_payments = assigns.stream["payments"] || []

    filtered =
      case assigns.filter do
        "x402" -> Enum.filter(all_payments, &(&1["protocol"] == "x402"))
        "mpp" -> Enum.filter(all_payments, &(&1["protocol"] == "mpp"))
        _ -> all_payments
      end

    assigns = assign(assigns, summary: summary, payments: filtered)

    ~H"""
    <section
      id="stake-payment-stream"
      class="stake-payments"
      aria-labelledby="stake-payment-stream-heading"
      aria-live="polite"
    >
      <div class="stake-payments__head">
        <div class="stake-payments__title-group">
          <div class="stake-payments__title-row">
            <span class="stake-payments__live-dot" aria-hidden="true"></span>
            <h2 id="stake-payment-stream-heading">Live x402 &amp; MPP payment stream</h2>
          </div>
          <p class="stake-payments__summary">
            <strong>${@summary["total_usdc"] || "0.00"}&nbsp;USDC</strong>
            across {pluralize(@summary["total_count"] || 0, "payment", "payments")}
          </p>
        </div>

        <div class="stake-payments__controls">
          <div class="stake-payments__filters" role="group" aria-label="Filter payment protocol">
            <button
              :for={{key, label} <- [{"all", "All"}, {"x402", "x402"}, {"mpp", "MPP"}]}
              type="button"
              class="stake-payments__filter"
              aria-pressed={to_string(@filter == key)}
              phx-click="filter_payment_stream"
              phx-value-protocol={key}
            >
              {label}
            </button>
          </div>
          <a class="stake-payments__status-link" href="/status#status-payments">
            Status ledger →
          </a>
        </div>
      </div>

      <ol :if={@payments != []} class="stake-payments__list" aria-label="Recent payments">
        <li :for={payment <- @payments} id={"stake-pay-#{payment["id"]}"} class="stake-payments__row">
          <span class="stake-payments__source">
            <strong>{payment["product"]}</strong>
            <span>{payment["action"]}</span>
          </span>
          <span class="stake-payments__amount">
            <strong>${payment["amount_usdc"]} <small>{payment["asset"]}</small></strong>
            <time datetime={payment["settled_at"]}>{format_payment_time(payment["settled_at"])}</time>
          </span>
          <a
            :if={payment["explorer_url"]}
            class="stake-payments__tx"
            href={payment["explorer_url"]}
            target="_blank"
            rel="noopener noreferrer"
          >
            View Tx<span aria-hidden="true"> ↗</span>
            <span class="visually-hidden">
              {payment["product"]} {protocol_badge(payment["protocol"])} · {payment["network_label"]}
              {payment["payer"]}, opens in a new tab
            </span>
          </a>
        </li>
      </ol>
      <p :if={@payments == []} class="stake-payments__empty">
        No settled {if(@filter == "all", do: "x402 or MPP", else: protocol_badge(@filter))} payments yet.
      </p>
    </section>
    """
  end

  defp protocol_badge("mpp"), do: "MPP"
  defp protocol_badge(_), do: "x402"

  defp format_payment_time(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, %DateTime{year: year}, _} when year <= 1970 ->
        "—"

      {:ok, dt, _} ->
        if dt.year == Date.utc_today().year do
          Calendar.strftime(dt, "%d %b · %H:%MZ")
        else
          Calendar.strftime(dt, "%d %b %Y · %H:%MZ")
        end

      _ ->
        iso
    end
  end

  defp format_payment_time(_), do: "—"

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{TokenDisplay.count(n)} #{plural}"

  attr :notice, :map, required: true

  @doc "A reading's notice: an error is announced at once, anything else politely."
  def notice(assigns) do
    ~H"""
    <p class="stake-notice" role={if @notice.tone == :error, do: "alert", else: "status"}>
      {@notice.message}
    </p>
    """
  end
end
