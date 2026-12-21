defmodule RegentsWeb.Techtree.Components.InstantSkillsStudio do
  @moduledoc """
  Browser-native `$1.00` Instant Skill Uplift Studio + `$0` Static Lint Preview +
  10-Second Before/After Aha Card for `/techtree/services/skills` and `/techtree/app`.

  Eliminates the three biggest human drop-offs:
  1. No `.tar.gz` packaging or account login required — paste a `SKILL.md` (or load a file / sample).
  2. Instant `$0` static rule lint & stress-test preview before spending `$1.00`.
  3. One-click gasless Base x402 browser-wallet checkout (`SkillsInstantCheckout` hook)
     AND instant Stripe Checkout when configured, plus live Uplift Factory worker readiness.
  """

  use Phoenix.Component

  alias Regent.Primitives
  alias Regents.Techtree.Factory.{SkillPreview, SkillsX402Promo, WorkerStatus}

  @sample_diff """
               - Handle alerts using best judgment.
               + Priority 1 (protected): if data_loss_risk=true,
               +   classify P0 regardless of env or maintenance.
               + Priority 2: emit exact JSON field citations
               +   before final severity label.
               """
               |> String.trim_trailing()

  attr :skill_md, :string, required: true
  attr :preview, :map, required: true
  attr :preferred_model, :string, required: true
  attr :target_effort, :string, required: true
  attr :repo_url, :string, default: ""
  attr :webhook_url, :string, default: ""
  attr :stripe_configured?, :boolean, required: true
  attr :worker_status, :map, required: true
  attr :checkout_result, :map, default: nil
  attr :form_error, :string, default: nil

  def studio(assigns) do
    models =
      WorkerStatus.annotate_models(SkillsX402Promo.supported_models(), assigns.worker_status)

    price_usdc = SkillsX402Promo.price_usdc()
    max_atomic = SkillsX402Promo.price_atomic_int() |> Integer.to_string()

    assigns =
      assign(assigns,
        models: models,
        samples: SkillPreview.sample_skills(),
        price_usdc: price_usdc,
        max_atomic: max_atomic
      )

    ~H"""
    <section
      id="skills-instant-checkout"
      class="tt-studio"
      phx-hook="SkillsInstantCheckout"
      data-x402-url="/api/v1/techtree/skills/uplift/x402"
      data-max-atomic={@max_atomic}
      aria-labelledby="instant-studio-title"
    >
      <header class="tt-studio__top">
        <div>
          <p class="mk-eyebrow">Instant self-serve · No account or .tar.gz required</p>
          <h2 id="instant-studio-title" class="tt-studio__title">
            Paste your <code>SKILL.md</code> — get a held-out verified patch for ${@price_usdc}
          </h2>
          <p class="tt-studio__lead">
            See a free $0 rule lint and sample failure probes right now. When ready, pay ${@price_usdc} by browser wallet (Base USDC, gasless) or card. Full ${@price_usdc} refund automatically
            if Techtree cannot beat your baseline on frozen held-out checks.
          </p>
        </div>
        <div id="instant-worker-status" class="tt-studio__status" title={@worker_status.note}>
          <span
            class={["tt-studio__dot", @worker_status.online && "tt-studio__dot--online"]}
            aria-hidden="true"
          />
          <span>
            {if @worker_status.online,
              do: "Worker online · #{length(@worker_status.live_providers)} live providers",
              else: "Queue open · worker starts on next poll"}
          </span>
        </div>
      </header>

      <div :if={@checkout_result} id="instant-stripe-receipt" class="tt-studio__preview-card">
        <Primitives.notice tone="success">
          Order reserved and validated at $0. Open Stripe Checkout to fund your ${@price_usdc} run,
          and save your tracking link to watch live progress without signing in.
        </Primitives.notice>
        <div class="tt-studio__paybar">
          <a
            :if={@checkout_result.checkout_url}
            id="instant-stripe-continue"
            class="rg-button rg-button--primary"
            href={@checkout_result.checkout_url}
            target="_blank"
            rel="noopener"
          >
            Continue to Stripe Checkout (${@price_usdc}) <span aria-hidden="true">↗</span>
          </a>
          <a
            id="instant-stripe-track"
            class="rg-button rg-button--secondary"
            href={@checkout_result.tracking_url}
          >
            Open live tracker
          </a>
          <Primitives.copy_button
            id="instant-stripe-copy-token"
            variant="secondary"
            text={@checkout_result.status_token}
          >
            Copy status token
          </Primitives.copy_button>
          <Primitives.button
            type="button"
            variant="secondary"
            phx-click="reset_instant_skill_checkout"
          >
            New Skill
          </Primitives.button>
        </div>
      </div>

      <div class="tt-studio__grid">
        <form
          id="instant-skill-form"
          class="tt-studio__editor"
          phx-change="instant_skill_change"
          phx-submit="submit_instant_skill_stripe"
        >
          <div class="tt-studio__samples">
            <span class="tt-studio__sample-label">Try a sample:</span>
            <button
              :for={sample <- @samples}
              id={"instant-sample-#{sample.id}"}
              type="button"
              class="tt-studio__sample-btn"
              phx-click="load_sample_skill"
              phx-value-id={sample.id}
            >
              {sample.label}
            </button>
            <label class="tt-studio__sample-btn" for="instant-md-upload">
              Load local .md
              <input
                id="instant-md-upload"
                type="file"
                accept=".md,.txt,text/markdown"
                data-instant-md-file
                hidden
              />
            </label>
          </div>

          <div class="tt-studio__field">
            <label for="instant-skill-md">Your SKILL.md (or CLAUDE.md / rules file)</label>
            <textarea
              id="instant-skill-md"
              name="skill_md"
              class="tt-studio__textarea"
              placeholder="# My Agent Skill&#10;&#10;Paste your SKILL.md rules here. Techtree synthesizes held-out tests automatically — no cases/ folder required."
              phx-debounce="200"
            >{@skill_md}</textarea>
          </div>

          <div class="tt-studio__controls">
            <div class="tt-studio__field">
              <label for="instant-preferred-model">Target model this Skill runs on</label>
              <select id="instant-preferred-model" name="preferred_model">
                <option
                  :for={model <- @models}
                  value={model.id}
                  selected={@preferred_model == model.id}
                >
                  {model.label}{if model.live_api, do: " · direct", else: ""}
                </option>
              </select>
            </div>

            <div class="tt-studio__field">
              <label for="instant-target-effort">Reasoning effort</label>
              <select id="instant-target-effort" name="target_effort">
                <option value="high" selected={@target_effort == "high"}>
                  high (recommended for frontier)
                </option>
                <option value="medium" selected={@target_effort == "medium"}>medium</option>
                <option value="low" selected={@target_effort == "low"}>low</option>
              </select>
            </div>

            <div class="tt-studio__field">
              <label for="instant-repo-url">Optional GitHub repo URL</label>
              <input
                id="instant-repo-url"
                type="url"
                name="repo_url"
                value={@repo_url}
                placeholder="https://github.com/org/repo"
                phx-debounce="300"
              />
            </div>

            <div class="tt-studio__field">
              <label for="instant-webhook-url">Optional completion webhook (https://)</label>
              <input
                id="instant-webhook-url"
                type="url"
                name="webhook_url"
                value={@webhook_url}
                placeholder="https://your-app.com/webhooks/techtree"
                phx-debounce="300"
              />
            </div>
          </div>

          <Primitives.notice :if={@form_error} id="instant-form-error" tone="warning">
            {@form_error}
          </Primitives.notice>

          <p
            id="instant-wallet-status"
            class="tt-studio__wallet-note"
            data-instant-wallet-status
            data-tone="idle"
            role="status"
            aria-live="polite"
            hidden
          >
          </p>

          <div class="tt-studio__paybar">
            <button
              id="instant-pay-x402-btn"
              type="button"
              class="rg-button rg-button--primary"
              data-instant-pay-x402
              disabled={not @preview.ready? or @preview.headroom == "blocked"}
            >
              Pay ${@price_usdc} USDC with wallet (Base · gasless)
            </button>

            <button
              :if={@stripe_configured?}
              id="instant-pay-stripe-btn"
              type="submit"
              class="rg-button rg-button--secondary"
              disabled={not @preview.ready? or @preview.headroom == "blocked"}
              phx-disable-with="Creating checkout…"
            >
              Pay ${@price_usdc} by card (Stripe)
            </button>

            <span :if={not @stripe_configured?} class="tt-studio__sample-label">
              Card checkout activating soon — pay instantly with Base USDC wallet or <code>regents uplift pay</code>.
            </span>
          </div>

          <div class="tt-studio__journal" data-instant-journal hidden>
            <strong>Recent orders started in this browser</strong>
            <ul data-instant-journal-list></ul>
          </div>
        </form>

        <aside
          id="instant-skill-preview"
          class="tt-studio__preview"
          aria-label="Free $0 Skill lint preview"
        >
          <div class="tt-studio__preview-card">
            <p class="mk-eyebrow">Free $0 instant preview</p>
            <h3 class="tt-studio__title">{@preview.title}</h3>
            <p class="tt-studio__lead">{@preview.headroom_label}</p>

            <dl :if={@preview.ready?} class="tt-studio__metrics">
              <div>
                <dt>Words</dt>
                <dd>{@preview.word_count}</dd>
              </div>
              <div>
                <dt>Rules detected</dt>
                <dd>{@preview.rule_count}</dd>
              </div>
              <div>
                <dt>Lint flags</dt>
                <dd>{length(@preview.findings)}</dd>
              </div>
            </dl>

            <div :if={@preview.findings != []}>
              <p class="mk-eyebrow">What Techtree spotted right away</p>
              <ul class="tt-studio__findings">
                <li
                  :for={finding <- @preview.findings}
                  class="tt-studio__finding"
                  data-severity={finding.severity}
                >
                  <strong>{finding.title}</strong>
                  <p>{finding.detail}</p>
                </li>
              </ul>
            </div>

            <div :if={@preview.sample_tests != []}>
              <p class="mk-eyebrow">Sample held-out probes your $1 run will verify</p>
              <ul class="tt-studio__probes">
                <li :for={probe <- @preview.sample_tests} class="tt-studio__probe">
                  <strong>{probe.kind}</strong>
                  <p>{probe.prompt}</p>
                </li>
              </ul>
            </div>
          </div>
        </aside>
      </div>
    </section>
    """
  end

  @doc """
  Concrete 10-second Before/After Aha Card explaining why blind prompt edits break
  production Skills and what a $1 held-out Uplift run actually delivers.
  """
  attr :id, :string, default: "techtree-before-after-aha"
  attr :show_cta, :boolean, default: true

  def before_after_aha(assigns) do
    assigns = assign(assigns, :sample_diff, @sample_diff)

    ~H"""
    <section id={@id} class="tt-aha" aria-labelledby={"#{@id}-title"}>
      <header class="tt-studio__top">
        <div>
          <p class="mk-eyebrow">Why not just ask your agent to rewrite SKILL.md for free?</p>
          <h2 id={"#{@id}-title"} class="tt-studio__title">
            Stop prompt whack-a-mole: see what held-out verification catches
          </h2>
          <p class="tt-studio__lead">
            When you or an agent rewrite a Skill against 5 visible bugs, working scores climb while
            unexercised safety rules quietly vanish. Techtree freezes unseen cases by SHA-256 before
            optimization starts and rejects any patch that drops an existing rule.
          </p>
        </div>
      </header>

      <div class="tt-aha__grid">
        <article class="tt-aha__col">
          <p class="tt-aha__eyebrow">1. Blind rewrite trap (observed in our Tempo pilot)</p>
          <h3>Working score climbed while production broke</h3>
          <p class="tt-aha__stat">50% → 83% working · 33% → 0% held-out</p>
          <p>
            A naive full-file rewrite tuned wording for 6 visible alerts and silently dropped the
            <code>data_loss_risk</code> priority rule. Techtree’s frozen held-out split caught the
            regression immediately and refused to ship it.
          </p>
        </article>

        <article class="tt-aha__col">
          <p class="tt-aha__eyebrow">2. Protected-rule patch Techtree delivers</p>
          <h3>Minimal diff + frozen regression suite</h3>
          <pre class="tt-aha__diff"><code>{@sample_diff}</code></pre>
          <p>
            Every run ships <code>SKILL.md.patch</code>, an untouched <code>env/final/</code> test
            suite, and a local rerun command you own forever.
          </p>
        </article>

        <article class="tt-aha__col">
          <p class="tt-aha__eyebrow">3. Measured payoff — or your $1 back</p>
          <h3>Same frontier bar, or 10× cheaper local model</h3>
          <p class="tt-aha__stat">+6 to +60 pp · 0% regressions · $1.00</p>
          <p>
            Optimize directly for <code>gemini-4-neon</code>, <code>claude-opus-5-5</code>, or
            compress into local <code>Qwen4</code> / Cloak models. If Techtree cannot beat your
            original Skill on held-out checks, we tell you to keep the original and refund $1.00.
          </p>
        </article>
      </div>

      <footer :if={@show_cta} class="tt-aha__foot">
        <span class="tt-studio__sample-label">
          Ready in 30 seconds · paste a <code>SKILL.md</code>
          or run <code>regents uplift pay --skill SKILL.md --synthesize-env</code>
        </span>
        <div class="tt-studio__samples">
          <a
            id={"#{@id}-try-cta"}
            class="rg-button rg-button--primary"
            href="/techtree/services/skills#skills-instant-checkout"
          >
            Try $0 lint &amp; $1 Skill Uplift →
          </a>
          <a class="rg-button rg-button--secondary" href="/techtree/pricing">
            Compare self-serve &amp; pilot pricing
          </a>
        </div>
      </footer>
    </section>
    """
  end
end
