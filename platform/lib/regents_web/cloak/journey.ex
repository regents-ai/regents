defmodule RegentsWeb.Cloak.Journey do
  @moduledoc """
  Cloak's 4-mode scroll journey (`#cloak-journey`): Local AI, Private Cloud,
  P2P Work to Earn, and Private Payments.

  Built on Regent's shared `RegentsWeb.Components.Journey` studio bench grammar
  with `assets/js/cloak/journey.ts` (Anime.js 5.0.0 scrubbed timeline),
  `assets/js/cloak/journey/shader.ts` (vgpu 0.6.0 demand-rendered studio
  lighting), and `assets/css/marketing/cloak_journey.css` (light/dark token
  palette + reduced-motion and no-JS stills). Zero database calls on mount.
  """

  use Phoenix.Component

  alias RegentsWeb.Components.Journey

  @wires [
    wide: %{
      view: "0 0 768 576",
      airgap: "M132 138 A 50 50 0 1 1 131.9 138 Z",
      to_gate: "M228 178 L294 178",
      to_cloud: "M378 178 L454 178",
      to_earn: "M228 274 C264 274, 266 334, 306 334",
      earn_p1: "M388 334 C412 334, 412 301, 444 301",
      earn_p2: "M388 334 L444 334",
      earn_p3: "M388 334 C412 334, 412 369, 444 369",
      earn_pay: "M568 334 L604 334",
      to_vault: "M132 312 L132 422",
      earn_to_public: "M666 382 C666 406, 560 406, 516 422"
    },
    narrow: %{
      view: "0 0 360 356",
      airgap: "M84 62 A 28 28 0 1 1 83.9 62 Z",
      to_gate: "M152 88 L170 88",
      to_cloud: "M226 88 L242 88",
      to_earn: "M84 156 L84 184",
      earn_p1: "M106 202 L126 184",
      earn_p2: "M106 202 L126 202",
      earn_p3: "M106 202 L126 222",
      earn_pay: "M234 202 L248 202",
      to_vault: "M62 220 L62 244",
      earn_to_public: "M296 234 L296 244"
    }
  ]

  @local_models ["Qwen 4", "Inkling-2-mini", "OpenFace Swarm"]

  @cloud_providers [
    %{name: "NEAR AI · Phala", detail: "TEE · Proofs"},
    %{name: "Venice · Pearl", detail: "ZDR · EU"},
    %{name: "Boundless · zkAPI", detail: "Tor · E2EE"}
  ]

  @earn_peers [
    %{name: "Darkbloom", tag: "MLX"},
    %{name: "Antseed", tag: "Colony"},
    %{name: "Taskmarket", tag: "Jobs"}
  ]

  @private_rails ["RAILGUN", "Privacy Pools v2", "Zcash", "zkAPI"]
  @public_rails ["Base x402", "Tempo MPP"]

  @screens [
    %{n: 1, tone: "local", code: "LOCAL ONLY", detail: "0 BYTES OUT"},
    %{n: 2, tone: "cloud", code: "CLOAK INCOGNITO", detail: "127.0.0.1:8742"},
    %{n: 3, tone: "earn", code: "IDLE EARN", detail: "0% CUT · USDC"},
    %{n: 4, tone: "pay", code: "PRIVATE MONEY", detail: "TLA+ · SHIELDED"}
  ]

  attr :id, :string, default: "cloak-journey"
  attr :title, :string, default: "Cloak"
  attr :lede, :string, default: "Four private modes in one open-source desktop app."
  attr :on_cloak_page, :boolean, default: false

  @doc "The Cloak 4-mode scroll journey section."
  def story(assigns) do
    ~H"""
    <Journey.story
      id={@id}
      hook="CloakJourney"
      title={@title}
      lede={if(@on_cloak_page, do: nil, else: @lede)}
      compact_head={@on_cloak_page}
      class="ckj"
    >
      <:chapter index="01" title="Local AI">
        <p>
          Run the best, recent models offline on your own hardware. Freely use AI that you own.
          Simple downloads of recommended models for your machine, including optimized
          Inkling-2-mini and Qwen 4. In 0.11.0 Beta: OpenFace Model Swarm, first-class marimo
          Notebooks, local BioEmu2-MLX, and signed Cloak Benchmarks.
        </p>
        <div class="ckj-links">
          <a class="go" href={if(@on_cloak_page, do: "/cloak/download", else: "/cloak")}>
            {if(@on_cloak_page, do: "Download Cloak", else: "Try Cloak")}
            <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="02" title="Private Cloud">
        <p>
          Your chats or personal agents can now act more safely and more privately. With Cloak on,
          PolicyEpoch, secret credential blocking, and PII masking sit ahead of 14 cloud providers —
          including NEAR AI, Venice, Boundless, Surplus, Phala, and zkAPI over Tor, plus Pearl
          Inference in 0.11.0 Beta.
        </p>
        <div class="ckj-links">
          <a class="go" href="/docs/cloak/claude-code">
            Connect coding agents <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="03" title="P2P Work to Earn">
        <p>
          Put idle Apple Silicon or GPU cycles to work on Darkbloom, Antseed (soon*), and
          Taskmarket. The first app to combine all services into one simple UI. In 0.11.0 Beta:
          Bio &amp; Molecule, Yukon Workbench, Arkhai SCM, IMD, POIDH, and Malibu (pre-beta credits
          only).
        </p>
        <div class="ckj-links">
          <a class="go" href={if(@on_cloak_page, do: "/cloak/install", else: "/cloak/download")}>
            {if(@on_cloak_page,
              do: "Install & checksums",
              else: "Download for Mac, Windows & Linux"
            )}
            <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="04" title="Private Payments">
        <p>
          Shield balances and pay APIs or agents privately across RAILGUN, Privacy Pools v2
          (ASP-independent ragequit &amp; Base Tor ENS), Zcash Testnet, and zkAPI credentials.
          Public Base x402 and Tempo MPP rails stay separate, with Touch ID, 44+ TLA+ models, and
          13 Lean 4 theorems.
        </p>
        <div class="ckj-links">
          <a class="go" href="/docs/trust-boundaries">
            Read trust boundaries <Regent.Icons.icon name="arrow-right" class="icon" />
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
        local_models: @local_models,
        cloud_providers: @cloud_providers,
        earn_peers: @earn_peers,
        private_rails: @private_rails,
        public_rails: @public_rails,
        screens: @screens
      )

    ~H"""
    <div class="ckj-pic">
      <Journey.gpu_stage id="cloak-journey-gpu" scene="cloak" class="ckj-gpu" />

      <svg
        :for={{layout, w} <- @wires}
        class={"ckj-wires ckj-wires--#{layout}"}
        viewBox={w.view}
        aria-hidden="true"
      >
        <g class="ckj-w-local" data-tone="local">
          <Journey.wire name="airgap" d={w.airgap} comet />
        </g>
        <g class="ckj-w-cloud" data-tone="cloud">
          <Journey.wire name="to-gate" d={w.to_gate} comet />
          <Journey.wire name="to-cloud" d={w.to_cloud} comet />
        </g>
        <g class="ckj-w-earn" data-tone="earn">
          <Journey.wire name="to-earn" d={w.to_earn} comet />
          <Journey.wire name="earn-p1" d={w.earn_p1} comet />
          <Journey.wire name="earn-p2" d={w.earn_p2} comet />
          <Journey.wire name="earn-p3" d={w.earn_p3} comet />
          <Journey.wire name="earn-pay" d={w.earn_pay} comet />
        </g>
        <g class="ckj-w-pay" data-tone="pay">
          <Journey.wire name="to-vault" d={w.to_vault} comet />
        </g>
        <g class="ckj-w-public" data-tone="public">
          <Journey.wire name="earn-to-public" d={w.earn_to_public} comet />
        </g>
      </svg>

      <header class="ckj-head">
        <span class="ckj-label">Cloak</span>
        <div class="ckj-screens">
          <span
            :for={s <- @screens}
            class={"ckj-screen ckj-screen--#{s.n}"}
            data-tone={s.tone}
          >
            <span class="ckj-screen__dot" aria-hidden="true"></span>
            <strong class="ckj-screen__code">{s.code}</strong>
            <span class="ckj-screen__detail">{s.detail}</span>
          </span>
        </div>
      </header>

      <%!-- Mode 01: Local AI airgapped chamber --%>
      <div class="ckj-local" data-tone="local">
        <Journey.lit />
        <div class="ckj-self">
          <Journey.cube class="ckj-self__cube" />
          <span class="ckj-self__tag">Local Machine</span>
        </div>
        <div class="ckj-models">
          <span :for={model <- @local_models} class="ckj-model">{model}</span>
        </div>
        <span class="ckj-local__badge">0 bytes out</span>
      </div>
      <div class="ckj-cart ckj-cart--local" data-tone="local">
        <Journey.lit />
        <span class="ckj-cart__label">MLX · GGUF</span>
      </div>

      <%!-- Mode 02: Private Cloud & Cloak Incognito Private Data Mask Gate --%>
      <span class="ckj-block" data-tone="block">400 secret blocked</span>
      <div class="ckj-gate" data-tone="cloud">
        <Journey.lit />
        <span class="ckj-gate__kicker">Gate</span>
        <span class="ckj-pips">
          <span :for={_ <- 1..3} class="ckj-pip">
            <span class="ckj-pip__on"></span>
          </span>
        </span>
      </div>
      <p class="ckj-gate-name">127.0.0.1:8742</p>

      <div class="ckj-cloud" data-tone="cloud">
        <Journey.lit />
        <div class="ckj-cloud__head">
          <span class="ckj-label">Private Cloud</span>
          <span class="ckj-pill">TEE · Tor</span>
        </div>
        <ul class="ckj-providers">
          <li :for={p <- @cloud_providers} class="ckj-provider">
            <span class="ckj-provider__name">{p.name}</span>
            <span class="ckj-provider__detail">{p.detail}</span>
          </li>
        </ul>
      </div>

      <%!-- Mode 03: P2P Work to Earn --%>
      <div class="ckj-cap" data-tone="earn">
        <Journey.lit />
        <span class="ckj-cap__label">Idle Cap</span>
      </div>

      <div
        :for={{peer, idx} <- Enum.with_index(@earn_peers, 1)}
        class={"ckj-peer ckj-peer--#{idx}"}
        data-tone="earn"
      >
        <span class="ckj-peer__name">{peer.name}</span>
        <span class="ckj-peer__tag">{peer.tag}</span>
      </div>

      <div class="ckj-gauge ckj-gauge--earn" data-tone="earn">
        <span class="ckj-label">P2P Earn</span>
        <strong class="ckj-gauge__figure">
          <span data-count>0</span>% cut
        </strong>
        <span class="ckj-gauge__sub">Direct USDC</span>
        <span class="ckj-meter">
          <span class="ckj-meter__fill ckj-meter__fill--earn"></span>
        </span>
      </div>

      <%!-- Mode 04: Private Payments Shielded Vault Pack --%>
      <div class="ckj-vault" data-tone="pay">
        <Journey.lit />
        <div class="ckj-shield" aria-hidden="true">
          <svg viewBox="0 0 48 48" fill="none">
            <circle cx="24" cy="24" r="21" class="ckj-shield__outer" />
            <circle cx="24" cy="24" r="14" class="ckj-shield__mid" />
            <path
              d="M24 14 L32 18 V24.5 C32 29.4 28.6 33.4 24 35 C19.4 33.4 16 29.4 16 24.5 V18 Z"
              class="ckj-shield__core"
            />
          </svg>
        </div>
        <div class="ckj-vault__body">
          <div class="ckj-vault__head">
            <span class="ckj-label">Private Payments</span>
            <span class="ckj-vault__status">TLA+ · Shielded</span>
          </div>
          <div class="ckj-rails">
            <span :for={rail <- @private_rails} class="ckj-rail">{rail}</span>
          </div>
          <span class="ckj-meter ckj-meter--pay">
            <span class="ckj-meter__fill ckj-meter__fill--pay"></span>
          </span>
        </div>
      </div>

      <%!-- Separate non-shielded public payment rails (explicitly split from Private Payments) --%>
      <div class="ckj-public" data-tone="public">
        <div class="ckj-public__head">
          <span class="ckj-label">Public Rails</span>
          <span class="ckj-public__note">Non-shielded</span>
        </div>
        <div class="ckj-public__rails">
          <span :for={rail <- @public_rails} class="ckj-public__rail">{rail}</span>
        </div>
      </div>

      <span class="ckj-key" data-tone="pay">
        <Regent.Icons.icon name="shield-check" class="icon" />Touch ID
      </span>
    </div>
    """
  end
end
