defmodule RegentsWeb.Techtree.BuildingOnLive do
  @moduledoc """
  Ecosystem engineering briefs under `/techtree/building-on-primeintellect` and
  `/techtree/building-on-nvidia`.

  Each brief is backed by a validated `Regents.Techtree.PartnerBrief` Ash
  embedded resource (`Regents.Techtree.PartnerBriefs`) and dynamically joins
  live receipts from `Regents.Techtree.Experiments` and signed post-quantum
  proofs from `Regents.Techtree.PostMath.Registry` so published numbers,
  SHA-256 digests, and caveats never drift from `/techtree/results` or
  `/techtree/formal`.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [field: 1, opening: 1]

  import RegentsWeb.Techtree.CoreComponents,
    only: [command_block: 1, nemo_relay_cli_lines: 0, nemo_relay_cli_text: 0]

  import RegentsWeb.Techtree.PageCopy, only: [page_copy: 1]

  alias Regents.Techtree.{Experiments, PartnerBriefs}
  alias RegentsWeb.Techtree.Components.BookCall
  alias RegentsWeb.Techtree.{Format, Layouts}

  @impl true
  def mount(_params, _session, socket) do
    brief = PartnerBriefs.fetch!(socket.assigns.live_action)
    experiments = PartnerBriefs.linked_experiments(brief)
    proofs = PartnerBriefs.linked_proofs(brief)

    {:ok,
     assign(socket,
       page_title: brief.title,
       brief: brief,
       experiments: experiments,
       proofs: proofs,
       mailto: PartnerBriefs.mailto(brief),
       expanded_receipts: MapSet.new()
     )}
  end

  @impl true
  def handle_event("toggle_receipt", %{"id" => id}, socket) do
    known? = Enum.any?(socket.assigns.experiments, &(&1.id == id))

    expanded =
      if known? do
        toggle_set(socket.assigns.expanded_receipts, id)
      else
        socket.assigns.expanded_receipts
      end

    {:noreply, assign(socket, expanded_receipts: expanded)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @doc "Renders one partner brief as clean, self-contained Markdown for `Accept: text/markdown`."
  @spec markdown(atom()) :: String.t()
  def markdown(slug) do
    brief = PartnerBriefs.fetch!(slug)
    experiments = PartnerBriefs.linked_experiments(brief)
    proofs = PartnerBriefs.linked_proofs(brief)

    [
      "# #{brief.title}",
      brief.promise,
      brief.more,
      metrics_markdown(brief.metrics),
      findings_markdown(brief.findings),
      proofs_markdown(proofs, brief.slug),
      experiments_markdown(experiments),
      stack_markdown(brief.stack),
      exclusions_markdown(brief.exclusions, brief.next_anchor_note),
      contact_markdown(brief)
    ]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n\n")
    |> Kernel.<>("\n")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="partner-opening"
        eyebrow={@brief.eyebrow}
        title={@brief.title}
        line={@brief.promise}
        more={@brief.more}
        shape={@brief.shape}
        icon={@brief.icon}
        book_call={false}
      >
        <:actions>
          <a class="rg-button rg-button--primary" href={@brief.primary_cta_href}>
            {@brief.primary_cta_label}
          </a>
          <a class="rg-button rg-button--secondary" href={@brief.other_partner_href}>
            {@brief.other_partner_label}
          </a>
        </:actions>
        <div class="mk-opening__tools"><.page_copy variant="secondary" /></div>
      </.opening>

      <.metrics_section metrics={@brief.metrics} partner_name={@brief.partner_name} />
      <.findings_section findings={@brief.findings} />
      <.formal_proofs_section :if={@proofs != []} proofs={@proofs} brief_slug={@brief.slug} />
      <.receipts_section
        experiments={@experiments}
        expanded_receipts={@expanded_receipts}
      />
      <.stack_section stack={@brief.stack} partner_name={@brief.partner_name} />
      <.honest_scope_section
        exclusions={@brief.exclusions}
        next_anchor_note={@brief.next_anchor_note}
        total_experiments={length(Experiments.list())}
      />
      <.contact_band brief={@brief} mailto={@mailto} />
    </Layouts.page>
    """
  end

  attr :metrics, :list, required: true
  attr :partner_name, :string, required: true

  defp metrics_section(assigns) do
    ~H"""
    <section id="telemetry" class="mk-section" aria-labelledby="telemetry-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Verified telemetry</p>
        <h2 id="telemetry-title">Headline numbers on {@partner_name}</h2>
        <p>
          Every figure below comes directly from logged GPU runs, sealed container checks, or
          committed formal proofs — paired with its exact failure mode and scope caveat below.
        </p>
      </header>
      <ul class="bo-tallies">
        <li :for={metric <- @metrics} class="bo-tally">
          <p class="bo-tally__value">{metric.value}</p>
          <p class="bo-tally__label">{metric.label}</p>
          <p class="bo-tally__note">{metric.note}</p>
          <div class="bo-tally__foot">
            <a class="bo-tally__cta" href={metric.href}>
              Result &amp; Trace <span aria-hidden="true">→</span>
            </a>
          </div>
        </li>
      </ul>
    </section>
    """
  end

  attr :findings, :list, required: true

  defp findings_section(assigns) do
    ~H"""
    <section id="findings" class="mk-section" aria-labelledby="findings-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Empirical &amp; systems findings</p>
        <h2 id="findings-title">What held up under stress testing</h2>
        <p>
          Each finding states the exact baseline or failure mode we triggered, the verified fix,
          where it is locked in code, and where the evidence stops.
        </p>
      </header>
      <div class="bo-findings">
        <.finding_card :for={finding <- @findings} finding={finding} />
      </div>
    </section>
    """
  end

  attr :finding, :map, required: true

  defp finding_card(assigns) do
    ~H"""
    <article id={"finding-#{@finding.id}"} class="bo-finding">
      <header class="bo-finding__head">
        <div>
          <p class="bo-finding__meta">
            <span>{@finding.eyebrow}</span>
            <span aria-hidden="true">·</span>
            <span>{@finding.lane}</span>
          </p>
          <h3 class="bo-finding__title">{@finding.title}</h3>
        </div>
        <span class="exp-stat-badge bo-finding__badge">{@finding.stat_badge}</span>
      </header>

      <p class="bo-finding__summary">{@finding.summary}</p>

      <div :if={@finding.evidence_rows != []} class="bo-table-wrap">
        <table class="bo-table">
          <thead>
            <tr>
              <th scope="col">Measurement</th>
              <th scope="col">Baseline / failure mode</th>
              <th scope="col">Verified result</th>
              <th scope="col">Delta / proof</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @finding.evidence_rows}>
              <th scope="row">{row.label}</th>
              <td data-label="Baseline / failure mode">{row.baseline}</td>
              <td data-label="Verified result">{row.result}</td>
              <td class="bo-table__delta" data-label="Delta / proof">{row.delta}</td>
            </tr>
          </tbody>
        </table>
      </div>

      <div class="bo-finding__notes">
        <p class="bo-finding__repro">
          <strong>Reproduce:</strong> {@finding.reproduction_hint}
        </p>
        <p class="bo-finding__caveat">
          <strong>Caveat:</strong> {@finding.caveat}
        </p>
      </div>

      <footer class="bo-finding__links">
        <a
          :if={@finding.experiment_id}
          class="text-link"
          href={"/techtree/results?open=#{@finding.experiment_id}#experiment-#{@finding.experiment_id}"}
        >
          Inspect full experiment receipt <span aria-hidden="true">→</span>
        </a>
        <a
          :if={@finding.formal_module}
          class="text-link"
          href="/techtree/services/swarm-verify"
        >
          Run {@finding.formal_module} in WASM <span aria-hidden="true">→</span>
        </a>
        <a
          :if={@finding.formal_module}
          class="text-link"
          href="/techtree/formal?prover=everystate"
        >
          View signed PQ proof <span aria-hidden="true">→</span>
        </a>
      </footer>
    </article>
    """
  end

  attr :proofs, :list, required: true
  attr :brief_slug, :atom, required: true

  defp formal_proofs_section(assigns) do
    ~H"""
    <section id="formal-proofs" class="mk-section" aria-labelledby="formal-proofs-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Live registry · Post-quantum signed</p>
        <h2 id="formal-proofs-title">Committed Everystate formal proofs</h2>
        <p>
          Loaded directly from <code>Regents.Techtree.PostMath.Registry</code>. Every bundle is
          verified byte-for-byte against its TLA+ spec, model config, and conformance trace in <code>mix regents.verify_contracts</code>.
        </p>
      </header>
      <div class="bo-proof-grid">
        <article
          :for={proof <- @proofs}
          id={"formal-proof-#{proof.summary.spec_module}"}
          class="bo-proof-card"
        >
          <div class="bo-proof-card__top">
            <h3>{proof.summary.spec_module}</h3>
            <span class="exp-stat-badge">{proof.signer_algorithm}</span>
          </div>
          <dl class="bo-proof-facts">
            <div>
              <dt>Verdict</dt>
              <dd>{proof.summary.verdict} (Everystate {proof.summary.everystate_version})</dd>
            </div>
            <div>
              <dt>States / depth</dt>
              <dd>
                {Format.int(proof.summary.distinct_states)} distinct · depth {Format.int(
                  proof.summary.max_depth
                )}
              </dd>
            </div>
            <div>
              <dt>Planted bugs caught</dt>
              <dd>
                {Format.int(proof.summary.planted_bugs_caught)} / {Format.int(
                  proof.summary.planted_bugs_total
                )}
              </dd>
            </div>
            <div>
              <dt>Traces conforming</dt>
              <dd>
                {Format.int(proof.summary.traces_conforming)} / {Format.int(
                  proof.summary.traces_total
                )}
              </dd>
            </div>
          </dl>
          <p class="bo-proof-card__digest">
            <span>Report digest</span>
            <code>{proof.report_digest}</code>
          </p>
          <div class="bo-finding__links">
            <a class="text-link" href="/techtree/services/swarm-verify">
              Check in browser (WASM) <span aria-hidden="true">→</span>
            </a>
            <a class="text-link" href="/techtree/formal?prover=everystate">
              Open in Formal Registry <span aria-hidden="true">→</span>
            </a>
          </div>
        </article>
      </div>
      <div :if={@brief_slug == :nvidia} id="nemo-relay-cli-handoff" class="bo-cli-handoff">
        <.command_block
          id="copy-nvidia-nemo-relay-cli"
          label="NeMo-Relay → Everystate → PQ sign"
          lines={nemo_relay_cli_lines()}
        />
      </div>
    </section>
    """
  end

  attr :experiments, :list, required: true
  attr :expanded_receipts, :any, required: true

  defp receipts_section(assigns) do
    ~H"""
    <section id="receipts" class="mk-section" aria-labelledby="receipts-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Linked catalog receipts</p>
        <h2 id="receipts-title">Underlying runs from Published Results</h2>
        <p>
          Pulled live from <code>Regents.Techtree.Experiments</code> so arm scores, held-out trial
          counts, SHA-256 package digests, and caveats stay identical to <a href="/techtree/results">/techtree/results</a>.
        </p>
      </header>
      <div class="exp-list bo-receipts">
        <.receipt_card
          :for={exp <- @experiments}
          exp={exp}
          expanded?={MapSet.member?(@expanded_receipts, exp.id)}
        />
      </div>
    </section>
    """
  end

  attr :exp, :map, required: true
  attr :expanded?, :boolean, required: true

  defp receipt_card(assigns) do
    ~H"""
    <article id={"receipt-#{@exp.id}"} class="exp-card">
      <div class="exp-card__head">
        <div>
          <p class="exp-card__meta">
            <span>{@exp.campaign}</span>
            <span aria-hidden="true">·</span>
            <span>{Enum.map_join(@exp.lanes, " / ", &Experiments.lane_label/1)}</span>
            <span aria-hidden="true">·</span>
            <span>{Format.plural(@exp.held_out_trials, "trial", "trials")}</span>
          </p>
          <h3 class="exp-card__title" title={@exp.title}>{@exp.title}</h3>
          <p class="exp-card__question">{@exp.question}</p>
        </div>
        <div class="exp-card__status">
          <span class="exp-stat-badge">{@exp.stat_badge}</span>
          <span>{@exp.verdict_label}</span>
        </div>
      </div>

      <div class="exp-bars" role="list" aria-label={"Arm comparison for #{@exp.title}"}>
        <div
          :for={arm <- @exp.arms}
          role="listitem"
          class={["exp-bar", "exp-bar--#{arm.role}"]}
        >
          <span class="exp-bar__label">{arm.label}</span>
          <span class="exp-bar__track" aria-hidden="true">
            <span class="exp-bar__fill" style={"width: #{bar_width(arm.percent)}%"}></span>
          </span>
          <span class="exp-bar__figure">
            <span class="exp-bar__pct">{format_pct(arm.percent)}</span>
            <span class="exp-bar__count">{arm.count}</span>
          </span>
          <span class="exp-bar__note">{arm.note}</span>
        </div>
      </div>

      <div class="exp-card__foot">
        <a class="text-link" href={"/techtree/results?open=#{@exp.id}#experiment-#{@exp.id}"}>
          Open full entry on Results <span aria-hidden="true">→</span>
        </a>
        <button
          type="button"
          class="exp-action-btn"
          phx-click="toggle_receipt"
          phx-value-id={@exp.id}
          aria-expanded={to_string(@expanded?)}
          aria-controls={"receipt-drawer-#{@exp.id}"}
        >
          {if @expanded?, do: "Hide breakdown & receipt", else: "Show breakdown & receipt"}
        </button>
      </div>

      <div :if={@expanded?} id={"receipt-drawer-#{@exp.id}"} class="bo-drawer">
        <div class="bo-table-wrap">
          <table class="bo-table">
            <thead>
              <tr>
                <th :for={col <- @exp.breakdown_columns} scope="col">{col}</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={[head | cells] <- @exp.breakdown_rows}>
                <th scope="row">{head}</th>
                <td :for={{col, cell} <- Enum.zip(tl(@exp.breakdown_columns), cells)} data-label={col}>
                  {cell}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <dl class="bo-receipt-meta">
          <div>
            <dt>Model &amp; hardware</dt>
            <dd>{@exp.model} · {@exp.hardware}</dd>
          </div>
          <div>
            <dt>Merge / repo receipt</dt>
            <dd>{@exp.verification.merge_delta}</dd>
          </div>
          <div :if={@exp.verification.package_sha256}>
            <dt>Artifact SHA-256</dt>
            <dd>
              <code>{@exp.verification.package_sha256}</code>
              <span :if={@exp.verification.package_name}>
                ({@exp.verification.package_name})
              </span>
            </dd>
          </div>
        </dl>
        <ul :if={@exp.caveats != []} class="bo-drawer__caveats">
          <li :for={caveat <- @exp.caveats}>{caveat}</li>
        </ul>
      </div>
    </article>
    """
  end

  attr :stack, :list, required: true
  attr :partner_name, :string, required: true

  defp stack_section(assigns) do
    ~H"""
    <section id="stack" class="mk-section" aria-labelledby="stack-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Upstream integration surface</p>
        <h2 id="stack-title">What we run from {@partner_name}</h2>
        <p>
          Every repository, model, or prover named below is exercised directly in our verification
          or training pipelines — linked to its upstream source.
        </p>
      </header>
      <dl class="mk-tools bo-stack-list">
        <div :for={item <- @stack}>
          <dt>
            <a
              class="mk-tools__name"
              href={item.repo_url}
              target="_blank"
              rel="noopener noreferrer"
            >
              {item.name}
            </a>
            <span class="mk-tools__maker"> · {item.maker}</span>
            <span class="mk-status-word bo-stack__status">{status_label(item.status)}</span>
          </dt>
          <dd>
            <p>{item.role}</p>
            <p class="bo-stack__proof">{item.proof_note}</p>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :exclusions, :list, required: true
  attr :next_anchor_note, :string, required: true
  attr :total_experiments, :integer, required: true

  defp honest_scope_section(assigns) do
    ~H"""
    <section id="honest-scope" class="mk-section mk-split" aria-labelledby="honest-scope-title">
      <header class="mk-section__head">
        <p class="mk-eyebrow">Honest scope</p>
        <h2 id="honest-scope-title">What we intentionally left off this page</h2>
        <p>
          {if @total_experiments == 1,
            do: "1 Uplift Factory run stays",
            else: "All #{Format.int(@total_experiments)} Uplift Factory runs stay"} public on <a href="/techtree/results">/techtree/results</a>,
          including customer-facing synthetic checks. We excluded the items beside this note from
          this engineering brief because they are synthetic, small-sample, or non-adversarial.
        </p>
        <p class="bo-next-anchor">{@next_anchor_note}</p>
      </header>
      <ul class="mk-status mk-status--prose bo-exclusions">
        <li :for={exclusion <- @exclusions}>
          <strong>{exclusion.item}</strong>
          <p>{exclusion.reason}</p>
        </li>
      </ul>
    </section>
    """
  end

  attr :brief, :map, required: true
  attr :mailto, :string, required: true

  defp contact_band(assigns) do
    ~H"""
    <section id="contact" class="mk-band mk-dark mk-contact" aria-labelledby="contact-title">
      <.field id="partner-contact-field" scene="glow" class="mk-band__field" />
      <div class="mk-band__copy">
        <p class="mk-eyebrow">Collaborate</p>
        <h2 id="contact-title">Talk to the engineers who ran these</h2>
        <p class="mk-band__line">{@brief.contact_line}</p>
        <div class="mk-band__actions">
          <a class="rg-button rg-button--primary" href={@mailto}>Email build@regents.sh</a>
          <BookCall.book_call variant={:secondary} />
          <a class="rg-button rg-button--secondary" href={@brief.other_partner_href}>
            {@brief.other_partner_label}
          </a>
        </div>
      </div>
    </section>
    """
  end

  defp toggle_set(set, item) do
    if MapSet.member?(set, item), do: MapSet.delete(set, item), else: MapSet.put(set, item)
  end

  defp bar_width(value),
    do: value |> Format.clamp_pct() |> :erlang.float_to_binary(decimals: 2)

  defp format_pct(value) when is_number(value),
    do: Format.fixed(Format.clamp_pct(value), 1) <> "%"

  defp format_pct(_), do: "—"

  defp status_label(:tested), do: "Tested"
  defp status_label(:shipped), do: "Shipped"

  defp metrics_markdown(metrics) do
    lines =
      Enum.map_join(
        metrics,
        "\n",
        &"- **#{&1.value}** — #{&1.label} (#{&1.note}) · [Result & Trace](#{&1.href})"
      )

    "## Verified telemetry\n\n#{lines}"
  end

  defp findings_markdown(findings) do
    sections =
      Enum.map_join(findings, "\n\n", fn finding ->
        rows =
          Enum.map_join(finding.evidence_rows, "\n", fn r ->
            "| #{r.label} | #{r.baseline} | #{r.result} | #{r.delta} |"
          end)

        table =
          "| Measurement | Baseline / failure mode | Verified result | Delta / proof |\n" <>
            "| --- | --- | --- | --- |\n" <> rows

        """
        ### #{finding.title} (#{finding.stat_badge})

        *#{finding.eyebrow} · #{finding.lane}*

        #{finding.summary}

        #{table}

        - **Reproduce:** #{finding.reproduction_hint}
        - **Caveat:** #{finding.caveat}
        """
        |> String.trim()
      end)

    "## Empirical & systems findings\n\n#{sections}"
  end

  defp proofs_markdown([], _slug), do: ""

  defp proofs_markdown(proofs, slug) do
    lines =
      Enum.map_join(proofs, "\n", fn proof ->
        s = proof.summary

        "- **#{s.spec_module}** (`#{proof.signer_algorithm}`, `#{s.verdict}`): " <>
          "#{Format.plural(s.distinct_states, "distinct state", "distinct states")} (depth #{Format.int(s.max_depth)}), " <>
          "#{Format.int(s.planted_bugs_caught)}/#{Format.int(s.planted_bugs_total)} #{if s.planted_bugs_total == 1, do: "planted bug", else: "planted bugs"} caught, " <>
          "#{Format.int(s.traces_conforming)}/#{Format.int(s.traces_total)} #{if s.traces_total == 1, do: "trace", else: "traces"} conforming · `#{proof.report_digest}`"
      end)

    handoff =
      if slug == :nvidia do
        "\n\n### NeMo-Relay → Everystate → PQ sign\n\n```sh\n#{nemo_relay_cli_text()}\n```"
      else
        ""
      end

    "## Committed Everystate formal proofs\n\n#{lines}#{handoff}"
  end

  defp experiments_markdown(experiments) do
    lines =
      Enum.map_join(experiments, "\n", fn exp ->
        "- **#{exp.title}** (#{exp.campaign}, #{exp.stat_badge}, #{Format.plural(exp.held_out_trials, "trial", "trials")}): " <>
          "#{exp.stat_detail} — [Receipt](/techtree/results?open=#{exp.id}#experiment-#{exp.id})"
      end)

    "## Linked experiment receipts\n\n#{lines}"
  end

  defp stack_markdown(stack) do
    lines =
      Enum.map_join(stack, "\n", fn item ->
        "- [#{item.name}](#{item.repo_url}) (#{item.maker}, #{status_label(item.status)}): " <>
          "#{item.role} #{item.proof_note}"
      end)

    "## Upstream integration surface\n\n#{lines}"
  end

  defp exclusions_markdown(exclusions, next_anchor) do
    lines =
      Enum.map_join(exclusions, "\n", fn ex ->
        "- **#{ex.item}:** #{ex.reason}"
      end)

    "## Honest scope: what we intentionally left off\n\n#{lines}\n\n#{next_anchor}"
  end

  defp contact_markdown(brief) do
    "## Contact\n\n#{brief.contact_line} #{BookCall.markdown(PartnerBriefs.mailto(brief))}\n\n" <>
      "See also: [#{brief.other_partner_label}](#{brief.other_partner_href}) · " <>
      "[Published Results](/techtree/results) · [Formal Registry](/techtree/formal)"
  end
end
