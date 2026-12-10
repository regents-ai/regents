defmodule RegentsWeb.Siwa.Journey do
  @moduledoc """
  SIWA's 4-chapter scroll journey (`#siwa-journey`): Agent Keygen, Signed HTTP +
  Post-Quantum Hybrid, Identity Signals (Hello Cards, ERC-8004, World AgentBook),
  and 5-Minute Site Integration.

  Built on Regent's shared `RegentsWeb.Components.Journey` studio bench grammar
  with `assets/js/siwa/journey.ts` (Anime.js 5.0.0 scrubbed timeline),
  `assets/js/siwa/journey/shader.ts` (vgpu 0.6.0 demand-rendered studio
  lighting), and `assets/css/marketing/siwa_journey.css` (light/dark token
  palette + reduced-motion and no-JS stills). Zero database calls on mount.
  """

  use Phoenix.Component

  alias RegentsWeb.Components.Journey

  @wires [
    wide: %{
      view: "0 0 768 576",
      keyloop: "M132 138 A 50 50 0 1 1 131.9 138 Z",
      to_gate: "M228 178 L294 178",
      to_verifier: "M378 178 L454 178",
      to_signals: "M228 274 C264 274, 266 334, 306 334",
      sig_1: "M388 334 C412 334, 412 301, 444 301",
      sig_2: "M388 334 L444 334",
      sig_3: "M388 334 C412 334, 412 369, 444 369",
      sig_meter: "M556 334 L604 334",
      to_site: "M132 312 L132 422",
      sig_to_site: "M666 382 C666 406, 610 406, 560 422"
    },
    narrow: %{
      view: "0 0 360 356",
      keyloop: "M84 62 A 28 28 0 1 1 83.9 62 Z",
      to_gate: "M152 88 L170 88",
      to_verifier: "M226 88 L242 88",
      to_signals: "M84 156 L84 184",
      sig_1: "M106 202 L126 184",
      sig_2: "M106 202 L126 202",
      sig_3: "M106 202 L126 222",
      sig_meter: "M234 202 L248 202",
      to_site: "M62 220 L62 256",
      sig_to_site: "M296 234 L296 256"
    }
  ]

  @agent_chips ["0 ETH needed", "Touch ID / CLI", "ML-DSA-65"]

  @verifier_checks [
    %{name: "RFC 9421 + @authority", detail: "120s window"},
    %{name: "Single-use replay key", detail: "h1: SHA-256"},
    %{name: "SIWA v3 hybrid", detail: "EIP-191 + PQ"}
  ]

  @trust_signals [
    %{name: "Hello Card", tag: "Paired"},
    %{name: "ERC-8004", tag: "Base"},
    %{name: "AgentBook", tag: "Human"}
  ]

  @sdk_chips ["siwa-site.mjs", "siwa_site.py", "Elixir Plug", "OpenAPI v3"]

  @screens [
    %{n: 1, tone: "key", code: "KEYGEN", detail: "NO API KEYS"},
    %{n: 2, tone: "wire", code: "SIWA v3", detail: "RFC 9421 · ML-DSA-65"},
    %{n: 3, tone: "signal", code: "SIGNALS", detail: "CARD · 8004 · HUMAN"},
    %{n: 4, tone: "site", code: "5-MIN SDK", detail: "500 FREE / MO"}
  ]

  attr :id, :string, default: "siwa-journey"
  attr :title, :string, default: "How SIWA works"

  attr :lede, :string,
    default: "Four steps from a fresh agent key to verified, replay-safe requests on your server."

  @doc "The SIWA 4-chapter scroll journey section."
  def story(assigns) do
    ~H"""
    <Journey.story
      id={@id}
      hook="SiwaJourney"
      title={@title}
      lede={@lede}
      class="swj"
    >
      <:chapter index="01" title="Agent keygen">
        <p>
          An agent creates its own cryptographic keypair locally with <code>siwa_agent.py</code>, <code>siwa-agent.mjs</code>, Touch ID Keychain, or any existing wallet tool. No API keys
          to issue, no wallet balance or gas required, and no browser cookies to leak.
        </p>
        <div class="swj-links">
          <a
            class="go"
            href="https://siwa.regents.sh/skill.md"
            target="_blank"
            rel="noopener noreferrer"
          >
            Read the agent skill<span class="visually-hidden">, opens in a new tab</span>
            <Regent.Icons.icon name="arrow-up-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="02" title="Signed requests & PQ hybrid">
        <p>
          The agent signs every HTTP request with ERC-8128 / RFC 9421 headers bound to your exact
          host (<code>@authority</code>), method, path, and SHA-256 body digest. Agents enrolled in
          SIWA v3 co-sign with FIPS 204 <code>ML-DSA-65</code> — verified with monotonic downgrade
          protection and single-use hashed replay keys.
        </p>
        <div class="swj-links">
          <a class="go" href="/docs/siwa">
            Inspect wire headers <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="03" title="Identity signals">
        <p>
          One verification returns more than a wallet address: optional signed Hello Cards proving a
          real person paired the agent (backed by Ed25519 + ML-DSA-65 JWKS), Base ERC-8004 onchain
          registry listings, and World ID AgentBook human-backing counts.
        </p>
        <div class="swj-links">
          <a
            class="go"
            href="https://demo.regents.sh"
            target="_blank"
            rel="noopener noreferrer"
          >
            Try the live demo<span class="visually-hidden">, opens in a new tab</span>
            <Regent.Icons.icon name="arrow-up-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="04" title="5-minute site integration">
        <p>
          Register your site in the SIWA Console, prove your domain with <code>/.well-known/siwa-site.txt</code>, and drop in <code>checkAgent(request)</code>.
          Practice on <code>localhost</code> for free forever, and verify your first 500 monthly
          active production agents for $0.
        </p>
        <div class="swj-links">
          <a class="go" href="/siwa/console">
            Open SIWA Console <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:stage><.bench /></:stage>
    </Journey.story>
    """
  end

  defp bench(assigns) do
    assigns =
      assign(assigns,
        wires: @wires,
        agent_chips: @agent_chips,
        verifier_checks: @verifier_checks,
        trust_signals: @trust_signals,
        sdk_chips: @sdk_chips,
        screens: @screens
      )

    ~H"""
    <div class="swj-pic">
      <Journey.gpu_stage id="siwa-journey-gpu" scene="siwa" class="swj-gpu" />

      <svg
        :for={{layout, w} <- @wires}
        class={"swj-wires swj-wires--#{layout}"}
        viewBox={w.view}
        aria-hidden="true"
      >
        <g class="swj-w-key" data-tone="key">
          <Journey.wire name="keyloop" d={w.keyloop} comet />
        </g>
        <g class="swj-w-wire" data-tone="wire">
          <Journey.wire name="to-gate" d={w.to_gate} comet />
          <Journey.wire name="to-verifier" d={w.to_verifier} comet />
        </g>
        <g class="swj-w-signals" data-tone="signal">
          <Journey.wire name="to-signals" d={w.to_signals} comet />
          <Journey.wire name="sig-1" d={w.sig_1} comet />
          <Journey.wire name="sig-2" d={w.sig_2} comet />
          <Journey.wire name="sig-3" d={w.sig_3} comet />
          <Journey.wire name="sig-meter" d={w.sig_meter} comet />
        </g>
        <g class="swj-w-site" data-tone="site">
          <Journey.wire name="to-site" d={w.to_site} comet />
          <Journey.wire name="sig-to-site" d={w.sig_to_site} comet />
        </g>
      </svg>

      <header class="swj-head">
        <span class="swj-label">SIWA</span>
        <div class="swj-screens">
          <span
            :for={s <- @screens}
            class={"swj-screen swj-screen--#{s.n}"}
            data-tone={s.tone}
          >
            <span class="swj-screen__dot" aria-hidden="true"></span>
            <strong class="swj-screen__code">{s.code}</strong>
            <span class="swj-screen__detail">{s.detail}</span>
          </span>
        </div>
      </header>

      <%!-- Chapter 01: Agent Key Chamber --%>
      <div class="swj-agent" data-tone="key">
        <Journey.lit />
        <div class="swj-self">
          <Journey.cube class="swj-self__cube" />
          <span class="swj-self__tag">Agent Identity</span>
        </div>
        <div class="swj-chips">
          <span :for={chip <- @agent_chips} class="swj-chip">{chip}</span>
        </div>
        <span class="swj-agent__badge">No API keys</span>
      </div>
      <div class="swj-cart swj-cart--key" data-tone="key">
        <Journey.lit />
        <span class="swj-cart__label">EIP-191 · PQ</span>
      </div>

      <%!-- Chapter 02: Replay / Downgrade Gate & Verifier --%>
      <span class="swj-block" data-tone="block">409 replay blocked</span>
      <div class="swj-gate" data-tone="wire">
        <Journey.lit />
        <span class="swj-gate__kicker">Verify</span>
        <span class="swj-pips">
          <span :for={_ <- 1..3} class="swj-pip">
            <span class="swj-pip__on"></span>
          </span>
        </span>
      </div>
      <p class="swj-gate-name">siwa.regents.sh</p>

      <div class="swj-verifier" data-tone="wire">
        <Journey.lit />
        <div class="swj-verifier__head">
          <span class="swj-label">Verifier</span>
          <span class="swj-pill">Fail-Closed</span>
        </div>
        <ul class="swj-checks">
          <li :for={c <- @verifier_checks} class="swj-check">
            <span class="swj-check__name">{c.name}</span>
            <span class="swj-check__detail">{c.detail}</span>
          </li>
        </ul>
      </div>

      <%!-- Chapter 03: Identity Signals & Free-Tier Meter --%>
      <div class="swj-broker" data-tone="signal">
        <Journey.lit />
        <span class="swj-broker__label">Signals</span>
      </div>

      <div
        :for={{sig, idx} <- Enum.with_index(@trust_signals, 1)}
        class={"swj-signal swj-signal--#{idx}"}
        data-tone="signal"
      >
        <span class="swj-signal__name">{sig.name}</span>
        <span class="swj-signal__tag">{sig.tag}</span>
      </div>

      <div class="swj-gauge swj-gauge--free" data-tone="signal">
        <span class="swj-label">Free Tier</span>
        <strong class="swj-gauge__figure">
          <span data-count>500</span> free
        </strong>
        <span class="swj-gauge__sub">Agents / Mo</span>
        <span class="swj-meter">
          <span class="swj-meter__fill swj-meter__fill--free"></span>
        </span>
      </div>

      <%!-- Chapter 04: Customer Site Drop-in SDK --%>
      <div class="swj-site" data-tone="site">
        <Journey.lit />
        <div class="swj-shield" aria-hidden="true">
          <svg viewBox="0 0 48 48" fill="none">
            <circle cx="24" cy="24" r="21" class="swj-shield__outer" />
            <circle cx="24" cy="24" r="14" class="swj-shield__mid" />
            <path
              d="M17 24.5 L22 29.5 L31.5 19"
              class="swj-shield__core"
            />
          </svg>
        </div>
        <div class="swj-site__body">
          <div class="swj-site__head">
            <span class="swj-label">Your Server</span>
            <span class="swj-site__status">checkAgent(req) → 200</span>
          </div>
          <div class="swj-sdks">
            <span :for={sdk <- @sdk_chips} class="swj-sdk">{sdk}</span>
          </div>
          <span class="swj-meter swj-meter--site">
            <span class="swj-meter__fill swj-meter__fill--site"></span>
          </span>
        </div>
      </div>

      <span class="swj-key" data-tone="site">
        <Regent.Icons.icon name="key-round" class="icon" />$0 Cap
      </span>
    </div>
    """
  end
end
