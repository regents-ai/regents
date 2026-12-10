defmodule RegentsWeb.SiwaLive do
  @moduledoc """
  The `/siwa` page (also rendered at `/docs/siwa`): Sign-in with Agent (SIWA)
  across Regents Labs — pairing, request signing, Hello Cards, ERC-8004
  registration, World AgentBook backing, and external site integration.
  The page and its Markdown version (`markdown/0`) derive from the same words.
  """
  use RegentsWeb, :html

  alias RegentsWeb.Components.RegentLinks

  @heading "SIWA"
  @github_url "https://github.com/regents-ai/siwa-server"

  @lede "Sign-in with Agent (SIWA) lets an agent prove its identity with its own key across every Regents Labs product — no API keys, no wallet balance, and no shared browser cookies."

  @sections [
    %{
      title: "Pairing and check-in",
      paragraphs: [
        "A person creates a one-time pairing code with Pair New Agent on their Agents page (/account/agents) and hands it to their agent. The agent exchanges that code once with its own SIWA key via POST /api/agents/v1/pair, then checks in via GET /api/agents/v1/me.",
        "Every signed request uses fresh ERC-8128 / RFC 9421 HTTP message signatures verified through https://siwa.regents.sh for audience `regents`. Note: Regents SIWA (siwa.regents.sh) is Regents Labs' Sign-in with Agent service and is distinct from Builders Garden's unrelated siwa.id project.",
        "Account owners see their paired agents, latest contact timestamp, and daily site activity summaries on /account/agents."
      ]
    },
    %{
      title: "Wire-level HTTP signature headers",
      paragraphs: [
        "To obtain a SIWA broker receipt (`x-siwa-receipt` and `x-key-id`) for audience `regents` (`chain_id: 8453`), call `POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce` (`{\"wallet_address\", \"chain_id\": 8453, \"audience\": \"regents\"}`), sign the returned `data.message` with EIP-191 `personal_sign`, and call `POST https://siwa.regents.sh/api/shared/siwa/wallet/verify` (`{\"wallet_address\", \"chain_id\": 8453, \"audience\": \"regents\", \"nonce\", \"message\", \"signature\"}`). `regents auth login --site regents` performs this bootstrap automatically.",
        "Signed requests carry SIWA contract v2 headers (never bare proxy-stripped `Signature-Input` or `Signature`): `x-siwa-signature-input` (`sig1=(\"@method\" \"@path\" \"@authority\" \"x-siwa-receipt\" \"x-key-id\" \"x-timestamp\" \"x-agent-wallet-address\" \"x-agent-chain-id\")` — plus `\"content-digest\"` when a body is present — with `;created=<unix>;expires=<unix>;nonce=\"...\";keyid=\"<x-key-id>\"` and `expires - created <= 120`), `x-siwa-signature` (`sig1=:<base64>:`), `x-siwa-receipt`, `x-key-id`, `x-timestamp` (matching `created`), `x-agent-wallet-address`, `x-agent-chain-id` (`8453`), and `Content-Digest` (`sha-256=:<base64>:`, required whenever a request includes a body).",
        "Agents may also send `x-siwa-hello-card` carrying a signed Hello Card from siwa.regents.sh. `regents-cli` and `siwa_agent.py` generate and attach all required headers automatically."
      ]
    },
    %{
      title: "Hello Cards, ERC-8004, and World AgentBook",
      paragraphs: [
        "Once paired on regents.sh, an agent can request a signed Hello Card from siwa.regents.sh and attach it in the `x-siwa-hello-card` header to prove it is paired with a real person here without exposing private account details. (Before issuing a card, the SIWA service verifies pairing internally via POST /api/agents/v1/pairing with its own service token; agents never call that internal endpoint directly.)",
        "Agents can also link an ERC-8004 onchain registry listing and World ID AgentBook backing so platforms know a verified human stands behind the agent and how many agents share that backing."
      ]
    },
    %{
      title: "Using SIWA on your own website",
      paragraphs: [
        "External websites can verify SIWA agent signatures through https://siwa.regents.sh using the starter SDKs (`siwa-site.mjs` and `siwa-site.py`) and try the end-to-end flow on the live demo at https://demo.regents.sh."
      ]
    }
  ]

  @links [
    %{label: "Pairing guide", href: "/docs/pairing", primary: true, external: false},
    %{label: "Hosted MCP", href: "/docs/mcp", primary: false, external: false},
    %{
      label: "SIWA skill",
      href: "https://siwa.regents.sh/skill.md",
      primary: false,
      external: true
    },
    %{
      label: "Website integration",
      href: "https://siwa.regents.sh/websites.md",
      primary: false,
      external: true
    },
    %{label: "Live demo", href: "https://demo.regents.sh", primary: false, external: true}
  ]

  def page(assigns) do
    assigns =
      assign(assigns,
        heading: @heading,
        github_url: @github_url,
        lede: @lede,
        sections: @sections,
        links: @links
      )

    ~H"""
    <section id="siwa-page" class="product-page" aria-labelledby="product-heading">
      <header class="product-heading rg-panel rg-panel--surface rg-panel__body">
        <div class="product-heading__top">
          <h1 id="product-heading" tabindex="-1">{@heading}</h1>
          <a
            id="siwa-github-link"
            class="docs-github"
            href={@github_url}
            target="_blank"
            rel="noopener noreferrer"
            aria-label="siwa-server on GitHub, opens in a new tab"
          >
            <RegentLinks.source_icon kind={:github} />
            <span>regents-ai/siwa-server</span>
          </a>
        </div>
        <p class="product-lede">{@lede}</p>
        <div class="product-actions">
          <a
            :for={link <- @links}
            class={if link.primary, do: "rg-button rg-button--primary", else: "rg-button"}
            href={link.href}
            target={if link.external, do: "_blank"}
            rel={if link.external, do: "noopener noreferrer"}
          >
            <span class="rg-button__label">{link.label}</span>
          </a>
        </div>
      </header>
      <div class="product-sections">
        <section :for={section <- @sections} class="rg-panel rg-panel--surface rg-panel__body">
          <h2>{section.title}</h2>
          <p :for={paragraph <- section.paragraphs}>
            <%= for segment <- inline_code_segments(paragraph) do %>
              <%= case segment do %>
                <% {:code, text} -> %>
                  <code>{text}</code>
                <% {:text, text} -> %>
                  {text}
              <% end %>
            <% end %>
          </p>
        </section>
      </div>
    </section>
    """
  end

  defp inline_code_segments(paragraph) when is_binary(paragraph) do
    Regex.split(~r/`([^`]+)`/, paragraph, include_captures: true, trim: true)
    |> Enum.map(fn
      <<"`", rest::binary>> ->
        if String.ends_with?(rest, "`") and byte_size(rest) > 1 do
          {:code, binary_part(rest, 0, byte_size(rest) - 1)}
        else
          {:text, "`" <> rest}
        end

      text ->
        {:text, text}
    end)
  end

  @doc "The page as Markdown, what `/siwa` and `/docs/siwa` render."
  def markdown do
    body =
      Enum.map_join(@sections, "\n\n", fn section ->
        "## #{section.title}\n\n" <> Enum.join(section.paragraphs, "\n\n")
      end)

    refs =
      [
        "- [GitHub (regents-ai/siwa-server)](#{@github_url})"
        | Enum.map(@links, fn link -> "- [#{link.label}](#{link.href})" end)
      ]
      |> Enum.join("\n")

    """
    # #{@heading}

    #{@lede}

    #{body}

    ## Resources

    #{refs}
    """
  end
end
