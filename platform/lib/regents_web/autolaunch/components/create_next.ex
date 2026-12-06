defmodule RegentsWeb.Autolaunch.Components.CreateNext do
  @moduledoc false
  use RegentsWeb, :html

  alias Regents.Autolaunch.LaunchActions, as: RevstakeLaunchActions
  alias Regents.Autolaunch.LaunchChain
  alias Regents.Autolaunch.Stocks.{FeeSchedule, LaunchActions}

  @proceeds %{
    memestock: [
      {:pool, "Trading pool, locked forever", "All of it",
       "Paired with the pool tokens at the final auction price."},
      {:creator, "You, the creator", "None",
       "There is no launch fee. You earn a share of every trade instead."}
    ],
    revstake: [
      {:pool, "Trading pool, locked forever", "Up to half",
       "Paired with the pool tokens at the final auction price."},
      {:creator, "Your treasury", "At least half",
       "Every REGENT the pool does not take, as soon as the pool opens. There is no launch fee."}
    ]
  }

  attr :id, :string, required: true
  attr :kind, :atom, required: true, values: [:memestock, :revstake]
  attr :chain, :atom, default: :base
  attr :ticker, :string, required: true
  attr :currency, :string, default: nil
  attr :minimum, :string, required: true
  attr :chosen, :list, required: true

  def launch_plan(assigns) do
    schedule = schedule(assigns.kind, assigns.chain)
    supply = supply(assigns.kind, assigns.chain)
    unit = assigns.currency || if(assigns.kind == :memestock, do: "the stock", else: "REGENT")

    assigns =
      assign(assigns,
        supply: supply,
        unit: unit,
        schedule: schedule,
        proceeds: @proceeds[assigns.kind],
        fees: fees(assigns.kind, assigns.chain),
        milestones: milestones(assigns.chain, schedule),
        fixed_rows: fixed_rows(assigns.kind, assigns.chain, supply, assigns.minimum, schedule)
      )

    ~H"""
    <div id={@id} class="create-next">
      <section id={"#{@id}-supply"} class="create-next__card" aria-labelledby={"#{@id}-supply-title"}>
        <h2 id={"#{@id}-supply-title"} class="create-next__title">Supply</h2>
        <div class="create-next__flow">
          <div class="create-next__source">
            <span>Minted once</span><strong>{@supply.words}</strong><span>{@ticker}</span>
          </div>
          <ul class="create-next__parts">
            <li :for={p <- @supply.parts} class={"create-next__part create-next__part--#{p.key}"}>
              <span class="create-next__part-head"><span>{p.label}</span><strong>{p.amount}</strong></span>
              <span class="create-next__part-note">{p.note}</span>
            </li>
          </ul>
        </div>
        <div class="create-next__bar" aria-hidden="true">
          <span
            :for={p <- @supply.parts}
            class={"create-next__bar-part create-next__part--#{p.key}"}
            style={"width: #{p.share}%"}
          ></span>
        </div>
      </section>

      <section id={"#{@id}-money"} class="create-next__card" aria-labelledby={"#{@id}-money-title"}>
        <h2 id={"#{@id}-money-title"} class="create-next__title">Proceeds</h2>
        <div class="create-next__flow">
          <div class="create-next__source">
            <span>Everything the auction raises</span><strong>{@unit}</strong>
          </div>
          <ul class="create-next__parts">
            <li
              :for={{k, label, amt, note} <- @proceeds}
              class={"create-next__part create-next__part--#{k}"}
            >
              <span class="create-next__part-head"><span>{label}</span><strong>{amt}</strong></span>
              <span class="create-next__part-note">{note}</span>
            </li>
          </ul>
        </div>
        <p :if={@kind == :revstake} class="create-next__note">
          For example, if the auction raises 20,000 REGENT, the pool takes up to 10,000 REGENT and your
          treasury receives at least 10,000 REGENT.
        </p>
        <h3 class="create-next__subtitle">Trading fees</h3>
        <ul class="create-next__fees">
          <li :for={f <- @fees}>
            <span>{f.label}</span>
            <span class="create-next__fee-track" aria-hidden="true"><span style={"width: #{f.width}%"}></span></span>
            <strong>{f.rate}</strong>
            <span class="create-next__part-note">{f.note}</span>
          </li>
        </ul>
      </section>

      <section
        id={"#{@id}-auction"}
        class="create-next__card"
        aria-labelledby={"#{@id}-auction-title"}
      >
        <h2 id={"#{@id}-auction-title"} class="create-next__title">Auction</h2>
        <dl class="create-next__facts">
          <div>
            <dt>Minimum raise</dt><dd>{@minimum}</dd>
          </div>
          <div>
            <dt>Under minimum</dt><dd>Bids returned, tokens retired</dd>
          </div>
        </dl>
        <p class="create-next__note">
          <.link navigate={~p"/autolaunch/how-it-works#how-it-works-auction"} class="standalone-link">How the auction works</.link>
        </p>
      </section>

      <section
        id={"#{@id}-timeline"}
        class="create-next__card"
        aria-labelledby={"#{@id}-timeline-title"}
      >
        <h2 id={"#{@id}-timeline-title"} class="create-next__title">Timeline</h2>
        <ol class="create-next__timeline">
          <li :for={m <- @milestones} class="create-next__milestone">
            <span class="create-next__when">{m.at}</span>
            <strong>{m.label}</strong>
            <span class="create-next__part-note">{m.note}</span>
          </li>
        </ol>
      </section>

      <section id={"#{@id}-terms"} class="create-next__card" aria-labelledby={"#{@id}-terms-title"}>
        <h2 id={"#{@id}-terms-title"} class="create-next__title">Terms</h2>
        <h3 class="create-next__subtitle">You choose</h3>
        <dl class="create-next__facts">
          <div :for={{l, v} <- @chosen}>
            <dt>{l}</dt><dd>{v}</dd>
          </div>
        </dl>
        <h3 class="create-next__subtitle">Fixed</h3>
        <dl class="create-next__facts">
          <div :for={{l, v} <- @fixed_rows}>
            <dt>{l}</dt><dd>{v}</dd>
          </div>
        </dl>
      </section>
    </div>
    """
  end

  defp fixed_rows(kind, chain, supply, minimum, sched) do
    [
      {"Supply", supply.words},
      {"Auction · pool · #{if kind == :memestock, do: "creator", else: "treasury"}",
       Enum.map_join(supply.parts, " · ", &"#{&1.share}%")},
      {"Minimum raise", minimum},
      {"Bidding opens", "#{LaunchChain.time_estimate(chain, sched.opens)} after launch"},
      {"Auction length", LaunchChain.time_estimate(chain, sched.length)},
      {"Pool liquidity", "Locked forever"},
      {"Launch fee", "None"}
    ]
  end

  defp fees(:memestock, chain) do
    FeeSchedule.lanes(chain, :v2)
    |> Enum.map(fn l ->
      {pct, "%"} = Float.parse(l.rate)

      %{
        label: l.label,
        rate: l.rate,
        percent: pct,
        note: "Of #{FeeSchedule.charged_on(l.charged_on)}, to #{l.receiver}."
      }
    end)
    |> with_widths()
  end

  defp fees(:revstake, _) do
    with_widths([
      %{
        label: "Regent",
        rate: "1.00%",
        percent: 1.0,
        note: "REGENT goes directly to REGENT staking; launch tokens go to the Regent Safe."
      },
      %{
        label: "Token stakers",
        rate: "2.00%",
        percent: 2.0,
        note: "Of every trade, sent to the token's staking, which sends 2% of it to Regent."
      },
      %{
        label: "Pool fee",
        rate: "0.30%",
        percent: 0.3,
        note: "What the locked liquidity earns is added to the token's staking rewards."
      }
    ])
  end

  defp with_widths(fees) do
    largest = fees |> Enum.map(& &1.percent) |> Enum.max()
    Enum.map(fees, &Map.put(&1, :width, round(&1.percent / largest * 100)))
  end

  defp schedule(:revstake, :base), do: RevstakeLaunchActions.schedule()
  defp schedule(:memestock, chain), do: LaunchActions.schedule(chain)

  defp supply(:memestock, chain),
    do: %{
      words: "1 billion",
      parts: [
        %{
          key: :auction,
          label: "Auction",
          amount: "497.5 million",
          share: 49.75,
          note: "Winning bidders claim what they bought."
        },
        %{
          key: :pool,
          label: "Trading pool",
          amount: "497.5 million",
          share: 49.75,
          note:
            "At the final price, the stock raised funds liquidity at every price; any stock left over from rounding is added to the REGENT stakers' fee. Remaining reserve is liquidity in the token alone, for prices above the opening token price. Both are locked forever."
        },
        %{
          key: :creator,
          label: "You, the creator",
          amount: "5 million",
          share: 0.5,
          note:
            "Released to you #{LaunchActions.release(chain)} from graduation. Anyone can send the release, and it always pays you."
        }
      ]
    }

  defp supply(:revstake, :base),
    do: %{
      words: "100 billion",
      parts: [
        %{
          key: :auction,
          label: "Auction",
          amount: "20 billion",
          share: 20,
          note: "Winning bidders claim what they bought."
        },
        %{
          key: :pool,
          label: "Trading pool",
          amount: "Up to 10 billion",
          share: 10,
          note: "Paired with up to half the REGENT raised and locked forever."
        },
        %{
          key: :creator,
          label: "Your treasury",
          amount: "70 billion",
          share: 70,
          note:
            "Released over 365 days from graduation, with the unpaired reserve and auction rounding leftovers."
        }
      ]
    }

  defp milestones(chain, %{opens: o, length: len, claim: c, pool: p}) do
    ends = o + len

    [
      %{
        at: "At launch",
        label: "Your token is created",
        note: "Its auction times are fixed now."
      },
      %{at: after_launch(chain, o), label: "Bidding opens", note: "Anyone can bid from here."},
      %{
        at: after_launch(chain, ends),
        label: "Bidding ends",
        note: "The final price is set, and every bid still buying at it wins tokens."
      },
      %{
        at: after_launch(chain, ends + c),
        label: "Tokens can be claimed",
        note: "Winning bidders claim the tokens they bought."
      },
      %{
        at: after_launch(chain, ends + p),
        label: "Trading opens",
        note:
          "The locked trading pool can open, and anyone can open it. From then the token can be bought and sold."
      }
    ]
  end

  defp after_launch(chain, blocks) do
    m = chain |> LaunchChain.seconds(blocks) |> Kernel./(60) |> round()

    [{div(m, 1440), "day"}, {div(rem(m, 1440), 60), "hour"}, {rem(m, 60), "minute"}]
    |> Enum.reject(&(elem(&1, 0) == 0))
    |> Enum.map_join(" ", fn {n, u} -> "#{n} #{u}#{if n != 1, do: "s"}" end)
    |> Kernel.<>(" after launch")
  end
end
