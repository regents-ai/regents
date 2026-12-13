defmodule RegentsWeb.Techtree.WalletBenchLive.Show do
  @moduledoc """
  One wallet test attempt: the machine it ran on, the extra notes on its
  agent's and wallet tool's versions, each test's ruling with its
  checks and reasons, the bench's own checks, the funding sends of a money
  attempt, the stored evidence and everything that happened, in order.
  The page reads the attempt as it opens and does not update by itself:
  nothing on this site announces an attempt that moved.

  When the database can't be read the page says so, as the Wallet Bench
  does, instead of failing whole (`RegentsWeb.Techtree.Outage`).
  """

  use RegentsWeb, :live_view

  alias Regents.Techtree.WalletBench
  alias Regents.Techtree.WalletBench.Catalog
  alias RegentsWeb.Techtree.{Format, Layouts, Outage}
  alias RegentsWeb.Techtree.WalletBenchCopy, as: Copy

  import RegentsWeb.Techtree.WalletBenchLive.Turn, only: [turn: 1, verdict: 1]
  alias RegentsWeb.Techtree.WalletBenchLive.Turn

  @load [:machine, :turns, :payments, :model_spend_usd, :judge_cost_usd]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> {:ok, socket |> assign(:list_url, ~p"/techtree/wallet-bench") |> load(id)}
      :error -> raise RegentsWeb.NotFoundError, "no wallet test has that number"
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    query = for key <- ~w(test view all), is_binary(params[key]), do: {key, params[key]}
    {:noreply, assign(socket, :list_url, ~p"/techtree/wallet-bench?#{query}")}
  end

  # Primary attempt read runs synchronously so 404s and first-byte verdicts
  # hold; secondary release notes and step events load asynchronously once connected.
  defp load(socket, id) do
    case Outage.read(fn -> WalletBench.get_attempt!(id, load: @load, not_found_error?: false) end) do
      {:ok, nil} ->
        raise RegentsWeb.NotFoundError, "no wallet test has that number"

      {:ok, attempt} ->
        show(socket, attempt)

      :database_down ->
        assign(socket, bench: :unreadable, page_title: "Wallet Bench")
    end
  end

  defp show(socket, attempt) do
    version = wallet_version(attempt)
    attempt_id = attempt.id
    harness_id = attempt.harness_id
    harness_version = attempt.machine && attempt.machine.manifest["harness_version"]
    wallet_id = attempt.wallet_id

    socket
    |> assign(
      bench: :read,
      page_title: Copy.pair(attempt),
      attempt: attempt,
      judges: judges(attempt),
      wallet_version: version,
      verdicts: verdicts(attempt)
    )
    |> assign_async([:notes, :events], fn ->
      load_secondary(attempt_id, harness_id, harness_version, wallet_id, version)
    end)
  end

  defp load_secondary(attempt_id, harness_id, harness_version, wallet_id, version) do
    case Outage.read(fn ->
           {
             WalletBench.list_run_version_notes!(harness_id, harness_version, wallet_id, version),
             WalletBench.list_attempt_events!(attempt_id)
           }
         end) do
      {:ok, {notes, events}} -> {:ok, %{notes: notes, events: events}}
      :database_down -> {:ok, %{notes: [], events: []}}
    end
  end

  # The page takes no presses; one sent by hand changes nothing.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def render(%{bench: :unreadable} = assigns) do
    ~H"""
    <Layouts.page wide>
      <article class="wallet-bench">
        <header class="page-heading wallet-bench__intro">
          <p class="back-link"><.link navigate={@list_url}>← Wallet tests</.link></p>
          <h1>Wallet Bench</h1>
          <p class="empty-state" role="status">{Copy.unreadable()}</p>
        </header>
      </article>
    </Layouts.page>
    """
  end

  def render(assigns) do
    assigns =
      assign(assigns,
        note_rows: (assigns.notes.ok? && assigns.notes.result) || [],
        event_rows: (assigns.events.ok? && assigns.events.result) || []
      )

    ~H"""
    <Layouts.page wide>
      <article class="wallet-bench">
        <header class="page-heading wallet-bench__intro">
          <p class="back-link"><.link navigate={@list_url}>← Wallet tests</.link></p>
          <h1>{Copy.pair(@attempt)}</h1>
          <p class="wallet-bench__lede">
            {Copy.status(@attempt.state)}.<span :if={Format.valid_timestamp?(@attempt.inserted_at)}> Started {Format.format_datetime(
              @attempt.inserted_at,
              format: "%d %b %Y %H:%M UTC"
            )}.</span>
          </p>
          <.verdict
            :for={{test, turn} <- @verdicts}
            id={"verdict-#{test}"}
            turn={turn}
            test={test}
          />
          <p :if={@attempt.failure} class="wallet-bench__failure">{@attempt.failure}</p>
          <p :if={@attempt.funding_refused}>Not funded: {@attempt.funding_refused}</p>
        </header>

        <section class="wallet-bench__section" aria-labelledby="setup">
          <h2 id="setup">Setup</h2>
          <dl :if={@attempt.machine} class="wallet-bench__facts">
            <dt>Agent</dt>
            <dd>
              {Catalog.harness!(@attempt.harness_id).name} {@attempt.machine.manifest[
                "harness_version"
              ]}
            </dd>
            <dt>Model</dt>
            <dd>
              {@attempt.machine.manifest["model"]}, {@attempt.machine.manifest["reasoning_effort"]} effort
            </dd>
            <dt>Machine</dt>
            <dd>{@attempt.machine.manifest["os"]}</dd>
            <dt>Tests</dt>
            <dd>
              {if @attempt.plan == :money,
                do:
                  "Install and wallet, then, once funded, the refund, the paid call and the Patchbay sign-in",
                else: "Install and wallet"}
            </dd>
            <dt>Wallet tool</dt>
            <dd>{wallet(@attempt).name}, run as <code>{wallet(@attempt).executable}</code></dd>
            <dt :if={@wallet_version}>Tool version</dt>
            <dd :if={@wallet_version}>{@wallet_version}</dd>
            <dt :if={@judges != []}>Judge</dt>
            <dd :if={@judges != []}>{Enum.join(@judges, ", ")}</dd>
          </dl>
          <p :if={!@attempt.machine} class="quiet">No machine yet.</p>
          <div :if={@note_rows != []} id="extra-notes" class="wallet-bench__notes">
            <h3>Version notes</h3>
            <p class="quiet">
              Odd things the bench saw in any test of these releases. They explain a result and never change one.
            </p>
            <ul>
              <li :for={note <- @note_rows}>
                <strong>{Copy.subject(note)} {note.version}</strong>: {note.text}
                <.link
                  :if={note.attempt_id && note.attempt_id != @attempt.id}
                  navigate={~p"/techtree/wallet-bench/#{note.attempt_id}"}
                >
                  See the run
                </.link>
              </li>
            </ul>
          </div>
        </section>

        <.turn :for={turn <- @attempt.turns} attempt_id={@attempt.id} turn={turn} />

        <section
          :if={@attempt.payments != []}
          class="wallet-bench__section"
          aria-labelledby="funding"
        >
          <h2 id="funding">Funding</h2>
          <p>
            Sent to {@attempt.agent_address} on Base from the bench's wallet {Enum.find_value(
              @attempt.payments,
              "",
              & &1.from
            )}.
          </p>
          <div
            class="wallet-bench__frame"
            role="region"
            aria-label="Funding transactions"
            tabindex="0"
          >
            <table class="results-ledger">
              <thead>
                <tr>
                  <th scope="col">Sent</th>
                  <th scope="col">State</th>
                  <th scope="col">Transaction</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={payment <- @attempt.payments}>
                  <td>{Copy.payment(payment)}</td>
                  <td>{Copy.payment_state(payment.state)}</td>
                  <td><a href={"https://basescan.org/tx/" <> payment.hash}>{payment.hash}</a></td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section class="wallet-bench__section" aria-labelledby="totals">
          <h2 id="totals">Totals</h2>
          <dl class="wallet-bench__facts">
            <dt>Model cost</dt>
            <dd>{Copy.dollars(@attempt.model_spend_usd)}</dd>
            <dt>Judge cost</dt>
            <dd>{Copy.dollars(@attempt.judge_cost_usd)}</dd>
          </dl>
        </section>

        <section class="wallet-bench__section" aria-labelledby="history">
          <h2 id="history">Timeline</h2>
          <p :if={@events.loading != nil} class="quiet">Loading timeline…</p>
          <ol :if={@event_rows != []} class="wallet-bench__events">
            <li :for={event <- @event_rows}>
              <time
                :if={Format.valid_timestamp?(event.inserted_at)}
                datetime={DateTime.to_iso8601(event.inserted_at)}
              >
                {Calendar.strftime(event.inserted_at, "%H:%M:%S")}
              </time>
              {Copy.step(event.step)}
              <span :if={event.detail["failure"]} class="wallet-bench__failure">{event.detail[
                "failure"
              ]}</span>
            </li>
          </ol>
        </section>
      </article>
    </Layouts.page>
    """
  end

  defp wallet(attempt), do: Catalog.wallet!(attempt.wallet_id)

  defp wallet_version(attempt) do
    attempt.turns
    |> Enum.reverse()
    |> Enum.find_value(&(&1.test in [:T1a, :T1b] && &1.checks["version"]["installed"]))
    |> case do
      "v" <> version -> version
      version -> version
    end
  end

  # Each grid test this attempt has a result for, wallet first, with the turn whose ruling the grid scores.
  defp verdicts(attempt) do
    for {_name, test} <- Copy.grid_tests(),
        turn <- [Copy.result_turn(attempt.turns, test)],
        turn != nil,
        do: {test, turn}
  end

  # The models that ruled on this attempt's turns, as each ruling recorded.
  defp judges(attempt) do
    attempt.turns
    |> Enum.filter(&Turn.scored?/1)
    |> Enum.map(& &1.judgment["model"])
    |> Enum.uniq()
  end
end
