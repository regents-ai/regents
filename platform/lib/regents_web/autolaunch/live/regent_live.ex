defmodule RegentsWeb.Autolaunch.RegentLive do
  @moduledoc false

  use RegentsWeb, :live_view

  alias Regents.Autolaunch.{Lab, MemestockLanes, RegentFacts}
  alias Regents.Autolaunch.Stocks.Amounts
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, RegentNext}
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}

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
        <RegentNext.deposit_allocation facts={@facts.result} />
        <RegentNext.next_split facts={@facts.result} />
        <RegentNext.emissions facts={@facts.result} />
        <RegentNext.deposits_by_source facts={@facts.result} />
        <RegentNext.memestock_sources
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
end
