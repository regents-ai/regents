defmodule RegentsWeb.Techtree.HomeLive do
  @moduledoc """
  The home page, in seven parts: the promise with Book Call, naming whose open
  tools the work is built on; the four services as cards with their price
  levels and the tools each uses under their status (`RegentsWeb.Techtree.Services`);
  Factory, the four things a first run on Prime Intellect's Model Factory
  needs, in order, each with the service that delivers it, then the guide
  (`/techtree/docs/factory`) and Model Factory's own page; the demonstrations, every
  published comparison side by side (`Regents.Techtree.Train.Comparisons`), each with
  its two figures, its verdict, its page and the Skill's own links, whatever
  the verdict; how a project runs, in
  six steps; the open-source projects we build on, under each maker's logo or
  name, each with what it does in a Techtree job and its status, all drawn
  from `Services.libraries/0` so the two never differ; and Contact: a last
  Book Call and an email.

  The page's own parts read no database; only the header reads the visitor's
  account (`RegentsWeb.Live.Session`). The page renders whole and still as the
  server draws it.
  """

  use RegentsWeb, :live_view

  alias RegentsWeb.Techtree.Layouts

  import RegentsWeb.Techtree.Components.Marketing, only: [field: 1, price: 1]

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.AdoptionGate
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Components.{TelemetryCard, Tour, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format, Services}

  alias RegentsWeb.Techtree.Components.{
    AdoptionGateEvidence,
    BookCall,
    Enquiry,
    InstantSkillsStudio,
    UpliftProcess
  }

  alias RegentsWeb.Techtree.TrainCopy, as: Copy

  @demos_page_size 12

  @tour [
    %{
      target: "#pilot-scope-cta",
      title: "Pilot",
      text:
        "Scope one production workflow in 15 minutes and lock a held-out benchmark and fixed cap upfront."
    },
    %{
      target: "#demonstration-title",
      title: "Proof",
      text: "Inspect reproducible before-and-after runs on public Skills with honest verdicts."
    },
    %{
      target: "#process-steps",
      title: "Process",
      text:
        "Every project follows the same six measured stages from intake to reproducible handover."
    },
    %{
      target: "#services-title",
      title: "Levers",
      text:
        "After your baseline, Techtree pulls only the smallest lever that pays back—Skill, Eval, Env, or Model."
    },
    %{
      target: "#factory-steps",
      title: "Factory",
      text: "See the four open-stack assets ready for vLLM or Prime Intellect Model Factory."
    }
  ]

  @title "Evaluate and improve one agent workflow."
  @promise "Bring one production agent workflow and 20–100 real examples. We run a multi-repeat " <>
             "baseline, lock a held-out evaluation split, deliver a reproducible before/after " <>
             "improvement measuring Task Success and Cost per Successful Task, and hand over " <>
             "an adoption and rollback kit with one local rerun command—100% artifact ownership, " <>
             "zero vendor lock-in."
  @services_line "Every pilot starts from the same baseline and held-out benchmark. After measuring " <>
                   "where your workflow actually fails or overspends, we pull the smallest lever " <>
                   "that pays back—Skill, Eval, Environment, or open-weight specialist."
  @pilot_highlights [
    {"Measures",
     "Task Success and Cost per Successful Task across multi-repeat baseline and frozen held-out test splits."},
    {"Honest verdict guarantee",
     "If a cheaper model, a Skill edit, or your existing baseline wins, we report the honest verdict and stop—never hype."},
    {"Ownership & fixed cap",
     "100% artifact ownership, rollback kit, and one local rerun command. Fixed cap quoted upfront on a 15-minute call before work begins."}
  ]
  @factory_line "Prime Intellect’s Model Factory gives companies the GPU infrastructure and control " <>
                  "plane frontier labs run. Techtree is the applied uplift and verification team " <>
                  "built natively on its open stack: we deliver the four assets your first run needs — " <>
                  "ready for your own vLLM servers or Prime Intellect’s hosted clusters with zero rewrite."
  # What the first factory run needs, in order, and the service that delivers each.
  @factory [
    {"Test", :evals,
     "A multi-repeat Verifiers suite on held-out cases, screened with AutoFA and NeMo-Relay for scoring variance and prompt-injection failure modes."},
    {"Tasks", :environments,
     "Sealed offline Docker tasks in Verifiers or Harbor format, screened against network_mode=none, oracle=1.0, nop=0.0, reward-hacking, git-history lookup, and AutoFA tamper checks before training touches them."},
    {"Baseline", :skills,
     "Multi-repeat scores for what you run today, plus model-tuned Skills gated against cross-size regressions. If a cheaper model or Skill wins, we say so."},
    {"Recipe & Weights", :models,
     "PEFT LoRA specialists (3B–14B SFT, held-out-split-isolated distillation (train/val/held-out overlap checked by digest), or single- and multi-turn verifier-reward RL) plus bundled serve/ configs and native prime-rl recipes ready for vLLM or Prime Intellect."}
  ]
  @factory_after "Once live, real production failures convert into reviewed tasks and rerun against " <>
                   "the exact same test — compounding your edge every release. Across our stress tests " <>
                   "and Campaign 4 GPU runs, 4B and single-L4 14B specialists beat 32B-Thinking up to " <>
                   "91.23%–98.4% (11–23× faster, 12–29× fewer tokens), and multi-turn prime-rl lifted " <>
                   "4B tool-using coding/ops 7.5× on unseen episodes (p = 2.97e-04)."
  @factory_note "Techtree is independent of Prime Intellect and builds natively on its open tools."
  @model_factory "https://www.primeintellect.ai/model-factory"
  @demonstrations_line "Diagnostic accuracy proofs Techtree ran on public Skills, not customer work. Each compares " <>
                         "the Skill as published with the version chosen to improve it on " <>
                         "held-out final-test cases (pass rate only — see the paired Cost per Successful Task ledger below). " <>
                         "When the test does not establish a difference, we report the result as inconclusive."
  @process_line "Every project runs in the same six steps."
  @process [
    {"Intake", "You bring real examples of the work, and the failures you already know about."},
    {"Success",
     "We agree what better means, how it is scored and the budget cap, before anything runs."},
    {"Baseline",
     "We measure what you run today, several times over, and set the cases for the final test aside."},
    {"Improve",
     "We make one change, to a Skill, an eval, an environment or a model, within the limits agreed up front."},
    {"Final test",
     "We test the revision on held-out cases using the same setup as the baseline."},
    {"Handover",
     "You keep the result, a report of what changed and what it costs to run, and one command that reruns the test."}
  ]
  @stack_line "Tools we’ve tested and integrations we’re planning."
  @closing "Bring one production workflow and 20–100 real examples. Agree a fixed cap upfront on a 15-minute scoping call before work begins."
  @mailto "mailto:build@regents.sh"

  @impl true
  def mount(params, session, socket) do
    book_call_url = BookCall.address()
    comparisons = Comparisons.list()

    if connected?(socket) do
      case Identity.human_actor(socket) do
        %{human_account_id: id} when is_integer(id) ->
          Phoenix.PubSub.subscribe(Regents.PubSub, Factory.account_orders_topic(id))

        _ ->
          :ok
      end
    end

    socket =
      assign(socket,
        page_title: "App",
        client_key: session["client_tag"],
        title: @title,
        promise: @promise,
        pilot_highlights: @pilot_highlights,
        pilot_cta_href: book_call_url || "#begin",
        pilot_cta_external: is_binary(book_call_url),
        services_line: @services_line,
        services: Services.all(),
        other_services: Services.others(),
        factory_line: @factory_line,
        factory: factory(),
        factory_after: @factory_after,
        factory_note: @factory_note,
        model_factory: @model_factory,
        comparisons: comparisons,
        adoption_gate_cards: AdoptionGate.evidence_cards(comparisons),
        demos_page: 1,
        uplift_targets: UpliftProcess.home_targets(comparisons),
        uplift_model: UpliftProcess.resolve_home_model(nil, comparisons),
        demonstrations_line: @demonstrations_line,
        process_line: @process_line,
        process: @process,
        stack_line: @stack_line,
        status_line: Services.status_line(),
        makers: makers(),
        closing: @closing,
        mailto: @mailto,
        tour: @tour
      )

    socket =
      if BreakUi.enabled?() do
        case BreakUi.mode(params) do
          :demo -> socket
          mode -> assign(socket, BreakUiFixtures.home_assigns(mode))
        end
      else
        socket
      end

    {:ok, socket}
  end

  # One demonstration's label: whose public Skill, and the final test's size.
  defp about(%{skill: skill, split: split, repeats: repeats}),
    do:
      "#{skill.maker}’s public Skill, on #{Format.plural(split.final, "final-test case", "final-test cases")} asked #{Format.plural(repeats, "time", "times")} each."

  @doc "Techtree's home page as Markdown: the same parts, in the same order."
  @spec markdown() :: String.t()
  def markdown do
    services =
      Enum.map_join(Services.all(), "\n", fn service ->
        tool_names = Enum.map_join(service.tools, ", ", &Services.label/1)

        "- [#{service.name}](#{Services.path(service.id)}): #{service.promise} " <>
          "Price level: #{service.price} of 4. Tools: #{tool_names}"
      end)

    others =
      Enum.map_join(Services.others(), "\n", fn service ->
        "- [#{service.name}](#{Services.path(service.id)}): #{service.promise}"
      end)

    factory_steps =
      factory()
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {step, index} ->
        "#{index}. #{step.label} ([#{step.name}](#{step.path})): #{step.line}"
      end)

    process =
      @process
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {{name, line}, index} -> "#{index}. #{name}: #{line}" end)

    makers_md =
      Enum.map_join(makers(), "\n", fn maker ->
        "- #{maker.name}\n" <>
          Enum.map_join(maker.projects, "\n", fn project ->
            "  - [#{Services.label(project)}](#{project.href}) " <>
              "(#{Services.status_name(project.status)}): #{project.line}"
          end)
      end)

    pilot_md =
      Enum.map_join(@pilot_highlights, "\n", fn {label, detail} ->
        "- **#{label}:** #{detail}"
      end)

    """
    # Techtree — #{@title}

    #{@promise}

    ## Workflow Uplift Pilot (5 Founding Pilot Slots · Fixed Cap Quoted Upfront)

    #{pilot_md}

    - [New Article: Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke](/articles/three-days-inside-techtree-and-uplift-factory) · [Scope a Pilot (15 min)](#{BookCall.address() || "/techtree/app#begin"}) · [Architecture Map & Tours](/techtree/architecture) · [Frontier Environment Exchange](/techtree/environments) · [Experimental Procedures Paper](/techtree/procedures) · [See Reproducible Before/After Proof](/techtree#demonstrations) · [Trust boundaries](/docs/trust-boundaries)
    #{demonstrations_markdown(Comparisons.list())}
    ## Process

    #{@process_line}

    #{process}

    ## Under the hood: delivery levers we choose from after your baseline

    #{@services_line}

    #{services}
    #{others}

    ## Factory

    #{@factory_line}

    #{factory_steps}

    #{@factory_after}

    #{@factory_note}

    [16,126-trial proof](/techtree/blog/uplift-factory-four-lanes-proof) · [Building on Prime Intellect](/techtree/building-on-primeintellect) · [Building on NVIDIA](/techtree/building-on-nvidia) · [Factory guide](/techtree/docs/factory) · [Model Factory](#{@model_factory})

    ## Built on

    #{@stack_line} #{Services.status_line()}

    #{makers_md}

    ## Contact

    #{@closing} #{BookCall.markdown(@mailto)}

    ## Pages

    - [Pricing](/techtree/pricing): free local tools, the Skills promotion, and managed projects.
    - [Results](/techtree/results): published Results and comparisons, each with how to check it.
    - [Docs](/techtree/docs): run Techtree locally, check a Result and publish one.
    - [Trust boundaries](/docs/trust-boundaries): evidence taxonomy and threat-model matrix.
    - [About](/techtree/about), [Changelog](/techtree/changelog), [Privacy](/privacy) and [Terms](/terms)

    ## Agents

    - [/techtree/skill.md](/techtree/skill.md): the Techtree skill, for an agent to install.
    - [/techtree/agents.md](/techtree/agents.md): the agent guide: the release to install and every step.
    - [/llms.txt](/llms.txt): the short start for agents.
    - [/openapi.json](/openapi.json): every public API address, typed.
    - [/sitemap.xml](/sitemap.xml): every public page.
    """
  end

  defp demonstrations_markdown([]), do: ""

  defp demonstrations_markdown(comparisons) do
    items =
      Enum.map_join(comparisons, "\n", fn comparison ->
        %{final: final, skill: skill} = comparison

        """
        ### #{skill.name}

        #{about(comparison)}

        - Original: #{Copy.percent(final.original)}
        - Revised: #{Copy.percent(final.improved)}
        - Verdict: #{Copy.verdict_name(comparison)}. #{Copy.verdict(comparison)}

        [Results](/techtree/train/#{comparison.slug}) · #{if skill.improved_github_url, do: "[Improved Skill](#{skill.improved_github_url}) · ", else: ""}[Base Skill](#{skill.github_url}) · [skills.sh](#{skill.skills_sh_url})
        """
      end)

    """

    ## Demonstrations

    #{@demonstrations_line}

    #{items}
    """
  end

  @impl true
  def handle_event("select_uplift_target", %{"target" => key}, socket) do
    model = UpliftProcess.resolve_home_model(key, socket.assigns.comparisons)
    {:noreply, assign(socket, :uplift_model, model)}
  end

  def handle_event("demos_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :demos_page, Format.parse_page(page))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    demos_pagination =
      Format.paginate(assigns.comparisons, Map.get(assigns, :demos_page, 1), @demos_page_size)

    assigns = assign(assigns, :demos_pagination, demos_pagination)

    ~H"""
    <Layouts.page wide flush>
      <section id="hero" class="mk-hero" aria-labelledby="hero-title">
        <RegentsWeb.Techtree.Components.Landscape.hero_glow />
        <div class="mk-hero__copy">
          <a
            id="techtree-app-new-article-badge"
            class="mk-hero__announcement"
            href="/articles/three-days-inside-techtree-and-uplift-factory"
          >
            <span class="mk-hero__announcement-badge">
              New Article<span class="visually-hidden">:</span>
            </span>
            <span class="mk-hero__announcement-text">
              Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke
            </span>
            <span class="mk-hero__announcement-arrow" aria-hidden="true">→</span>
          </a>
          <h1 id="hero-title" class="mk-hero__display">
            {@title}
          </h1>
          <p class="mk-hero__lede">{@promise}</p>
          <RegentsWeb.Techtree.Components.Landscape.landscape header />
          <article
            id="pilot-offer"
            class="mk-pilot"
            aria-labelledby="pilot-offer-title"
          >
            <div class="mk-pilot__head">
              <h2 id="pilot-offer-title" class="mk-pilot__title">
                One Focused Pilot · Fixed Cap Quoted Upfront
              </h2>
              <span class="mk-pilot__badge">5 Founding Pilot Slots · Quote-Only</span>
            </div>
            <dl class="mk-pilot__grid">
              <div :for={{label, detail} <- @pilot_highlights}>
                <dt>{label}</dt>
                <dd>{detail}</dd>
              </div>
            </dl>
            <div class="mk-hero__actions">
              <a
                id="techtree-app-instant-skill-cta"
                href="/techtree/services/skills#skills-instant-checkout"
                class="rg-button rg-button--primary"
              >
                Improve a Skill ($1 · instant)
              </a>
              <a
                id="pilot-scope-cta"
                class="rg-button rg-button--secondary"
                href={@pilot_cta_href}
                target={if @pilot_cta_external, do: "_blank"}
                rel={if @pilot_cta_external, do: "noopener"}
              >
                Scope a Pilot (15 min)
                <span :if={@pilot_cta_external} class="visually-hidden">, opens in a new tab</span>
              </a>
              <a
                id="techtree-app-architecture-cta"
                href="/techtree/architecture"
                class="rg-button rg-button--secondary"
              >
                Architecture Map &amp; Tours
              </a>
              <a
                id="techtree-app-procedures-cta"
                href="/techtree/procedures"
                class="rg-button rg-button--secondary"
              >
                Experimental Procedures Paper
              </a>
              <a
                id="techtree-app-exchange-cta"
                href="/techtree/environments"
                class="rg-button rg-button--secondary"
              >
                Frontier Environment Exchange
              </a>
              <a href="#demonstration" class="rg-button rg-button--secondary">
                {if @comparisons == [],
                  do: "Skill diagnostics",
                  else: "See Reproducible Before/After Proof"}
              </a>
              <Tour.start_button for="techtree-tour" />
            </div>
            <p class="mk-pilot__trust">
              <a href="/docs/trust-boundaries" class="text-link">
                Evidence taxonomy &amp; trust boundaries <span aria-hidden="true">→</span>
              </a>
            </p>
          </article>
        </div>
      </section>

      <section class="mk-section">
        <AdoptionGateEvidence.evidence_section
          id="techtree-app-evidence-storefront"
          surface={:app}
          cards={@adoption_gate_cards}
        />
      </section>

      <section class="mk-section">
        <InstantSkillsStudio.before_after_aha id="home-before-after-aha" />
      </section>

      <section
        id="demonstration"
        class="mk-section"
        aria-labelledby="demonstration-title"
      >
        <header class="mk-section__head">
          <h2 id="demonstration-title">Held-out Skill diagnostics</h2>
          <p :if={@comparisons != []}>{@demonstrations_line}</p>
          <p :if={@comparisons == []} id="demonstration-empty" class="empty-state">
            No public Skill demonstrations are available yet.
          </p>
        </header>
        <div
          :if={@comparisons != []}
          id="demonstration-list"
          class="mk-offer mk-offer--three mk-demos"
          phx-hook="TelemetryDeck"
        >
          <.demonstration
            :for={{comparison, index} <- Enum.with_index(@demos_pagination.items)}
            comparison={comparison}
            index={index}
          />
        </div>
        <CoreComponents.pager
          id="demonstrations-pager"
          pagination={@demos_pagination}
          event="demos_page"
          noun="demonstrations"
        />
        <aside
          :if={@comparisons != []}
          id="demonstration-cost-ledger"
          class="mk-ledger"
          aria-labelledby="demonstration-cost-ledger-title"
        >
          <h3 id="demonstration-cost-ledger-title">
            Cost per Successful Task accounting (paired workflow ledger)
          </h3>
          <p>
            Public Skill demonstrations above verify held-out diagnostic accuracy. Customer pilots
            separately measure ongoing execution cost across passes, failures, and retries divided
            by distinct successful original tasks (<strong>undefined</strong> when 0 tasks succeed,
            never $0):
          </p>
          <div class="mk-ledger__table-wrap">
            <table class="mk-ledger__table">
              <thead>
                <tr>
                  <th scope="col">Paired run (illustrative)</th>
                  <th scope="col">Execution spend (incl. retries)</th>
                  <th scope="col">Distinct successful tasks</th>
                  <th scope="col">Cost per successful task</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>Baseline workflow (100 tasks)</td>
                  <td>$4.00</td>
                  <td>80</td>
                  <td><strong>$0.05</strong></td>
                </tr>
                <tr>
                  <td>Lower-spend / lower-pass candidate (−25% spend)</td>
                  <td>$3.00</td>
                  <td>50</td>
                  <td><strong>$0.06</strong> (+20% worse)</td>
                </tr>
                <tr>
                  <td>Zero-success failure run</td>
                  <td>$3.00</td>
                  <td>0</td>
                  <td><strong>undefined</strong> (never $0)</td>
                </tr>
              </tbody>
            </table>
          </div>
          <p class="mk-ledger__footnote">
            Illustrative accounting example. One-time pilot fees are separated from ongoing
            execution spend, with provider pricing dated 2026-12-07.
          </p>
        </aside>
      </section>

      <section id="process" class="mk-section" aria-labelledby="process-title">
        <header class="mk-section__head">
          <p class="mk-eyebrow">Live uplift workflow</p>
          <h2 id="process-title">Process</h2>
          <p>{@process_line}</p>
        </header>
        <UpliftProcess.workbench
          id="home-uplift-process"
          model={@uplift_model}
          targets={@uplift_targets}
          select_event="select_uplift_target"
        />
        <ol class="mk-sequence" id="process-steps">
          <li :for={{{name, line}, index} <- Enum.with_index(@process, 1)}>
            <span class="mk-sequence__index">0{index}</span>
            <h3>{name}</h3>
            <p>{line}</p>
          </li>
        </ol>
      </section>

      <section id="services" class="mk-section" aria-labelledby="services-title">
        <header class="mk-section__head">
          <h2 id="services-title">
            Under the hood: delivery levers we choose from after your baseline
          </h2>
          <p>{@services_line}</p>
        </header>
        <p :if={@services == []} class="empty-state" role="status">
          No delivery levers listed yet.
        </p>
        <ul :if={@services != []} class="mk-services" id="services-list" phx-hook="TelemetryDeck">
          <li
            :for={{service, index} <- Enum.with_index(@services)}
            id={"service-#{service.id}"}
            class={"mk-service mk-service--#{service.id}"}
            data-tcard
            data-card-tone={service_tone(service.id, index)}
            data-card-interactive
          >
            <div class="mk-service__top">
              <div class="mk-service__mark">
                <.field id={"service-#{service.id}-field"} scene="backdrop" class="mk-service__field" />
                <Regent.Icons.icon name={service.icon} class="mk-service__icon" />
              </div>
              <TelemetryCard.glyph kind={TelemetryCard.glyph_for(index)} />
            </div>
            <div class="mk-service__words">
              <h3>
                <.link navigate={Services.path(service.id)} class="mk-service__link">
                  {service.name}
                </.link>
              </h3>
              <p>{service.promise}</p>
              <dl class="mk-service__tools">
                <div :for={{status, tools} <- Services.by_status(service.tools)}>
                  <dt>{Services.status_name(status)}</dt>
                  <dd>
                    <span :for={tool <- tools} class="mk-service__tool">
                      {Services.label(tool)}
                    </span>
                  </dd>
                </div>
              </dl>
              <div class="mk-service__foot">
                <.price level={service.price} />
                <Regent.Icons.icon name="arrow-right" class="mk-service__arrow" />
              </div>
            </div>
          </li>
        </ul>
        <ul
          :if={@other_services != []}
          class="mk-services mk-services--others"
          id="services-other-list"
          phx-hook="TelemetryDeck"
        >
          <li
            :for={{service, index} <- Enum.with_index(@other_services)}
            id={"service-#{service.id}"}
            class={"mk-service mk-service--#{service.id}"}
            data-tcard
            data-card-tone={service_tone(service.id, index + 4)}
            data-card-interactive
          >
            <div class="mk-service__top">
              <div class="mk-service__mark">
                <.field id={"service-#{service.id}-field"} scene="backdrop" class="mk-service__field" />
                <Regent.Icons.icon name={service.icon} class="mk-service__icon" />
              </div>
              <TelemetryCard.glyph kind={TelemetryCard.glyph_for(index + 1)} />
            </div>
            <div class="mk-service__words">
              <h3>
                <.link navigate={Services.path(service.id)} class="mk-service__link">
                  {service.name}
                </.link>
              </h3>
              <p>{service.promise}</p>
              <div class="mk-service__foot">
                <span class="mk-service__tool">Specialist lever</span>
                <Regent.Icons.icon name="arrow-right" class="mk-service__arrow" />
              </div>
            </div>
          </li>
        </ul>
      </section>

      <section id="factory" class="mk-section" aria-labelledby="factory-title">
        <header class="mk-section__head">
          <h2 id="factory-title">Factory</h2>
          <p>{@factory_line}</p>
        </header>
        <ol
          id="factory-steps"
          class="mk-sequence mk-sequence--four"
        >
          <li
            :for={{step, index} <- Enum.with_index(@factory, 1)}
            id={"factory-#{step.id}"}
          >
            <span class="mk-sequence__index">0{index}</span>
            <h3>{step.label}</h3>
            <p>{step.line}</p>
            <.link navigate={step.path} class="text-link">
              {step.name} <span aria-hidden="true">→</span>
            </.link>
          </li>
        </ol>
        <ValueCards.value_cards
          id="techtree-app-factory-cards"
          label="Techtree factory and proof primitives"
          layout="compact"
          cards={
            ValueCardCatalog.cards([
              :tt_climbs,
              :tt_signed_bundles,
              :tt_offline_verify,
              :tt_environments,
              :tt_verifier,
              :tt_rl
            ])
          }
        />
        <div class="mk-factory__after">
          <p>{@factory_after}</p>
          <p class="mk-factory__note">{@factory_note}</p>
          <p class="mk-links">
            <.link navigate={~p"/techtree/blog/uplift-factory-four-lanes-proof"} class="text-link">
              16,126-trial proof <span aria-hidden="true">→</span>
            </.link>
            <.link navigate={~p"/techtree/building-on-primeintellect"} class="text-link">
              Building on Prime Intellect <span aria-hidden="true">→</span>
            </.link>
            <.link navigate={~p"/techtree/building-on-nvidia"} class="text-link">
              Building on NVIDIA <span aria-hidden="true">→</span>
            </.link>
            <.link navigate={~p"/techtree/docs/factory"} class="text-link">
              Factory guide <span aria-hidden="true">→</span>
            </.link>
            <a href={@model_factory} class="text-link" rel="noopener">
              Model Factory <span aria-hidden="true">↗</span>
            </a>
          </p>
        </div>
      </section>

      <section id="stack" class="mk-section mk-stack" aria-labelledby="stack-title">
        <header class="mk-section__head">
          <h2 id="stack-title">Built on</h2>
          <p>{@stack_line} {@status_line}</p>
        </header>
        <p :if={@makers == []} class="empty-state" role="status">
          No upstream integrations listed yet.
        </p>
        <ul :if={@makers != []} id="stack-list" class="mk-stack__list" phx-hook="TelemetryDeck">
          <li
            :for={{maker, index} <- Enum.with_index(@makers)}
            id={"maker-#{maker.id}"}
            class="mk-maker"
            data-tcard
            data-card-tone={TelemetryCard.tone_for(index)}
          >
            <h3 :if={has_logo?(maker.logo)} class="mk-maker__plate" aria-label={maker.name}>
              <img
                class={["mk-maker__logo", "mk-maker__logo--#{maker.id}"]}
                src={maker.logo.src}
                alt={maker.name}
                width={maker.logo.width}
                height={maker.logo.height}
                data-img-fallback="nameplate"
              />
              <span class="mk-maker__fallback" data-img-fallback-target hidden>{maker.name}</span>
            </h3>
            <h3 :if={!has_logo?(maker.logo)} class="mk-maker__plate mk-maker__plate--name">
              {maker.name}
            </h3>
            <ul class="mk-maker__projects">
              <li :for={project <- maker.projects} data-status={project.status}>
                <span class="mk-maker__name">
                  <a href={project.href} class="text-link">
                    <span><span class="mk-maker__of">{project.maker}’s</span> {project.name}</span>
                  </a>
                  <Regent.Primitives.status tone="neutral" class="mk-status-word">
                    {Services.status_name(project.status)}
                  </Regent.Primitives.status>
                </span>
                <span class="mk-maker__job">{project.line}</span>
              </li>
            </ul>
          </li>
        </ul>
      </section>

      <section id="begin" class="mk-closing mk-dark" aria-labelledby="begin-title">
        <.field id="begin-field" scene="glow" class="mk-closing__field" />
        <div class="mk-closing__copy">
          <h2 id="begin-title">Contact</h2>
          <p class="mk-closing__line">{@closing}</p>
          <div class="mk-hero__actions">
            <BookCall.book_call />
            <a class="rg-button rg-button--secondary" href={@mailto}>Email us</a>
          </div>
          <.live_component
            :if={!Regents.read_only?()}
            module={Enquiry}
            id="home-enquiry"
            service={nil}
            client_key={@client_key}
          />
        </div>
      </section>
      <Tour.tour id="techtree-tour" name="techtree-app" steps={@tour} />
    </Layouts.page>
    """
  end

  attr :comparison, :map, required: true
  attr :index, :integer, default: 0

  # One demonstration in its one measure: each version's share of attempts
  # solved on the final test, the verdict those figures earn, and its links.
  defp demonstration(assigns) do
    %{final: %{original: orig, improved: imp}} = assigns.comparison
    orig_pct = side_pct(orig)
    imp_pct = side_pct(imp)

    assigns =
      assign(assigns,
        about: about(assigns.comparison),
        bar_rows: [
          %{label: "Original", value: Copy.percent(orig), pct: orig_pct, highlight?: false},
          %{
            label: "Revised",
            value: Copy.percent(imp),
            pct: imp_pct,
            highlight?: assigns.comparison.verdict == :improved
          }
        ]
      )

    ~H"""
    <section
      id={"demonstration-#{@comparison.slug}"}
      aria-labelledby={"demonstration-#{@comparison.slug}-title"}
      data-verdict={@comparison.verdict}
      data-tcard
      data-card-tone={TelemetryCard.tone_for(@index)}
      data-card-interactive
    >
      <div class="rg-tcard__top">
        <p class="rg-tcard__caption">{Copy.model_name(@comparison)}</p>
        <TelemetryCard.glyph kind={TelemetryCard.glyph_for(@index)} />
      </div>
      <TelemetryCard.bar_track
        rows={@bar_rows}
        class="mk-demos__bars"
        label={"Held-out pass rate comparison for #{@comparison.skill.name}"}
      />
      <h3 id={"demonstration-#{@comparison.slug}-title"} title={@comparison.skill.name}>
        {@comparison.skill.name}
      </h3>
      <p>{@about}</p>
      <dl
        id={"demonstration-#{@comparison.slug}-figures"}
        class="mk-tallies"
      >
        <div>
          <dt>Original</dt>
          <dd data-telemetry-count>{Copy.percent(@comparison.final.original)}</dd>
        </div>
        <div>
          <dt>Revised</dt>
          <dd data-telemetry-count>{Copy.percent(@comparison.final.improved)}</dd>
        </div>
      </dl>
      <p class="mk-demos__verdict">
        <Regent.Primitives.status
          tone={if(@comparison.verdict == :improved, do: "success", else: "neutral")}
          class="mk-status-word"
        >
          {Copy.verdict_name(@comparison)}
        </Regent.Primitives.status>
        <span>{Copy.verdict(@comparison)}</span>
      </p>
      <p class="mk-links">
        <.link navigate={~p"/techtree/train/#{@comparison.slug}"} class="text-link">
          Results <span aria-hidden="true">→</span>
        </.link>
        <a
          :if={@comparison.skill.improved_github_url}
          href={@comparison.skill.improved_github_url}
          class="text-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          Improved Skill <span aria-hidden="true">↗</span>
        </a>
        <a
          href={@comparison.skill.github_url}
          class="text-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          Base Skill <span aria-hidden="true">↗</span>
        </a>
        <a
          href={@comparison.skill.skills_sh_url}
          class="text-link"
          target="_blank"
          rel="noopener noreferrer"
        >
          skills.sh <span aria-hidden="true">↗</span>
        </a>
      </p>
    </section>
    """
  end

  # What the first factory run needs, each with the service that delivers it.
  defp factory do
    for {label, id, line} <- @factory do
      %{id: id, label: label, name: Services.fetch!(id).name, path: Services.path(id), line: line}
    end
  end

  # Whose open-source projects we build on, in `Services.libraries/0`'s order:
  # each maker's own logo, unchanged (`priv/static/images/techtree/built-on/`), or its
  # name where we have no logo file, over its projects. These are the only
  # logos on the site.
  defp makers do
    Services.libraries()
    |> Enum.chunk_by(& &1.maker)
    |> Enum.map(fn [%{maker: name} | _] = projects ->
      %{
        id: name |> String.downcase() |> String.replace(" ", "-"),
        name: name,
        logo: logo(name),
        projects: projects
      }
    end)
  end

  @impl true
  def handle_info({:account_order_updated, _order_id}, socket) do
    {:noreply, RegentsWeb.TabBadge.notify(socket, reason: "order_updated")}
  end

  defp logo("Prime Intellect"),
    do: %{src: ~p"/images/techtree/built-on/prime-intellect.svg", width: 899, height: 161}

  defp logo("NVIDIA"),
    do: %{src: ~p"/images/techtree/built-on/nvidia.svg", width: 2560, height: 1440}

  defp logo("Nous Research"),
    do: %{src: ~p"/images/techtree/built-on/nous-research.svg", width: 200, height: 280}

  defp logo(_maker), do: nil

  defp has_logo?(%{src: src}) when is_binary(src), do: String.trim(src) != ""
  defp has_logo?(_), do: false

  defp side_pct(%{solved: solved, attempts: attempts}) when is_number(attempts) and attempts > 0,
    do: Float.round(Format.share_pct(solved, attempts), 1)

  defp side_pct(_), do: 0.0

  defp service_tone(:skills, _idx), do: 1
  defp service_tone(:evals, _idx), do: 4
  defp service_tone(:environments, _idx), do: 3
  defp service_tone(:models, _idx), do: 6
  defp service_tone(:security, _idx), do: 5
  defp service_tone(:swarm_verify, _idx), do: 2
  defp service_tone(:forecasting, _idx), do: 3
  defp service_tone(_other, idx), do: TelemetryCard.tone_for(idx)
end
