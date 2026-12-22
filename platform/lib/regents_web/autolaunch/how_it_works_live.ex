defmodule RegentsWeb.Autolaunch.HowItWorksLive do
  @moduledoc false
  use RegentsWeb, :live_view
  alias Regents.Autolaunch.LaunchActions, as: RevstakeLaunchActions
  alias Regents.Autolaunch.LaunchChain
  alias Regents.Autolaunch.Stocks.{FeeSchedule, LaunchActions}
  alias RegentsWeb.Autolaunch.PublicDocuments
  alias RegentsWeb.Components.{ValueCardCatalog, ValueCards}

  @nav [
    {"#how-it-works-auction", "Auction rules"},
    {"#how-it-works-revstake", "Revstake supply"},
    {"#how-it-works-memestock", "Memestock supply"},
    {"#how-it-works-fees", "Fees"},
    {"#how-it-works-staking", "Staking rewards"},
    {"#how-it-works-regent", "REGENT"}
  ]

  @auction_sections [
    {"A simple mental model",
     [
       "Buyers specify their total budget and max price they would pay for a token.",
       "Orders are spread across all remaining blocks and executed over time (like a TWAP).",
       "The auction starts at a floor price and goes up over time, with each block clearing at the highest price where demand exceeds supply.",
       "Each block where the clearing price is lower than your max price, you will receive tokens for a portion of your budget. If your max price is exceeded, the remainder of your TWAP is cancelled."
     ]},
    {"Why the price moves",
     [
       "Every CCA bid is split across all blocks for the remaining auction.",
       "So the price stays at the floor until there is enough demand to buy out the entire auction at the floor or higher.",
       "At that point every bid above the floor pushes the clearing price up, again spread across all remaining blocks. There is enough demand to buy out the rest of the auction at this higher price.",
       "So: simple supply and demand."
     ]},
    {"What is the game theory?",
     [
       "Bid early with your real max budget and your real max price.",
       "Your max price ensures you will not buy a single token above what you are willing to pay, and orders TWAP over the remaining duration, so waiting only gets you a worse average price.",
       "With a well parameterized auction (not too fast), there are no crazy timing games, sniping, bundling, sandwiching, etc.",
       "Everyone has equal access to buying at the same rates.",
       "No advantages for advanced users or MEV bots.",
       "Just real price discovery."
     ]}
  ]

  @revstake_rows [
    {"Auction", "20 billion (20%)", "Winning bidders claim what they bought."},
    {"Liquidity reserve", "Up to 10 billion (10%)",
     "Paired with up to half the REGENT raised in a permanently locked trading position. The pool opens at the auction's final clearing price."},
    {"Treasury", "70 billion (70%)",
     [
       "Released to the launch's treasury over ",
       {:b, "365 days from graduation"},
       ", with the unpaired reserve and auction rounding leftovers. The treasury also receives at least half the REGENT raised."
     ]}
  ]

  @staking_rows [
    {"Revstake", "2%",
     "The other 98%, in line with the share of supply staked. The rest goes to the token's treasury."},
    {"Memestock", "2%",
     "The other 98%, split by stake. With nobody staking, all of it goes to Regent."}
  ]

  @more_details [
    "Revstake fees come from the side of the trade you did not set: out of what you receive, or added to what you pay.",
    "Memestock fees are held in the stock and paid onward after the trade.",
    "Anyone can settle Memestock creator and token-staker fees. Converting the REGENT stakers' fee requires the authorized executor. Creator fees always pay the original launcher in stock.",
    "Regent's 2% comes out of staking rewards. It is not another trading fee.",
    "Retired tokens remain in reported total supply; they are held at the dead address.",
    "The rates are fixed in the contracts and cannot be changed."
  ]

  def mount(_, _, socket) do
    release = %{base: LaunchActions.release(:base), robinhood: LaunchActions.release(:robinhood)}

    {:ok,
     socket
     |> assign(PublicDocuments.page("/autolaunch/how-it-works"))
     |> assign(
       share_image: %{
         url: RegentsWeb.PublicDocuments.share_image_url("/autolaunch/how-it-works"),
         size: {1200, 630},
         alt:
           "How Autolaunch works: Revstake has 100 billion tokens priced in REGENT; Memestock has 1 billion tokens paired with a stock."
       },
       agent_guide: RegentsWeb.PublicDocuments.llms(),
       nav: @nav,
       auction_sections: @auction_sections,
       revstake_rows: @revstake_rows,
       memestock_rows: memestock_rows(release),
       fee_rows: fee_rows(),
       staking_rows: @staking_rows,
       more_details: @more_details,
       auction: %{
         revstake: LaunchChain.time_estimate(:base, RevstakeLaunchActions.schedule().length),
         base: LaunchChain.time_estimate(:base, LaunchActions.schedule(:base).length),
         robinhood:
           LaunchChain.time_estimate(:robinhood, LaunchActions.schedule(:robinhood).length)
       },
       release: release
     )}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <div class="fact-page">
      <header class="autolaunch-heading">
        <div class="fact-page__title">
          <h1>How it works</h1>
          <Regent.Primitives.copy_button
            id="copy-agent-guide"
            text={@agent_guide}
            variant="primary"
            class="copy-agent-guide"
          >Copy to Agent</Regent.Primitives.copy_button>
        </div>
        <nav class="market-list__routes" aria-label="On this page">
          <a :for={{href, label} <- @nav} href={href}>{label}</a>
        </nav>
      </header>

      <section class="fact-page__section" aria-labelledby="how-it-works-cards-title">
        <h2 id="how-it-works-cards-title">At a glance</h2>
        <ValueCards.value_cards
          id="autolaunch-how-cards"
          label="Autolaunch mechanisms"
          layout="compact"
          cards={
            ValueCardCatalog.cards([
              :al_auctions,
              :al_revstake,
              :al_memestock,
              :al_staking,
              :al_claim,
              :rg_token
            ])
          }
        />
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-defi">
        <h2 id="how-it-works-defi">Base DeFi &amp; Wallet X-Ray</h2>
        <p>
          Autolaunch combines non-custodial Base DeFi tools with fair-price token auctions — your
          wallet signs every transaction, and AI agents can read live markets and prepare unsigned
          steps over zero-auth MCP.
        </p>
        <ul class="fact-page__list">
          <li>
            <strong><.link navigate="/autolaunch/trade">Trade</.link></strong> — compare live Base
            DEX quotes (Uniswap V3, Aerodrome Slipstream &amp; V2) and 24/7 tokenized US stocks on
            Base and Robinhood Chain, plus cross-chain spreads and conditional strategy plans.
          </li>
          <li>
            <strong>
              <.link :if={Regents.Autolaunch.Earn.Catalog.enabled?()} navigate="/autolaunch/earn">Earn</.link>
              <span :if={!Regents.Autolaunch.Earn.Catalog.enabled?()}>Earn</span>
            </strong>
            — compare live base and reward yields across Aave V3, Morpho, Spark, Compound III, and
            Fluid lending vaults with direct wallet deposits and withdrawals.
          </li>
          <li>
            <strong><.link navigate="/autolaunch/portfolio">Wallet X-Ray</.link></strong> — paste
            any <code>0x</code>, <code>.base.eth</code>, or <code>.eth</code> address without
            signing in to inspect spot balances, active Earn positions, Aave V3 Health Factor, and
            ERC-20 approvals with 1-click revoke, yield rebalance, and debt repay.
          </li>
        </ul>
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-auction">
        <h2 id="how-it-works-auction">How the auction works</h2>
        <p>
          Every Autolaunch token is sold in a continuous clearing auction (CCA). CCA is the ideal
          auction model for quality projects and teams to bootstrap liquidity, with healthy market
          behavior and true price discovery.
        </p>
        <%= for {head, items} <- @auction_sections do %>
          <h3 class="fact-page__subhead">{head}</h3>
          <ul class="fact-page__list">
            <li :for={item <- items}>{item}</li>
          </ul>
        <% end %>
        <p>
          Even if you bid $10b FDV at the start, you would not have overpaid, and instead
          executed at a DCA price between floor and clearing.
        </p>
        <p>
          After a successful auction, a large portion of the auction proceeds and reserve of tokens
          is used to seed a Uniswap v4 pool.
        </p>
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-revstake">
        <h2 id="how-it-works-revstake">
          Revstake supply <span class="fact-page__total">100 billion</span>
        </h2>
        <p>
          Revstake token auctions last {@auction.revstake}, with 20% of tokens for
          the auction, up to 10% locked in the trading pool, and 70% vesting to the launch's treasury over one year. This small amount
          of float is because launching a revstake is close in concept to a company doing a preseed
          round. Best practice is for the founders to retain most of the equity.
        </p>
        <.fact_table
          cols={["Allocation", "Amount", "After a successful auction"]}
          rows={@revstake_rows}
          amount
        />
        <p>
          From v2 on, every auction opens at the lowest price it accepts. Its minimum is the whole
          sale at that floor price: about 0.000000001 REGENT, so any auction with a real bid reaches it.
          The launcher chooses neither. A successful auction sells the whole allocation, apart from rounding. If it
          misses its minimum, every bidder takes back their full bid and all 100 billion tokens
          are retired to the dead address.
        </p>
        <p>
          The launcher of the revstake token is making an implicit promise to pass all future
          revenue through the revstake contract, where stakers receive a pro rata slice. Yes, there
          is a trust assumption here: a person or agent can launch a revstake token and then stop
          putting revenue through the contract (exit scam), go out of business, or only put a
          portion of revenue through the contract.
        </p>
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-memestock">
        <h2 id="how-it-works-memestock">
          Memestock supply <span class="fact-page__total">1 billion</span>
        </h2>
        <p>
          Memestock launches last {@auction.base} on Base and {@auction.robinhood} on Robinhood
          Chain. 49.75% of the tokens are sold in the auction, 49.75% is reserved for the locked
          trading pool, and 0.5% is released to the token's creator {@release.base} on Base and {@release.robinhood} on Robinhood Chain from graduation. Stakers earn the onchain stock from fees.
        </p>
        <.fact_table
          cols={["Allocation", "Amount", "After a successful auction"]}
          rows={@memestock_rows}
          amount
        />
        <p>
          From v2 on, every auction opens at the lowest price it accepts. Its minimum is the whole
          sale allocation at that floor, rounded up; the launcher chooses neither. A successful auction
          sells the whole allocation, apart from rounding. If it misses its minimum, every bidder
          takes back their full bid and all 1 billion tokens, including the creator allocation, are
          retired to the dead address. After graduation, token rounding leftovers are also retired.
        </p>
        <p>
          The four existing v1 Memestock auctions (BITE, JollyB, AGI and RDOG) keep their original
          terms: 80% offered in the auction, 20% reserved for liquidity, no creator allocation,
          and a 1% trading fee each to Regent and the token's staking contract. New v1 launches are paused;
          existing withdrawals, claims, trading and staking remain supported.
        </p>
        <p>
          New Base launches use v3 since 12 November 2026, made for Base's faster blocks, with the
          same allocations and fees as v2. New v2 launches on Base are paused; existing v2 auctions
          and tokens keep their bids, withdrawals, claims, vesting, trading and staking on their own
          contracts.
        </p>
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-fees">
        <h2 id="how-it-works-fees">Trading fees</h2>
        <p>
          From v2 on, Revstake trades pay a 3% trading fee: <strong class="fact-page__hi">2%</strong>
          goes to the token's staking and <strong class="fact-page__hi">1%</strong>
          goes to Regent.
          REGENT collected in that 1% goes directly to REGENT staking; launch tokens go to the Regent Safe. Use
          <a href="https://regents.sh/stake">regents.sh/stake</a>
          to participate. From v2 on, Memestock trades pay a 4.3% trading fee on the stock amount of every trade, before fees, shared by Memestock stakers
          (<strong class="fact-page__hi">{FeeSchedule.lane(:base, :v2, :stakers).rate}</strong>), REGENT stakers (<strong class="fact-page__hi">{FeeSchedule.lane(:base, :v2, :regent).rate}</strong>) and the token's creator (<strong class="fact-page__hi">{FeeSchedule.lane(:base, :v2, :creator).rate}</strong>). The trading pool also charges the standard <strong class="fact-page__hi">{FeeSchedule.lane(:base, :v2, :pool).rate}</strong>, and what the locked liquidity earns from it goes to the token’s staking.
        </p>
        <.fact_table cols={["Launch", "Fee paid in", "Where it goes"]} rows={@fee_rows} />
        <p>
          What each launch's locked liquidity earns goes to the token's staking. When a trade's fee
          is divided, any tiny leftover from rounding goes there too.
        </p>
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-staking">
        <h2 id="how-it-works-staking">Staking rewards</h2>
        <.fact_table cols={["Launch", "Regent", "Stakers"]} rows={@staking_rows} amount />
      </section>

      <section class="fact-page__section" aria-labelledby="how-it-works-regent">
        <h2 id="how-it-works-regent">REGENT</h2>
        <p>
          Revstake auctions are priced in REGENT, and part of what Autolaunch earns is paid into
          REGENT staking. <.link navigate="/autolaunch/regent">About REGENT</.link>
        </p>
      </section>

      <details
        id="how-it-works-details"
        class="fact-more"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary>Show details</summary>
        <ul class="fact-more__body">
          <li :for={d <- @more_details}>{d}</li>
        </ul>
      </details>
      <RegentsWeb.Components.AgentReturnKit.access product="autolaunch" />
    </div>
    """
  end

  attr :cols, :list, required: true
  attr :rows, :list, required: true
  attr :amount, :boolean, default: false

  defp fact_table(assigns) do
    [c1, c2, c3] = assigns.cols
    assigns = assign(assigns, c1: c1, c2: c2, c3: c3)

    ~H"""
    <div class="fact-table__scroll">
      <table class="fact-table">
        <thead>
          <tr>
            <th scope="col">{@c1}</th>
            <th scope="col" class={@amount && "fact-table__amount"}>{@c2}</th>
            <th scope="col">{@c3}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{head, mid, tail} <- @rows}>
            <th scope="row">
              <%= case head do %>
                <% {title, note} -> %>
                  {title} <span class="fact-table__note">{note}</span>
                <% title -> %>
                  {title}
              <% end %>
            </th>
            <td data-label={@c2} class={@amount && "fact-table__amount"}>
              <strong :if={@amount}>{mid}</strong><span :if={!@amount}>{mid}</span>
            </td>
            <td data-label={@c3}><.rich value={tail} /></td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  defp rich(%{value: parts} = assigns) when is_list(parts) do
    ~H"""
    <%= for part <- @value do %>
      <%= case part do %>
        <% {:b, text} -> %>
          <strong>{text}</strong>
        <% text -> %>
          {text}
      <% end %>
    <% end %>
    """
  end

  defp rich(assigns), do: ~H"{@value}"

  defp memestock_rows(rel) do
    [
      {"Auction", "497.5 million (49.75%)", "Winning bidders claim what they bought."},
      {"Liquidity reserve", "497.5 million (49.75%)",
       "At the auction's final clearing price, the stock raised and the tokens it needs become liquidity at every price. Remaining reserve is locked as liquidity in the token alone, for prices above the opening token price. Both are locked forever; any stock left over from rounding is added to the REGENT stakers' fee."},
      {"Creator", "5 million (0.5%)",
       [
         "Released to the token's creator ",
         {:b, rel.base},
         " on Base and ",
         {:b, rel.robinhood},
         " on Robinhood Chain from graduation. Anyone can send the release, and it always pays the creator. The creator also earns a share of trading fees."
       ]}
    ]
  end

  defp fee_rows do
    [
      {{"Revstake", "Base"}, "REGENT or the Revstake token, depending on the trade",
       "1% sent directly to REGENT staking when paid in REGENT, or to the Regent Safe when paid in the launch token. 2% goes to the token's staking."},
      {{"Memestock", "Base"}, "The paired stock, buying or selling",
       memestock_fees(:base, "swapped to USDC and paid into REGENT staking")},
      {{"Memestock", "Robinhood Chain"}, "The paired stock, buying or selling",
       memestock_fees(
         :robinhood,
         "swapped to USDG for REGENT staking, held on Robinhood Chain until the transfer to Base is set up"
       )}
    ]
  end

  defp memestock_fees(chain, route),
    do:
      "#{FeeSchedule.lane(chain, :v2, :stakers).rate} goes to the token’s staking. " <>
        "#{FeeSchedule.lane(chain, :v2, :regent).rate} #{route}. " <>
        "#{FeeSchedule.lane(chain, :v2, :creator).rate} paid to the creator."
end
