defmodule RegentsWeb.Cloak.Journey do
  @moduledoc """
  Cloak's 4-mode Live Schematic scroll journey (`#cloak-journey`): Local AI,
  Private Cloud, P2P Work to Earn, and Private Payments.

  Wires real Cloak macOS app windows directly into the animated SVG circuit bench
  (airgap loop, `127.0.0.1:8742` firewall gate, `Idle Cap` peer fan-out, and split
  shielded vault vs. public payment rails). Shared across both `/` and `/cloak`.

  Built on Regent's shared `RegentsWeb.Components.Journey` studio bench grammar
  with `assets/js/cloak/journey.ts` (Anime.js 5.0.0 scrubbed timeline),
  `assets/js/cloak/journey/shader.ts` (vgpu 0.6.0 demand-rendered studio
  lighting), and `assets/css/marketing/cloak_journey.css`. Zero DB calls on mount.
  """

  use Phoenix.Component

  alias RegentsWeb.Components.Journey

  @local_models ["Qwen 4", "Inkling-2-mini", "OpenFace Swarm"]

  @cloud_providers [
    %{name: "NEAR AI / Phala", detail: "TEE, Proofs"},
    %{name: "Venice / Pearl", detail: "ZDR · EU Inference"},
    %{name: "Boundless / zkAPI", detail: "Tor, E2EE"}
  ]

  @earn_peers [
    %{name: "Darkbloom", tag: "MLX"},
    %{name: "Antseed", tag: "Colony"},
    %{name: "Taskmarket", tag: "Jobs"}
  ]

  @private_rails ["RAILGUN", "Privacy Pools v2", "Zcash", "zkAPI"]
  @public_rails ["Base x402", "Tempo MPP"]

  @screens [
    %{n: 1, tone: "local", code: "LOCAL ONLY", detail: "0 BYTES OUT", nav: "Local"},
    %{n: 2, tone: "cloud", code: "CLOAK INCOGNITO", detail: "127.0.0.1:8742", nav: "Cloud"},
    %{n: 3, tone: "earn", code: "IDLE EARN", detail: "0% CUT, USDC", nav: "Work"},
    %{n: 4, tone: "pay", code: "PRIVATE MONEY", detail: "TLA+ SHIELDED", nav: "Private"}
  ]

  @wires [
    wide: %{
      view: "0 0 768 576",
      airgap: "M 24 52 H 472 V 332 H 24 Z",
      to_gate: "M 472 75 L 506 75",
      to_cloud: "M 624 100 L 624 110",
      to_earn: "M 472 300 L 498 300",
      earn_p1: "M 572 300 C 590 300, 590 278, 608 278",
      earn_p2: "M 572 300 L 608 300",
      earn_p3: "M 572 300 C 590 300, 590 322, 608 322",
      earn_pay: "M 572 346 L 608 346",
      to_vault: "M 254 332 L 254 396",
      earn_to_public: "M 624 378 C 624 388, 562 388, 562 396"
    },
    narrow: %{
      view: "0 0 360 356",
      airgap: "M 12 34 H 348 V 244 H 12 Z",
      to_gate: "M 92 244 L 92 254",
      to_cloud: "M 142 298 L 154 298",
      to_earn: "M 56 244 L 56 260",
      earn_p1: "M 86 298 L 100 274",
      earn_p2: "M 86 298 L 100 298",
      earn_p3: "M 86 298 L 100 322",
      earn_pay: "M 228 298 L 240 298",
      to_vault: "M 120 244 L 120 254",
      earn_to_public: "M 294 244 L 294 254"
    }
  ]

  attr :id, :string, default: "cloak-journey"
  attr :title, :string, default: "Cloak"
  attr :lede, :string, default: "Four private modes in one open-source desktop app."
  attr :on_cloak_page, :boolean, default: false

  @doc "The Cloak 4-mode Live Schematic scroll journey section."
  def story(assigns) do
    assigns =
      assign(assigns,
        wires: @wires,
        screens: @screens,
        local_models: @local_models,
        cloud_providers: @cloud_providers,
        earn_peers: @earn_peers,
        private_rails: @private_rails,
        public_rails: @public_rails
      )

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
          Pick a model sized for your computer and chat offline—no account, no Python setup, and no
          cloud bill. Your apps and coding agents share that same managed model alongside OpenFace
          Model Swarm, Secrets &amp; SSH Broker, marimo Notebooks, BioEmu2-MLX, and signed Cloak
          Benchmarks.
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
          Inspect and scrub cloud prompts before a byte leaves your computer. Cloak Incognito puts
          one PolicyEpoch switch, automatic secret blocking, reversible PII masking, and daily
          spend caps ahead of 20 cloud provider groups—including NEAR AI, Venice, Boundless, Surplus,
          Phala, Pearl (open-weight inference), Blackthorn, Gray.ai, and zkAPI over Tor.
        </p>
        <div class="ckj-links">
          <a class="go" href="/docs/cloak/claude-code">
            Connect coding agents <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>
      <:chapter index="03" title="P2P Work to Earn">
        <p>
          Earn USDC on Taskmarket, serve idle Apple Silicon on Darkbloom (macOS 27+), or serve
          inference with Antseed Colony—all in one supervised cockpit with Bio &amp; Molecule, Yukon,
          Arkhai SCM, POIDH, IMD, and Malibu (pre-beta credits only) while you hold keys and Touch ID.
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
          Fund cloud AI or pay agents privately over Tor with Privacy Pools v2 (bulk screening,
          ENS over Tor, and ASP-free Ragequit), RAILGUN preview, Zcash Testnet Beta, and zkAPI.
          Public Base x402, Tempo MPP, and Relay bridges stay clearly separated behind Touch ID and
          47 TLA+ models.
        </p>
        <div class="ckj-links">
          <a class="go" href="/docs/trust-boundaries">
            Read trust boundaries <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </:chapter>

      <:stage>
        <div class="ckj-pic ckj-pic--v2">
          <Journey.gpu_stage id="cloak-journey-gpu" scene="cloak" class="ckj-gpu" />

          <header class="ckj-head">
            <div class="ckj-head__left">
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
            </div>
            <div class="ckj-mode-strip" aria-hidden="true">
              <span
                :for={s <- @screens}
                class={"ckj-mode-pill ckj-mode-pill--#{s.n}"}
                data-tone={s.tone}
              >
                <span class="ckj-mode-pill__dot"></span>
                <span>{s.nav}</span>
              </span>
            </div>
          </header>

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

          <%!-- Central-left real Cloak macOS app window plugged directly into the circuit --%>
          <div class="ckj-v2-app" data-tone="local">
            <Journey.lit />
            <img
              class="ckj-v2-shot ckj-v2-shot--1"
              src="/images/cloak/journey/local-models.webp"
              width="1440"
              height="900"
              alt="Cloak Local Models view"
              decoding="async"
            />
            <img
              class="ckj-v2-shot ckj-v2-shot--2"
              src="/images/cloak/journey/cloud-firewall.webp"
              width="1440"
              height="900"
              alt="Cloak Firewall Test view"
              decoding="async"
              loading="lazy"
            />
            <img
              class="ckj-v2-shot ckj-v2-shot--3"
              src="/images/cloak/journey/work-darkbloom.webp"
              width="1440"
              height="900"
              alt="Cloak Darkbloom Work view"
              decoding="async"
              loading="lazy"
            />
            <img
              class="ckj-v2-shot ckj-v2-shot--4"
              src="/images/cloak/journey/private-shield.webp"
              width="1440"
              height="900"
              alt="Cloak Private Funds view"
              decoding="async"
              loading="lazy"
            />
            <%!-- Glowing sidebar cursor tracking Cloak's actual left nav icons --%>
            <span class="ckj-v2-navpin" aria-hidden="true"></span>
            <%!-- Targeted highlight region over the live screenshot --%>
            <span class="ckj-v2-focus ckj-v2-focus--1" data-tone="local"></span>
            <span class="ckj-v2-focus ckj-v2-focus--2" data-tone="cloud"></span>
            <span class="ckj-v2-focus ckj-v2-focus--3" data-tone="earn"></span>
            <span class="ckj-v2-focus ckj-v2-focus--4" data-tone="pay"></span>
          </div>

          <%!-- Mode 01 right badge + offline chat card (fades back as Mode 02 arrives) --%>
          <div class="ckj-v2-local-card" data-tone="local">
            <Journey.lit />
            <div class="ckj-v2-local-head">
              <span class="ckj-label">Offline Local</span>
              <span class="ckj-pill">0 bytes out</span>
            </div>
            <img
              class="ckj-v2-thumb"
              src="/images/cloak/journey/local-chat.webp"
              width="1024"
              height="669"
              alt="Cloak offline chat guarantees"
              decoding="async"
            />
            <div class="ckj-models">
              <span :for={model <- @local_models} class="ckj-model">{model}</span>
            </div>
          </div>

          <%!-- Mode 02 right circuit: 127.0.0.1:8742 gate + Cloud Providers card --%>
          <div class="ckj-v2-gate" data-tone="cloud">
            <Journey.lit />
            <div class="ckj-v2-gate__top">
              <span class="ckj-gate__kicker">127.0.0.1:8742</span>
              <span class="ckj-pips">
                <span :for={_ <- 1..3} class="ckj-pip">
                  <span class="ckj-pip__on"></span>
                </span>
              </span>
            </div>
            <span class="ckj-v2-block" data-tone="block">400 secret blocked</span>
          </div>

          <div class="ckj-v2-cloud" data-tone="cloud">
            <Journey.lit />
            <div class="ckj-cloud__head">
              <span class="ckj-label">Private Cloud</span>
              <span class="ckj-pill">TEE / Tor</span>
            </div>
            <img
              class="ckj-v2-thumb ckj-v2-thumb--cloud"
              src="/images/cloak/journey/cloud-providers.webp"
              width="1440"
              height="900"
              alt="Cloak 13 Cloud Providers gallery"
              decoding="async"
              loading="lazy"
            />
            <ul class="ckj-providers">
              <li :for={p <- @cloud_providers} class="ckj-provider">
                <span class="ckj-provider__name">{p.name}</span>
                <span class="ckj-provider__detail">{p.detail}</span>
              </li>
            </ul>
          </div>

          <%!-- Mode 03 mid-right circuit: Idle Cap -> 3 peer chips + 0% cut gauge --%>
          <div class="ckj-v2-cap" data-tone="earn">
            <Journey.lit />
            <span>Idle Cap</span>
          </div>

          <div
            :for={{peer, idx} <- Enum.with_index(@earn_peers, 1)}
            class={"ckj-v2-peer ckj-v2-peer--#{idx}"}
            data-tone="earn"
          >
            <span class="ckj-peer__name">{peer.name}</span>
            <span class="ckj-peer__tag">{peer.tag}</span>
          </div>

          <div class="ckj-v2-gauge" data-tone="earn">
            <div class="ckj-v2-gauge__row">
              <strong class="ckj-v2-gauge__num"><span data-count>0</span>% cut</strong>
              <span class="ckj-gauge__sub">Direct USDC</span>
            </div>
            <span class="ckj-meter">
              <span class="ckj-meter__fill ckj-meter__fill--earn"></span>
            </span>
          </div>

          <%!-- Mode 04 bottom split bay: Real Send-to-Private sheet + Private Vault + Public Rails + Touch ID --%>
          <figure class="ckj-v2-bridge" data-tone="pay">
            <Journey.lit />
            <img
              src="/images/cloak/journey/private-bridge.webp"
              width="920"
              height="1086"
              alt="Cloak Send to Private Wallet native macOS sheet"
              decoding="async"
              loading="lazy"
            />
          </figure>

          <div class="ckj-vault ckj-v2-vault" data-tone="pay">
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
                <span class="ckj-vault__status">TLA+ Shielded</span>
              </div>
              <div class="ckj-rails">
                <span :for={rail <- @private_rails} class="ckj-rail">{rail}</span>
              </div>
              <span class="ckj-meter ckj-meter--pay">
                <span class="ckj-meter__fill ckj-meter__fill--pay"></span>
              </span>
            </div>
          </div>

          <div class="ckj-public ckj-v2-public" data-tone="public">
            <div class="ckj-public__head">
              <span class="ckj-label">Public Rails</span>
              <span class="ckj-public__note">Non-shielded</span>
            </div>
            <div class="ckj-public__rails">
              <span :for={rail <- @public_rails} class="ckj-public__rail">{rail}</span>
            </div>
          </div>

          <span class="ckj-key ckj-v2-key" data-tone="pay">
            <Regent.Icons.icon name="shield-check" class="icon" />Touch ID
          </span>
        </div>
      </:stage>
    </Journey.story>
    """
  end
end
