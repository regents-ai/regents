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
  account (`RegentsWeb.Live.Session`). The moving parts are the hooks in
  `assets/js/techtree/marketing`; every one of them starts from the page as
  the server drew it, which is whole and still.
  """

  use RegentsWeb, :live_view

  alias RegentsWeb.Techtree.Layouts

  import RegentsWeb.Techtree.Components.Marketing, only: [field: 1, price: 1]

  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.Components.{BookCall, Enquiry}
  alias RegentsWeb.Techtree.Services
  alias RegentsWeb.Techtree.TrainCopy, as: Copy

  @title "Own your agent uplift."
  @promise "Stop renting slow, unpredictable frontier calls for the workflows you repeat every day. " <>
             "Techtree builds model-tuned Skills, multi-repeat Evals, sealed offline Docker Environments, " <>
             "and fast open-weight specialists on Prime Intellect’s Verifiers, Harbor, and prime-rl — " <>
             "proven on unseen held-out cases, with 100% artifact ownership and zero vendor lock-in."
  @services_line "One compounding uplift ladder from Regents Labs — start with a fast Gate 0 baseline " <>
                   "or Skill, reuse the exact same Verifiers suite in sealed Docker Environments, and " <>
                   "train open-weight specialists only when the numbers prove payback."
  @factory_line "Prime Intellect’s Model Factory gives companies the GPU infrastructure and control " <>
                  "plane frontier labs run. Techtree is the applied uplift and verification team " <>
                  "built natively on its open stack: we deliver the four assets your first run needs — " <>
                  "ready for your own vLLM servers or Prime Intellect’s hosted clusters with zero rewrite."
  # What the first factory run needs, in order, and the service that delivers each.
  @factory [
    {"Test", :evals,
     "A blind, multi-repeat Verifiers suite on unseen cases (with verified, injection-tested scoring). It governs every prompt, Skill, and model release."},
    {"Tasks", :environments,
     "Sealed offline Docker tasks (network_mode=none, oracle=1.0, nop=0.0) in Verifiers or Harbor format — verified hack-free before training touches them."},
    {"Baseline", :skills,
     "Multi-repeat scores for what you run today, plus model-tuned Skills gated against cross-size regressions. If a cheaper model or Skill wins, we say so."},
    {"Recipe & Weights", :models,
     "PEFT LoRA specialists (3B–14B SFT, zero-leakage distillation, or single- and multi-turn verifier-reward RL) plus bundled serve/ configs and native prime-rl recipes ready for vLLM or Prime Intellect."}
  ]
  @factory_after "Once live, real production failures convert into reviewed tasks and rerun against " <>
                   "the exact same test — compounding your edge every release. Across our stress tests " <>
                   "and Campaign 4 GPU runs, 4B and single-L4 14B specialists beat 32B-Thinking up to " <>
                   "91.23%–98.4% (11–23× faster, 12–29× fewer tokens), and multi-turn prime-rl lifted " <>
                   "4B tool-using coding/ops 7.5× on unseen episodes (p = 2.97e-04)."
  @factory_note "Techtree is independent of Prime Intellect and builds natively on its open tools."
  @model_factory "https://www.primeintellect.ai/model-factory"
  @demonstrations_line "Runs Techtree did itself on public Skills, not customer work. Each compares " <>
                         "the Skill as published with the version chosen to improve it, on " <>
                         "final-test cases kept apart from the improvement. When the test does " <>
                         "not establish a difference between the two versions, we report the " <>
                         "result as inconclusive."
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
  @closing "Bring one repeated workflow and 20–100 examples. Start with a scoped Gate 0 diagnostic or jump straight into a lane."
  @mailto "mailto:build@regents.sh"

  @impl true
  def mount(_params, session, socket) do
    {:ok,
     assign(socket,
       page_title: "Own your agent uplift",
       client_key: session["client_tag"],
       title: @title,
       promise: @promise,
       services_line: @services_line,
       services: Services.all(),
       other_services: Services.others(),
       factory_line: @factory_line,
       factory: factory(),
       factory_after: @factory_after,
       factory_note: @factory_note,
       model_factory: @model_factory,
       comparisons: Comparisons.list(),
       demonstrations_line: @demonstrations_line,
       process_line: @process_line,
       process: @process,
       stack_line: @stack_line,
       status_line: Services.status_line(),
       makers: makers(),
       closing: @closing,
       mailto: @mailto
     )}
  end

  # One demonstration's label: whose public Skill, and the final test's size.
  defp about(%{skill: skill, split: split, repeats: repeats}),
    do:
      "#{skill.maker}’s public Skill, on #{split.final} final-test cases asked #{repeats} times each."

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

    """
    # Techtree

    Improve how your agent handles one task and measure the difference.

    [Explore services](/techtree#services) · [See pricing](/techtree/pricing)

    ## Services

    #{@services_line}

    #{services}
    #{others}

    ## Factory

    #{@factory_line}

    #{factory_steps}

    #{@factory_after}

    #{@factory_note}

    [16,126-trial proof](/techtree/blog/uplift-factory-four-lanes-proof) · [Building on Prime Intellect](/techtree/building-on-primeintellect) · [Building on NVIDIA](/techtree/building-on-nvidia) · [Factory guide](/techtree/docs/factory) · [Model Factory](#{@model_factory})
    #{demonstrations_markdown(Comparisons.list())}
    ## Process

    #{@process_line}

    #{process}

    ## Built on

    #{@stack_line} #{Services.status_line()}

    #{makers_md}

    ## Contact

    #{@closing} #{BookCall.markdown(@mailto)}

    ## Pages

    - [Pricing](/techtree/pricing): free local tools, the Skills promotion, and managed projects.
    - [Results](/techtree/results): published Results and comparisons, each with how to check it.
    - [Docs](/techtree/docs): run Techtree locally, check a Result and publish one.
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

  # The page takes no presses; one sent by hand changes nothing.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <section id="hero" class="mk-hero mk-dark" aria-labelledby="hero-title" data-entrance>
        <.field id="hero-field" scene="glow" class="mk-hero__field" />
        <div class="mk-hero__copy">
          <h1 id="hero-title" class="mk-hero__display" phx-update="ignore" data-entrance-display>
            {@title}
          </h1>
          <p class="mk-hero__lede" data-entrance-part>{@promise}</p>
          <div class="mk-hero__actions" data-entrance-part>
            <BookCall.book_call />
            <a href="#services" class="rg-button rg-button--secondary">Services</a>
            <.link navigate={~p"/techtree/pricing"} class="rg-button rg-button--secondary">
              Pricing
            </.link>
          </div>
        </div>
      </section>

      <section id="services" class="mk-section" aria-labelledby="services-title">
        <header class="mk-section__head">
          <h2 id="services-title">Services</h2>
          <p>{@services_line}</p>
        </header>
        <ul class="mk-services" phx-hook="MarketingStagger" phx-update="ignore" id="services-list">
          <li
            :for={service <- @services}
            id={"service-#{service.id}"}
            class={"mk-service mk-service--#{service.id}"}
            data-stagger
          >
            <div class="mk-service__mark">
              <.field id={"service-#{service.id}-field"} scene="backdrop" class="mk-service__field" />
              <Regent.Icons.icon name={service.icon} class="mk-service__icon" />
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
        >
          <li
            :for={service <- @other_services}
            id={"service-#{service.id}"}
            class={"mk-service mk-service--#{service.id}"}
          >
            <div class="mk-service__mark">
              <.field id={"service-#{service.id}-field"} scene="backdrop" class="mk-service__field" />
              <Regent.Icons.icon name={service.icon} class="mk-service__icon" />
            </div>
            <div class="mk-service__words">
              <h3>
                <.link navigate={Services.path(service.id)} class="mk-service__link">
                  {service.name}
                </.link>
              </h3>
              <p>{service.promise}</p>
              <div class="mk-service__foot">
                <span class="mk-service__tool">Specialist service</span>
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
          phx-hook="MarketingStagger"
          phx-update="ignore"
        >
          <li
            :for={{step, index} <- Enum.with_index(@factory, 1)}
            id={"factory-#{step.id}"}
            data-stagger
          >
            <span class="mk-sequence__index">0{index}</span>
            <h3>{step.label}</h3>
            <p>{step.line}</p>
            <.link navigate={step.path} class="text-link">
              {step.name} <span aria-hidden="true">→</span>
            </.link>
          </li>
        </ol>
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

      <section
        :if={@comparisons != []}
        id="demonstration"
        class="mk-section"
        aria-labelledby="demonstration-title"
      >
        <header class="mk-section__head">
          <p class="mk-eyebrow">Skills</p>
          <h2 id="demonstration-title">Demonstrations</h2>
          <p>{@demonstrations_line}</p>
        </header>
        <div id="demonstration-list" class="mk-offer mk-offer--three mk-demos">
          <.demonstration :for={comparison <- @comparisons} comparison={comparison} />
        </div>
      </section>

      <section id="process" class="mk-section" aria-labelledby="process-title">
        <header class="mk-section__head">
          <h2 id="process-title">Process</h2>
          <p>{@process_line}</p>
        </header>
        <ol class="mk-sequence" phx-hook="MarketingStagger" phx-update="ignore" id="process-steps">
          <li :for={{{name, line}, index} <- Enum.with_index(@process, 1)} data-stagger>
            <span class="mk-sequence__index">0{index}</span>
            <h3>{name}</h3>
            <p>{line}</p>
          </li>
        </ol>
      </section>

      <section id="stack" class="mk-section mk-stack" aria-labelledby="stack-title">
        <header class="mk-section__head">
          <h2 id="stack-title">Built on</h2>
          <p>{@stack_line} {@status_line}</p>
        </header>
        <ul id="stack-list" class="mk-stack__list" phx-hook="MarketingStagger" phx-update="ignore">
          <li :for={maker <- @makers} id={"maker-#{maker.id}"} class="mk-maker" data-stagger>
            <h3 :if={maker.logo} class="mk-maker__plate" aria-label={maker.name}>
              <span class="offscreen">{maker.name}</span>
              <img
                class={["mk-maker__logo", "mk-maker__logo--#{maker.id}"]}
                src={maker.logo.src}
                alt=""
                aria-hidden="true"
                width={maker.logo.width}
                height={maker.logo.height}
              />
            </h3>
            <h3 :if={!maker.logo} class="mk-maker__plate mk-maker__plate--name">{maker.name}</h3>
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
    </Layouts.page>
    """
  end

  attr :comparison, :map, required: true

  # One demonstration in its one measure: each version's share of attempts
  # solved on the final test, the verdict those figures earn, and its links.
  defp demonstration(assigns) do
    assigns = assign(assigns, about: about(assigns.comparison))

    ~H"""
    <section
      id={"demonstration-#{@comparison.slug}"}
      aria-labelledby={"demonstration-#{@comparison.slug}-title"}
      data-verdict={@comparison.verdict}
    >
      <h3 id={"demonstration-#{@comparison.slug}-title"}>{@comparison.skill.name}</h3>
      <p>{@about}</p>
      <dl
        id={"demonstration-#{@comparison.slug}-figures"}
        class="mk-tallies"
        phx-hook="MarketingTally"
        phx-update="ignore"
      >
        <div>
          <dt>Original</dt>
          <dd data-tally>{Copy.percent(@comparison.final.original)}</dd>
        </div>
        <div>
          <dt>Revised</dt>
          <dd data-tally>{Copy.percent(@comparison.final.improved)}</dd>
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

  defp logo("Prime Intellect"),
    do: %{src: ~p"/images/techtree/built-on/prime-intellect.svg", width: 899, height: 161}

  defp logo("NVIDIA"),
    do: %{src: ~p"/images/techtree/built-on/nvidia.svg", width: 2560, height: 1440}

  defp logo("Nous Research"),
    do: %{src: ~p"/images/techtree/built-on/nous-research.svg", width: 200, height: 280}

  defp logo(_maker), do: nil
end
