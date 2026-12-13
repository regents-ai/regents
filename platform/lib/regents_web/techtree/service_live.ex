defmodule RegentsWeb.Techtree.ServiceLive do
  @moduledoc """
  One service's page, from its entry in `RegentsWeb.Techtree.Services`: Skills, Evals,
  Environments and Models under `/techtree/services/<service>`. Skills opens with
  the at-cost upload and published comparisons, then the same sections as the
  others under its own card terms. The services show their process
  as numbered steps (a step that runs something carries its status, Tested or
  Planned, beside its name, and one line says what the two words mean), what
  the customer receives, the open-source tools for the project grouped by
  status (a tool that did a part in a published comparison links to its
  result, `Regents.Techtree.Train.Comparisons`), the shared terms and the service's notes, and its price level
  beside the booking action (Models adds its two comparisons, the part only
  its entry carries); Security at `/techtree/services/security`, with its two
  options (a one-off review and monthly monitoring of sites a team proves it
  owns) and the rules monitoring keeps; and Swarm Verify at
  `/techtree/services/swarm-verify`, with the first workflow it covers in five stages,
  the failures it looks for, its three methods as steps (each Tested), the
  public demonstration they ran on, what you receive and the loop after it,
  its limits and the library it is built on.

  Every page ends on Contact: booking a call (`RegentsWeb.Techtree.Components.BookCall`)
  and an email. Skills, Evals, Environments and Models use those two options.
  """

  use RegentsWeb, :live_view

  alias Regent.Primitives
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format, Layouts, Outage}

  import RegentsWeb.Techtree.Components.Marketing, only: [field: 1, opening: 1]

  alias Regents.Techtree.Billing.SelfServe
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, SkillsX402Promo}
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.Components.{BookCall, Enquiry, SwarmVerifyPlayground, UpliftProcess}
  alias RegentsWeb.Techtree.Services

  @quoted "Contact us for a managed project quote."
  @tools_line "Open-source libraries and hosted services for your project, each named with its maker."
  @skills_title "Improve a Skill"
  @skills_line "We test your Skill, try improvements, and send you a report you can rerun."
  @skills_promo "For this promotion, you pay only our cost."
  @skills_upload "Upload your Skill and test cases in one .tar.gz file, up to 5 MB."
  @skills_quote "See your maximum price before paying by card through Stripe."
  @skills_outcome "If the test shows no improvement, we recommend keeping your original Skill. You still get the test and the report."
  @comparisons_page_size 25
  @tool_results_visible_limit 8

  @impl true
  def mount(_params, session, socket) do
    service = Services.fetch!(socket.assigns.live_action)

    socket =
      assign(socket,
        page_title: service.name,
        client_key: session["client_tag"],
        service: service,
        mailto: mailto(service),
        quoted: @quoted,
        tools_line: @tools_line,
        comparisons: Comparisons.list(),
        comparisons_page: 1,
        status_line: Services.status_line(),
        terms: Services.terms()
      )

    socket =
      if service.id == :skills do
        socket
        |> assign(
          page_title: service.name,
          skills_title: @skills_title,
          skills_line: @skills_line,
          skills_promo: @skills_promo,
          skills_upload: @skills_upload,
          skills_quote: @skills_quote,
          skills_outcome: @skills_outcome,
          terms: skills_terms(),
          skills_request_id: Ecto.UUID.generate(),
          skills_preferred_model: SkillsX402Promo.default_model_id(),
          skills_target_effort: SkillsX402Promo.default_effort(),
          skills_synthesize_env: false,
          skills_repo_url: "",
          skills_upload_error: nil
        )
        |> allow_upload(:skills_materials,
          accept: [".gz"],
          max_entries: 1,
          max_file_size: 5_242_880
        )
      else
        socket
      end

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    if BreakUi.enabled?() do
      case BreakUi.mode(params) do
        :demo ->
          service = Services.fetch!(socket.assigns.live_action)

          {:noreply,
           assign(socket,
             service: service,
             comparisons: Comparisons.list(),
             comparisons_page: 1
           )}

        mode ->
          service = Services.fetch!(socket.assigns.live_action)

          {:noreply,
           socket
           |> assign(service: service, comparisons_page: 1)
           |> assign(BreakUiFixtures.service_assigns(mode, service))}
      end
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("comparisons_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :comparisons_page, Format.parse_page(page))}
  end

  def handle_event("skills_upload_change", params, %{assigns: %{live_action: :skills}} = socket) do
    model =
      case params["preferred_model"] do
        v when is_binary(v) and v != "" -> v
        _ -> socket.assigns.skills_preferred_model
      end

    effort =
      case params["target_effort"] do
        v when v in ["low", "medium", "high"] -> v
        _ -> socket.assigns.skills_target_effort
      end

    synth? = params["synthesize_env"] in ["true", "on", true]

    repo_url =
      case params["repo_url"] do
        v when is_binary(v) -> String.trim(v)
        _ -> socket.assigns.skills_repo_url
      end

    {:noreply,
     assign(socket,
       skills_preferred_model: model,
       skills_target_effort: effort,
       skills_synthesize_env: synth?,
       skills_repo_url: repo_url,
       skills_upload_error: nil
     )}
  end

  def handle_event(
        "skills_upload_remove",
        %{"ref" => ref},
        %{assigns: %{live_action: :skills}} = socket
      ),
      do: {:noreply, cancel_upload(socket, :skills_materials, ref)}

  def handle_event("submit_skills_materials", _, %{assigns: %{live_action: :skills}} = socket) do
    with false <- Regents.read_only?(),
         actor when not is_nil(actor) <- Identity.human_actor(socket),
         {[entry], []} <- uploaded_entries(socket, :skills_materials),
         {:ok, {:ok, order}} <-
           Outage.read(fn ->
             consume_uploaded_entry(socket, entry, &open_skills_promo(&1, socket, actor))
           end) do
      {:noreply, push_navigate(socket, to: ~p"/techtree/account/orders/#{order.id}")}
    else
      {:ok, {:error, error}} ->
        message = Order.format_error(error, "Check the archive and try again.")
        {:noreply, assign(socket, :skills_upload_error, message)}

      :database_down ->
        {:noreply, assign(socket, :skills_upload_error, "Upload unavailable. Try again shortly.")}

      _ ->
        {:noreply,
         assign(socket, :skills_upload_error, "Sign in and choose a .tar.gz file to upload.")}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # LiveView supplies this temporary path after enforcing the upload limit.
  # sobelow_skip ["Traversal.FileModule"]
  defp open_skills_promo(%{path: path}, socket, actor) do
    result =
      with {:ok, bytes} <- File.read(path) do
        repo =
          case String.trim(socket.assigns.skills_repo_url || "") do
            "" -> nil
            url -> url
          end

        Factory.open_skills_promo(
          %{
            request_id: socket.assigns.skills_request_id,
            material_archive: bytes,
            preferred_model: socket.assigns.skills_preferred_model,
            target_effort: socket.assigns.skills_target_effort,
            synthesize_env: socket.assigns.skills_synthesize_env,
            repo_url: repo
          },
          actor: actor
        )
      end

    {:ok, result}
  end

  defp request_link(id),
    do: "[Contact us](/techtree/services/#{id}#contact)"

  defp factory_offer(lane) do
    standard = Services.factory_price(lane)

    price =
      if lane == :models,
        do:
          "#{standard} for the standard tier or #{Services.factory_price(lane, "moe")} for the large MoE tier",
        else: standard

    "Factory price #{price}. Your invoice shows the maximum charge and the refund for a diagnostic result before you pay."
  end

  # The published comparisons a tool did a part in: as the scorer, the check
  # or the reviser, matched by maker and name.
  defp results(%{maker: maker, name: name}, comparisons) do
    Enum.filter(comparisons, fn comparison ->
      Enum.any?(
        [comparison.scorer, comparison.checker, comparison.reviser],
        &match?(%{maker: ^maker, name: ^name}, &1)
      )
    end)
  end

  @doc "A service's page as Markdown: the same words, with the call and the email."
  @spec markdown(atom()) :: String.t()
  def markdown(:skills) do
    comparisons =
      Enum.map_join(Comparisons.list(), "\n", fn comparison ->
        "- [#{comparison.skill.name}](#{comparison_path(comparison)}). #{comparison_summary(comparison)}"
      end)

    head = """
    # #{@skills_title}

    #{@skills_line} #{@skills_promo}

    ## Your Skill

    #{@skills_upload} #{@skills_quote} #{@skills_outcome}

    [Upload a Skill](/techtree/services/skills#service-enquiry-skills)

    ## Call-less API (Base x402, Tempo MPP & Stripe Checkout)

    Any developer or AI agent can submit directly without an account or sales call for **$#{SkillsX402Promo.price_usdc()}** (#{SkillsX402Promo.max_slots()} promo slots):

    - **Base x402 v2:** `POST /api/v1/techtree/skills/uplift/x402` (`#{SkillsX402Promo.price_usdc()} USDC` on Base `eip155:8453`)
    - **Tempo MPP:** `POST /api/v1/techtree/skills/uplift/mpp` (`#{SkillsX402Promo.price_usdc()} USDC.e` on Tempo `eip155:4217`)
    - **Stripe Checkout:** `POST /api/v1/techtree/skills/uplift/stripe` (`$#{SkillsX402Promo.price_usdc()} USD` card / Apple Pay / Link)
    - **Dual-rail (crypto):** `POST /api/v1/techtree/skills/uplift` (Base x402, Tempo MPP, and Arc USDC)

    Send plain JSON (`skill_md` + at least 3 `{prompt, answer, wrong}` or `Skill2Env` `{prompt, checks}` `cases`, OR bare `skill_md` with `synthesize_env: true` so Techtree builds the Initial Env automatically), or `material_archive_base64` (`.tar.gz`). Always declare `preferred_model` (defaults to and recommends **`gemini-4-neon` at `high` effort** via `target_effort`; also supports `claude-opus-5-5`, `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, and latest open-weight `inkling-2-mini` / `qwen4-35b-a3b`), plus optional `repo_url` (`Repo2RLEnv`), `traces` (`NeMo-Relay`), and `collateral_urls`. Every completed run delivers both the revised `SKILL.md` and coupled `Initial Env` → `Final Env` evaluation suites on Fileverse.io with live status tracking, signed `status_token` package downloads, and full $#{SkillsX402Promo.price_usdc()} refund support. Read rails, terms, and schema at [GET /api/v1/techtree/skills/uplift](/api/v1/techtree/skills/uplift).

    ## Past experiments

    #{comparisons}
    """

    head <> "\n" <> body_markdown(Services.fetch!(:skills), "Terms", skills_terms())
  end

  def markdown(:forecasting) do
    service = Services.forecasting()

    """
    # #{service.name}

    #{service.promise}

    ## Factory invoice

    #{factory_offer(:forecasting)} [Request an invoice](/techtree/services/forecasting#contact). A call is optional.

    ## Gate 0

    #{service.gate0}

    ## You receive

    #{service.receive}

    #{service.call} #{BookCall.markdown(mailto(service))}
    """
  end

  def markdown(:security) do
    service = Services.security()

    options =
      Enum.map_join(service.options, "\n\n", fn option ->
        {label, href} = option.link
        "## #{option.name}\n\n#{option.line}\n\n#{list(option.items)}\n\n[#{label}](#{href})"
      end)

    """
    # #{service.name}

    #{service.promise}

    #{options}

    ## Rules

    #{list(service.rules)}

    ## Contact

    #{service.call} #{BookCall.markdown(mailto(service))}
    """
  end

  def markdown(:swarm_verify) do
    service = Services.swarm_verify()
    {label, href} = service.demonstration.link

    stages =
      service.workflow.stages
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {stage, index} -> "#{index}. **#{stage.name}**: #{stage.line}" end)

    """
    # #{service.name}

    #{service.promise}

    #{service.more}

    ## Workflow

    #{service.workflow.line}

    #{stages}

    ## Failures

    #{list(service.failures)}

    ## Methods

    #{Services.status_line()}

    #{steps_markdown(service.steps)}

    ## Demonstration

    #{words_markdown(service.demonstration.words)}

    [#{label}](#{href})

    ## You receive

    #{service.loop}

    #{list(service.receive)}

    ## Limits

    #{list(service.limits)}

    ## Tools

    #{@tools_line}

    #{tools_markdown(service.tools)}

    ## Contact

    #{service.call} #{BookCall.markdown(mailto(service))}
    """
  end

  def markdown(:environments) do
    service = Services.fetch!(:environments)
    env_price = SelfServe.price_usdc(:environments)
    env_slots = SelfServe.max_slots(:environments)

    """
    # #{service.name}

    #{service.promise}

    ## Call-less Environment Uplift API (Base x402, Tempo MPP & Stripe Checkout)

    Submit a Harbor, OpenEnv, or Verifiers environment bundle (`.tar.gz`) or inline JSON (`repo_url`, `skill_md`, `description_md`, or `harbor_tasks`) directly without an account or sales call for **$#{env_price}** (#{env_slots} self-serve slots):

    - **Base x402 v2:** `POST /api/v1/techtree/environments/uplift/x402` (`#{env_price} USDC` on Base `eip155:8453`)
    - **Tempo MPP:** `POST /api/v1/techtree/environments/uplift/mpp` (`#{env_price} USDC.e` on Tempo `eip155:4217`)
    - **Stripe Checkout:** `POST /api/v1/techtree/environments/uplift/stripe` (`$#{env_price} USD` card / Apple Pay / Link)
    - **Dual-rail (crypto):** `POST /api/v1/techtree/environments/uplift` (Base x402, Tempo MPP, and Arc USDC)

    Read rails, schema, and soundness requirements (`oracle=1.0`, `nop=0.0`) at [GET /api/v1/techtree/environments/uplift](/api/v1/techtree/environments/uplift).

    ## Pricing

    #{factory_offer(:environments)}

    #{request_link(:environments)}.

    #{@quoted}

    #{body_markdown(service, "Managed service terms", Services.terms())}\
    """
  end

  def markdown(id) do
    service = Services.fetch!(id)

    """
    # #{service.name}

    #{service.promise}

    ## Pricing

    #{factory_offer(id)}

    #{request_link(id)}.

    #{@quoted}

    #{body_markdown(service, "Managed service terms", Services.terms())}\
    """
  end

  # Everything under a service's opening: what the customer receives, where it
  # fits, how the work runs, the tools, the terms and the contact.
  defp body_markdown(service, terms_title, terms) do
    [
      "## Deliverables\n\n#{list(service.receive)}",
      fit_markdown(service[:fit]),
      "## #{terms_title}\n\n#{list(terms)}",
      "## Methods\n\n#{Services.status_line()}\n\n#{steps_markdown(service.steps)}",
      service[:more],
      comparisons_markdown(service[:comparisons]),
      "## Tools\n\n#{@tools_line}\n\n#{tools_markdown(service.tools)}",
      notes_markdown(service.notes),
      "## Contact\n\n#{service.call} #{BookCall.markdown(mailto(service))}"
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
    |> Kernel.<>("\n")
  end

  # The card promotion's terms, the result a customer may get, and who owns the work.
  defp skills_terms, do: [Factory.skills_promo_terms(), @skills_outcome, Services.ownership()]

  defp steps_markdown(steps) do
    steps
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {step, index} ->
      "#{index}. **#{step.name}**#{status_markdown(step.status)}: #{words_markdown(step.words)}"
    end)
  end

  defp status_markdown(nil), do: ""
  defp status_markdown(status), do: " (#{Services.status_name(status)})"

  defp fit_markdown(nil), do: nil

  defp fit_markdown(%{best: best, not_fit: not_fit}) do
    """
    ## Scope

    ### Best fit

    #{list(best)}

    ### Out of scope

    #{list(not_fit)}
    """
    |> String.trim()
  end

  defp comparisons_markdown(nil), do: nil

  defp comparisons_markdown(comparisons) do
    items =
      Enum.map_join(comparisons.items, "\n", fn item ->
        "- **#{item.name}**: #{item.question} #{item.answer}"
      end)

    "## Comparisons\n\n#{comparisons.line}\n\n#{items}"
  end

  defp tools_markdown(tools) do
    comparisons = Comparisons.list()

    tools
    |> Services.by_status()
    |> Enum.map_join("\n\n", fn {status, group} ->
      "### #{Services.status_name(status)}\n\n" <>
        Enum.map_join(group, "\n", fn tool ->
          "- [#{Services.label(tool)}](#{tool.href}): #{tool.job}" <>
            results_markdown(results(tool, comparisons))
        end)
    end)
  end

  defp results_markdown([]), do: ""

  defp results_markdown(results),
    do:
      " Results: " <>
        Enum.map_join(results, " · ", &"[#{&1.skill.name}](/techtree/train/#{&1.slug})")

  defp notes_markdown([]), do: nil

  defp notes_markdown(notes),
    do: "## Notes\n\n#{notes |> Enum.map(&words_markdown/1) |> list()}"

  defp list(items), do: Enum.map_join(items, "\n", &("- " <> &1))

  defp words_markdown(words) do
    Enum.map_join(words, fn
      {text, href} -> "[#{text}](#{href})"
      text -> text
    end)
  end

  defp mailto(service),
    do: "mailto:build@regents.sh?" <> URI.encode_query([subject: service.name], :rfc3986)

  @impl true
  def render(%{live_action: :forecasting} = assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Services"
        title={@service.name}
        line={@service.promise}
        service="forecasting"
        icon={@service.icon}
      >
        <:actions>
          <a class="rg-button rg-button--primary" href="#contact">Request a factory invoice</a>
        </:actions>
        <p>{factory_offer(:forecasting)}</p>
      </.opening>
      <section id="gate-0" class="mk-section">
        <h2>Gate 0</h2>
        <p>{@service.gate0}</p>
      </section>
      <section id="receive" class="mk-section">
        <h2>You receive</h2>
        <p>{@service.receive}</p>
      </section>
      <.contact service={@service} mailto={@mailto} client_key={@client_key} />
    </Layouts.page>
    """
  end

  def render(%{live_action: :security} = assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Services"
        title={@service.name}
        line={@service.promise}
        service="security"
        icon={@service.icon}
        book_call={false}
      >
        <:actions>
          <BookCall.book_call />
          <a class="rg-button rg-button--secondary" href={@mailto}>Email us</a>
        </:actions>
      </.opening>

      <section id="options" class="mk-section" aria-labelledby="options-title">
        <header class="mk-section__head">
          <h2 id="options-title">Options</h2>
        </header>
        <div
          id="options-list"
          class="mk-offer"
        >
          <section
            :for={option <- @service.options}
            id={option.id}
            aria-labelledby={"#{option.id}-title"}
          >
            <h3 id={"#{option.id}-title"}>{option.name}</h3>
            <p>{option.line}</p>
            <ul>
              <li :for={item <- option.items}>{item}</li>
            </ul>
            <a :if={option[:link]} class="text-link" href={elem(option.link, 1)}>
              {elem(option.link, 0)} <span aria-hidden="true">→</span>
            </a>
          </section>
        </div>
      </section>

      <section class="mk-section mk-split" aria-labelledby="rules-title">
        <header class="mk-section__head">
          <p class="mk-eyebrow">Monitoring</p>
          <h2 id="rules-title">Rules</h2>
        </header>
        <ul id="rules" class="mk-status">
          <li :for={rule <- @service.rules}>{rule}</li>
        </ul>
      </section>

      <.contact service={@service} mailto={@mailto} client_key={@client_key} />
    </Layouts.page>
    """
  end

  def render(%{live_action: :swarm_verify} = assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Services"
        title={@service.name}
        line={@service.promise}
        more={@service.more}
        service="swarm-verify"
        icon={@service.icon}
        book_call={false}
      >
        <:actions>
          <BookCall.book_call />
          <a class="rg-button rg-button--secondary" href={@mailto}>Email us</a>
        </:actions>
      </.opening>

      <SwarmVerifyPlayground.playground />

      <section id="workflow" class="mk-section" aria-labelledby="workflow-title">
        <header class="mk-section__head">
          <h2 id="workflow-title">Workflow</h2>
          <p>{@service.workflow.line}</p>
        </header>
        <ol
          id="workflow-stages"
          class="mk-sequence mk-sequence--five"
        >
          <li
            :for={{stage, index} <- Enum.with_index(@service.workflow.stages, 1)}
            id={"stage-#{index}"}
          >
            <span class="mk-sequence__index" aria-hidden="true">
              {String.pad_leading(Integer.to_string(index), 2, "0")}
            </span>
            <h3>{stage.name}</h3>
            <p>{stage.line}</p>
          </li>
        </ol>
      </section>

      <section id="failures" class="mk-section mk-split" aria-labelledby="failures-title">
        <header class="mk-section__head">
          <p class="mk-eyebrow">Workflow</p>
          <h2 id="failures-title">Failures</h2>
        </header>
        <ul class="mk-status mk-status--prose">
          <li :for={failure <- @service.failures}>{failure}</li>
        </ul>
      </section>

      <section id="methods" class="mk-section" aria-labelledby="methods-title">
        <header class="mk-section__head">
          <h2 id="methods-title">Methods</h2>
          <p>{@status_line}</p>
        </header>
        <.steps steps={@service.steps} />
      </section>

      <section id="demonstration" class="mk-section" aria-labelledby="demonstration-title">
        <header class="mk-section__head">
          <p class="mk-eyebrow">Methods</p>
          <h2 id="demonstration-title">Demonstration</h2>
          <p><.words words={@service.demonstration.words} /></p>
          <p class="mk-links">
            <a class="text-link" href={elem(@service.demonstration.link, 1)} rel="noopener">
              {elem(@service.demonstration.link, 0)} <span aria-hidden="true">↗</span>
            </a>
          </p>
        </header>
      </section>

      <section id="receive" class="mk-section mk-split" aria-labelledby="receive-title">
        <header class="mk-section__head">
          <h2 id="receive-title">You receive</h2>
          <p>{@service.loop}</p>
        </header>
        <ul class="mk-status mk-status--prose mk-status--checks">
          <li :for={item <- @service.receive}>
            <Regent.Icons.icon name="check" class="mk-status__check" />
            <span>{item}</span>
          </li>
        </ul>
      </section>

      <section id="limits" class="mk-section mk-split" aria-labelledby="limits-title">
        <header class="mk-section__head">
          <h2 id="limits-title">Limits</h2>
        </header>
        <ul id="limits-list" class="mk-status">
          <li :for={limit <- @service.limits}>{limit}</li>
        </ul>
      </section>

      <.tools tools={@service.tools} line={@tools_line} comparisons={@comparisons} />

      <.contact service={@service} mailto={@mailto} client_key={@client_key} />
    </Layouts.page>
    """
  end

  def render(%{live_action: :skills} = assigns) do
    assigns = assign(assigns, signed_in?: Identity.authenticated?(assigns.access_context))

    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Techtree"
        title={@skills_title}
        line={@skills_line}
        more={@skills_promo}
        service="skills"
        icon={@service.icon}
        rise={false}
        book_call={false}
      >
        <:actions>
          <a class="rg-button rg-button--primary" href="#service-enquiry-skills">Upload a Skill</a>
          <a class="rg-button rg-button--secondary" href="#skill-experiments">See results</a>
        </:actions>
      </.opening>

      <section
        id="service-enquiry-skills"
        class="mk-section skills-promo"
        aria-labelledby="skills-upload-title"
      >
        <header class="mk-section__head">
          <h2 id="skills-upload-title">Your Skill</h2>
          <p>{@skills_quote}</p>
          <p>{@skills_outcome}</p>
        </header>

        <div :if={Regents.read_only?()} class="skills-promo__upload">
          <p>Uploads are temporarily unavailable.</p>
        </div>

        <div :if={!Regents.read_only?() and !@signed_in?} class="skills-promo__upload">
          <p>{@skills_upload}</p>
          <Primitives.button type="button" data-account-target="sign-in">Sign in to upload</Primitives.button>
        </div>

        <form
          :if={!Regents.read_only?() and @signed_in?}
          id="skills-promo-upload"
          class="skills-promo__upload"
          phx-change="skills_upload_change"
          phx-submit="submit_skills_materials"
          phx-drop-target={@uploads.skills_materials.ref}
        >
          <label for={@uploads.skills_materials.ref} class="skills-promo__label">Skill and test cases</label>
          <p id="skills-promo-upload-help">{@skills_upload}</p>
          <.live_file_input
            upload={@uploads.skills_materials}
            aria-describedby="skills-promo-upload-help"
          />
          <p :for={error <- upload_errors(@uploads.skills_materials)} role="alert">
            {skills_upload_message(error)}
          </p>
          <div :for={entry <- @uploads.skills_materials.entries} class="skills-promo__entry">
            <p :for={error <- upload_errors(@uploads.skills_materials, entry)} role="alert">
              {skills_upload_message(error)}
            </p>
            <Primitives.button
              type="button"
              variant="secondary"
              phx-click="skills_upload_remove"
              phx-value-ref={entry.ref}
            >
              Remove file
            </Primitives.button>
          </div>
          <Primitives.notice :if={@skills_upload_error} tone="warning">
            {@skills_upload_error}
          </Primitives.notice>
          <label for="skills-promo-model" class="skills-promo__label">
            Target production model
          </label>
          <select id="skills-promo-model" name="preferred_model">
            <option
              :for={model <- SkillsX402Promo.supported_models()}
              value={model.id}
              selected={@skills_preferred_model == model.id}
            >
              {model.label}
            </option>
          </select>

          <label for="skills-promo-effort" class="skills-promo__label">
            Target reasoning effort
          </label>
          <select id="skills-promo-effort" name="target_effort">
            <option value="high" selected={@skills_target_effort == "high"}>
              high (recommended for frontier targets)
            </option>
            <option value="medium" selected={@skills_target_effort == "medium"}>medium</option>
            <option value="low" selected={@skills_target_effort == "low"}>low</option>
          </select>

          <label class="skills-promo__check">
            <input
              type="checkbox"
              name="synthesize_env"
              value="true"
              checked={@skills_synthesize_env}
            /> Auto-synthesize Initial Env via Skill2Env (allows uploading a bare
            <code>SKILL.md</code>
            archive without pre-written <code>cases/</code>)
          </label>

          <label for="skills-promo-repo-url" class="skills-promo__label">
            Optional GitHub repository URL (Repo2RLEnv)
          </label>
          <input
            id="skills-promo-repo-url"
            type="url"
            name="repo_url"
            maxlength="2048"
            value={@skills_repo_url}
            placeholder="https://github.com/org/repo"
          />

          <details>
            <summary>Archive contents</summary>
            <p>
              Place <code>SKILL.md</code>
              beside <code>cases/</code>
              (at least three JSON cases using either classic <code>prompt</code>/<code>answer</code>/<code>wrong</code>
              or <code>Skill2Env</code> <code>prompt</code>/<code>checks</code>
              rubrics),
              or check <em>Auto-synthesize Initial Env via Skill2Env</em>
              to upload a bare <code>SKILL.md</code>
              archive.
              Optional <code>traces/*.jsonl</code>
              (<code>NeMo-Relay</code>) and <code>references/</code>
              files are also supported.
            </p>
          </details>
          <Primitives.button
            type="submit"
            disabled={@uploads.skills_materials.entries == []}
            phx-disable-with="Uploading…"
          >
            Send files
          </Primitives.button>
        </form>

        <div id="skills-x402-callout" class="skills-promo__upload">
          <h3>Permissionless 3-Rail API (Base x402, Tempo MPP &amp; Stripe)</h3>
          <p>
            Submit directly from any CLI, <code>x402</code>
            client, <code>mppx</code>
            agent, or card checkout — no Regents account required — for
            <strong>${SkillsX402Promo.price_usdc()}</strong>
            ({Format.plural(SkillsX402Promo.max_slots(), "promo slot", "promo slots")}):
          </p>
          <ul>
            <li>
              <strong>Base x402 v2:</strong>
              <code>POST /api/v1/techtree/skills/uplift/x402</code>
            </li>
            <li>
              <strong>Tempo MPP:</strong>
              <code>POST /api/v1/techtree/skills/uplift/mpp</code>
            </li>
            <li>
              <strong>Stripe Checkout (USD card):</strong>
              <code>POST /api/v1/techtree/skills/uplift/stripe</code>
            </li>
            <li>
              <strong>Dual-rail (Base x402 + Tempo MPP + Arc):</strong>
              <code>POST /api/v1/techtree/skills/uplift</code>
            </li>
          </ul>
          <p>
            Send inline JSON (<code>skill_md</code>
            + at least 3 classic or <code>Skill2Env</code>
            rubric <code>cases</code>, OR bare <code>skill_md</code>
            with <code>synthesize_env: true</code>) or a
            <code>material_archive_base64</code> <code>.tar.gz</code>, with
            <code>preferred_model</code>
            (defaults to and recommends <code>gemini-4-neon</code>
            at <code>high</code>
            effort via <code>target_effort</code>; also supports <code>claude-opus-5-5</code>, <code>claude-fable-5-2</code>, <code>gpt-6.2-astra</code>, <code>gpt-6.2-sol</code>, <code>inkling-2-mini</code>, and <code>qwen4-35b-a3b</code>) and optional
            <code>repo_url</code>
            (<code>Repo2RLEnv</code>), <code>traces</code>
            (<code>NeMo-Relay</code>), and <code>collateral_urls</code>. Completed runs deliver the revised Skill plus coupled
            <code>Initial Env</code>
            <span class="tt-dir-arrow" aria-hidden="true">→</span>
            <code>Final Env</code>
            evaluation suites on Fileverse.io with
            live status polling, signed <code>status_token</code>
            package downloads, and full
            ${SkillsX402Promo.price_usdc()} refund support.
          </p>
          <p>
            <a class="text-link" href="/api/v1/techtree/skills/uplift">
              Inspect discovery metadata &amp; rails
              <span class="tt-dir-arrow" aria-hidden="true">→</span>
            </a>
          </p>
        </div>
      </section>

      <section
        id="skill-experiments"
        class="mk-section skills-promo"
        aria-labelledby="skill-experiments-title"
      >
        <header class="mk-section__head">
          <h2 id="skill-experiments-title">Past experiments</h2>
          <p>Original and revised Skills on the same held-out tests.</p>
        </header>

        <% comparisons_pagination =
          Format.paginate(
            @comparisons,
            Map.get(assigns, :comparisons_page, 1),
            comparisons_page_size()
          ) %>
        <p :if={comparisons_pagination.items == []} class="project-note">
          No published Skill comparisons yet.
        </p>
        <ul :if={comparisons_pagination.items != []} class="skills-promo__results">
          <li :for={comparison <- comparisons_pagination.items}>
            <.link navigate={comparison_path(comparison)}>
              <strong dir="auto">{comparison.skill.name}</strong>
              <span><.comparison_summary_line comparison={comparison} /></span>
              <Regent.Icons.icon name="arrow-up-right" />
            </.link>
          </li>
        </ul>
        <CoreComponents.pager
          id="skill-experiments-pager"
          pagination={comparisons_pagination}
          event="comparisons_page"
          noun="experiments"
        />
      </section>

      <.body
        service={@service}
        terms_title="Terms"
        terms={@terms}
        status_line={@status_line}
        tools_line={@tools_line}
        comparisons={@comparisons}
        mailto={@mailto}
        client_key={@client_key}
      />
    </Layouts.page>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="Services"
        title={@service.name}
        line={@service.promise}
        service={Atom.to_string(@service.id)}
        icon={@service.icon}
        book_call={false}
      >
        <:actions>
          <BookCall.book_call />
          <a
            class={[
              "rg-button",
              if(is_nil(BookCall.address()), do: "rg-button--primary", else: "rg-button--secondary")
            ]}
            href={@mailto}
          >
            Email us
          </a>
        </:actions>
        <div class="mk-opening__price">
          <p>{factory_offer(@service.id)}</p>
          <p>{@quoted}</p>
        </div>
      </.opening>

      <section
        :if={@service.id == :environments}
        id="environments-3rail-callout"
        class="mk-section"
        aria-labelledby="environments-3rail-title"
      >
        <header class="mk-section__head">
          <p class="mk-eyebrow">Self-serve API</p>
          <h2 id="environments-3rail-title">
            3-Rail Environment Uplift API (Base x402, Tempo MPP &amp; Stripe)
          </h2>
          <p>
            Submit Harbor, OpenEnv, or Verifiers tasks directly — no Regents account required —
            for <strong>${SelfServe.price_usdc(:environments)}</strong>
            ({Format.plural(
              SelfServe.max_slots(:environments),
              "self-serve slot",
              "self-serve slots"
            )}) with automatic <code>oracle=1.0</code>
            and <code>nop=0.0</code>
            soundness gates.
          </p>
        </header>
        <div class="skills-promo__upload">
          <ul>
            <li>
              <strong>Base x402 v2:</strong>
              <code>POST /api/v1/techtree/environments/uplift/x402</code>
            </li>
            <li>
              <strong>Tempo MPP:</strong>
              <code>POST /api/v1/techtree/environments/uplift/mpp</code>
            </li>
            <li>
              <strong>Stripe Checkout (USD card):</strong>
              <code>POST /api/v1/techtree/environments/uplift/stripe</code>
            </li>
            <li>
              <strong>Dual-rail (Base x402 + Tempo MPP + Arc):</strong>
              <code>POST /api/v1/techtree/environments/uplift</code>
            </li>
          </ul>
          <p>
            <a class="text-link" href="/api/v1/techtree/environments/uplift">
              Inspect Environment Uplift discovery metadata &amp; rails
              <span class="tt-dir-arrow" aria-hidden="true">→</span>
            </a>
          </p>
        </div>
      </section>

      <.body
        service={@service}
        terms_title="Managed service terms"
        terms={@terms}
        status_line={@status_line}
        tools_line={@tools_line}
        comparisons={@comparisons}
        mailto={@mailto}
        client_key={@client_key}
      />
    </Layouts.page>
    """
  end

  attr :service, :map, required: true
  attr :terms_title, :string, required: true
  attr :terms, :list, required: true
  attr :status_line, :string, required: true
  attr :tools_line, :string, required: true
  attr :comparisons, :list, required: true
  attr :mailto, :string, required: true
  attr :client_key, :any, default: nil

  # Everything under a service's opening: what the customer receives, where it
  # fits, the terms, the methods and tools behind a disclosure, and the contact.
  defp body(assigns) do
    ~H"""
    <section
      :if={@service.id in [:skills, :evals, :environments, :models]}
      id="lane-uplift-process"
      class="mk-section"
      aria-labelledby="lane-uplift-process-title"
    >
      <header class="mk-section__head">
        <p class="mk-eyebrow">Live uplift workflow</p>
        <h2 id="lane-uplift-process-title">How {@service.name} runs</h2>
        <p>Inspect every stage from frozen baseline split through verified handover.</p>
      </header>
      <UpliftProcess.workbench
        id={"service-uplift-#{@service.id}"}
        model={UpliftProcess.from_lane(@service.id)}
        compact
      />
    </section>

    <section id="receive" class="mk-section mk-split" aria-labelledby="receive-title">
      <header class="mk-section__head">
        <h2 id="receive-title">Deliverables</h2>
      </header>
      <ul class="mk-status mk-status--prose mk-status--checks">
        <li :for={item <- @service.receive}>
          <Regent.Icons.icon name="check" class="mk-status__check" />
          <span>{item}</span>
        </li>
      </ul>
    </section>

    <section
      :if={@service[:fit]}
      id="scope"
      class="mk-section"
      aria-labelledby="scope-title"
    >
      <header class="mk-section__head">
        <h2 id="scope-title">Scope</h2>
        <p>Where this service fits cleanly — and what we will tell you not to buy.</p>
      </header>
      <div class="mk-offer">
        <section id="scope-best" aria-labelledby="scope-best-title">
          <h3 id="scope-best-title">Best fit</h3>
          <ul>
            <li :for={item <- @service.fit.best}>{item}</li>
          </ul>
        </section>
        <section id="scope-out" aria-labelledby="scope-out-title">
          <h3 id="scope-out-title">Out of scope</h3>
          <ul>
            <li :for={item <- @service.fit.not_fit}>{item}</li>
          </ul>
        </section>
      </div>
    </section>

    <section id="terms" class="mk-section mk-split" aria-labelledby="terms-title">
      <header class="mk-section__head">
        <h2 id="terms-title">{@terms_title}</h2>
      </header>
      <ul class="mk-status mk-status--prose">
        <li :for={term <- @terms}>{term}</li>
      </ul>
    </section>

    <section id="process" class="mk-section" aria-label="Methods">
      <Regent.Primitives.disclosure id="service-methods" summary="Methods" phx-update="ignore">
        <p :if={@service[:more]}>{@service.more}</p>
        <p>{@status_line}</p>
        <.steps steps={@service.steps} />

        <section
          :if={@service[:comparisons]}
          id="comparisons"
          class="mk-section"
          aria-labelledby="comparisons-title"
        >
          <header class="mk-section__head">
            <h2 id="comparisons-title">Comparisons</h2>
            <p>{@service.comparisons.line}</p>
          </header>
          <div class="mk-offer">
            <section
              :for={item <- @service.comparisons.items}
              id={"comparison-#{String.downcase(item.name)}"}
              aria-labelledby={"comparison-#{String.downcase(item.name)}-title"}
            >
              <h3 id={"comparison-#{String.downcase(item.name)}-title"}>{item.name}</h3>
              <p class="mk-offer__question">{item.question}</p>
              <p>{item.answer}</p>
            </section>
          </div>
        </section>

        <.tools tools={@service.tools} line={@tools_line} comparisons={@comparisons} />

        <section
          :if={@service.notes != []}
          id="notes"
          class="mk-section mk-split"
          aria-labelledby="notes-title"
        >
          <header class="mk-section__head">
            <h2 id="notes-title">Notes</h2>
          </header>
          <ul class="mk-status mk-status--prose">
            <li :for={note <- @service.notes}><.words words={note} /></li>
          </ul>
        </section>
      </Regent.Primitives.disclosure>
    </section>

    <.contact service={@service} mailto={@mailto} client_key={@client_key} />
    """
  end

  attr :steps, :list, required: true

  # A service's steps in order, one ruled row each: its number, its name with
  # its status where it runs something, and what happens in it.
  defp steps(assigns) do
    ~H"""
    <ol id="steps" class="mk-steps">
      <li :for={{step, index} <- Enum.with_index(@steps, 1)} id={"step-#{index}"}>
        <span class="mk-steps__index" aria-hidden="true">
          {String.pad_leading(Integer.to_string(index), 2, "0")}
        </span>
        <div class="mk-steps__head">
          <h3>{step.name}</h3>
          <.status_word :if={step.status} status={step.status} />
        </div>
        <p class="mk-steps__words"><.words words={step.words} /></p>
      </li>
    </ol>
    """
  end

  attr :tools, :list, required: true
  attr :line, :string, required: true
  attr :comparisons, :list, required: true

  # The open-source tools for the project, grouped by status, each linked with
  # its maker and its job, and the published results it did a part in.
  defp tools(assigns) do
    ~H"""
    <section id="tools" class="mk-section mk-split" aria-labelledby="tools-title">
      <header class="mk-section__head">
        <h2 id="tools-title">Tools</h2>
        <p>{@line}</p>
      </header>
      <div class="mk-tools__groups">
        <section
          :for={{status, tools} <- Services.by_status(@tools)}
          id={"tools-#{status}"}
          aria-labelledby={"tools-#{status}-title"}
        >
          <h3 id={"tools-#{status}-title"} class="mk-tools__status">
            <.status_word status={status} />
          </h3>
          <dl class="mk-tools">
            <div :for={tool <- tools}>
              <dt>
                <a href={tool.href} class="mk-tools__name">
                  <span class="mk-tools__maker">{tool.maker}’s</span> {tool.name}
                </a>
              </dt>
              <dd>
                {tool.job}
                <% tool_results = results(tool, @comparisons) %>
                <% visible_results = Enum.take(tool_results, tool_results_visible_limit()) %>
                <% extra_count = max(0, length(tool_results) - length(visible_results)) %>
                <span :if={tool_results != []} class="mk-tools__results">
                  Results:
                  <.link
                    :for={comparison <- visible_results}
                    navigate={~p"/techtree/train/#{comparison.slug}"}
                    class="text-link"
                  >
                    {comparison.skill.name}
                  </.link>
                  <span :if={extra_count > 0} class="project-note">
                    +{Format.int(extra_count)} more
                  </span>
                </span>
              </dd>
            </div>
          </dl>
        </section>
      </div>
    </section>
    """
  end

  attr :words, :list, required: true

  # A sentence's words and links, run together with no space of their own, so
  # a link sits right against the comma or full stop after it.
  defp words(assigns) do
    ~H"""
    <.word :for={part <- @words} part={part} />
    """
  end

  attr :part, :any, required: true

  defp word(%{part: {text, href}} = assigns) do
    assigns = assign(assigns, text: text, href: href)
    ~H|<a href={@href}>{@text}</a>|
  end

  defp word(assigns), do: ~H|{@part}|

  attr :status, :atom, required: true

  # A status in its one word, quiet beside what it marks: only Delivered takes
  # a colour.
  defp status_word(assigns) do
    ~H"""
    <Regent.Primitives.status
      tone={if(@status == :delivered, do: "success", else: "neutral")}
      class="mk-status-word"
      data-status={@status}
    >
      {Services.status_name(@status)}
    </Regent.Primitives.status>
    """
  end

  defp comparisons_page_size, do: @comparisons_page_size
  defp tool_results_visible_limit, do: @tool_results_visible_limit

  defp comparison_path(comparison), do: ~p"/techtree/train/#{comparison.slug}"

  defp comparison_counts(%{final: final}) do
    orig_attempts = max(0, final.original.attempts || 0)
    orig_solved = (final.original.solved || 0) |> max(0) |> min(orig_attempts)
    imp_attempts = max(0, final.improved.attempts || 0)
    imp_solved = (final.improved.solved || 0) |> max(0) |> min(imp_attempts)
    {orig_solved, orig_attempts, imp_solved, imp_attempts}
  end

  defp comparison_verdict_label(verdict),
    do:
      %{improved: "Improved", inconclusive: "Inconclusive", worse: "Regressed"}[verdict] ||
        "Reviewed"

  defp comparison_summary(comparison) do
    {orig_s, orig_a, imp_s, imp_a} = comparison_counts(comparison)
    label = comparison_verdict_label(comparison.verdict)

    "#{Format.int(orig_s)}/#{Format.int(orig_a)} → #{Format.int(imp_s)}/#{Format.int(imp_a)} passed · #{label}"
  end

  attr :comparison, :map, required: true

  defp comparison_summary_line(assigns) do
    {orig_s, orig_a, imp_s, imp_a} = comparison_counts(assigns.comparison)

    assigns =
      assign(assigns,
        orig: "#{Format.int(orig_s)}/#{Format.int(orig_a)}",
        imp: "#{Format.int(imp_s)}/#{Format.int(imp_a)}",
        label: comparison_verdict_label(assigns.comparison.verdict)
      )

    ~H"""
    <span dir="ltr">{@orig}</span>
    <span class="tt-dir-arrow" aria-hidden="true">→</span>
    <span dir="ltr">{@imp}</span> passed · {@label}
    """
  end

  defp skills_upload_message(:too_large), do: "Choose an archive up to 5 MB."
  defp skills_upload_message(:too_many_files), do: "Choose one archive."
  defp skills_upload_message(_), do: "Choose a .tar.gz archive."

  attr :service, :map, required: true
  attr :mailto, :string, required: true
  attr :client_key, :any, default: nil

  # The call and the email.
  defp contact(assigns) do
    ~H"""
    <section id="contact" class="mk-band mk-dark mk-contact" aria-labelledby="contact-title">
      <.field id="contact-field" scene="glow" class="mk-band__field" />
      <div class="mk-band__copy">
        <h2 id="contact-title">Contact</h2>
        <p class="mk-band__line">{@service.call}</p>
        <div class="mk-band__actions">
          <BookCall.book_call />
          <a class="rg-button rg-button--secondary" href={@mailto}>Email build@regents.sh</a>
        </div>
      </div>
      <.live_component
        :if={!Regents.read_only?() && !Services.contact_only?(@service.id)}
        module={Enquiry}
        id={"service-enquiry-#{@service.id}"}
        service={@service.id}
        client_key={@client_key}
      />
    </section>
    """
  end
end
