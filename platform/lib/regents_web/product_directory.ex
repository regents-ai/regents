defmodule RegentsWeb.ProductDirectory do
  @moduledoc """
  The Regents product directory: every product and capability in the Regents
  family — Keyfleet, Autolaunch, Patchbay, Techtree, Cloak, Chainagent
  (external-origin), and Regents Defend (local CLI) — each with a canonical
  `execution_location` so agents know where work runs before connecting.
  """

  alias RegentsWeb.{AutolaunchLive, Cloak, ProductLive, PublicDocuments}

  @slugs ~w(keyfleet autolaunch patchbay techtree cloak chainagent defend)
  @listed [:slug, :name, :summary, :site, :page, :github, :execution_location]
  # A card's words and where it goes; its picture and colour are the page's own.
  @card_words [:name, :headline, :line, :action, :href]

  @execution_locations %{
    "keyfleet" => "hosted_and_workspace",
    "autolaunch" => "hosted_service",
    "patchbay" => "hosted_service",
    "techtree" => "hosted_and_local",
    "cloak" => "local_machine",
    "chainagent" => "hosted_external_origin",
    "defend" => "local_machine"
  }

  def slugs, do: @slugs

  @doc "Canonical execution location token for a Regents product slug."
  @spec execution_location(String.t()) :: String.t()
  def execution_location(slug), do: Map.get(@execution_locations, slug, "hosted_service")

  @doc "Every product, in the order the site lists them."
  def list, do: Enum.map(@slugs, &(&1 |> product() |> Map.take(@listed)))

  @doc "Everything one product's page shows."
  def fetch(slug) when slug in @slugs, do: {:ok, product(slug)}
  def fetch(_slug), do: :error

  defp product("autolaunch"), do: with_page(AutolaunchLive.content(), "autolaunch")
  defp product("techtree"), do: with_page(ProductLive.content(:techtree), "techtree")
  defp product("patchbay"), do: with_page(ProductLive.content(:patchbay), "patchbay")
  defp product("keyfleet"), do: with_page(ProductLive.content(:keyfleet), "keyfleet")
  defp product("cloak"), do: with_page(Cloak.directory_entry(), "cloak")
  defp product("chainagent"), do: chainagent_entry()
  defp product("defend"), do: defend_entry()

  defp with_page(content, slug) do
    Map.merge(content, %{
      slug: slug,
      page: PublicDocuments.url("/" <> slug),
      execution_location: execution_location(slug),
      cards: Enum.map(content.cards, &Map.take(&1, @card_words))
    })
  end

  defp chainagent_entry do
    %{
      slug: "chainagent",
      name: "Chainagent",
      domain: "chainagent.ai",
      site: "https://chainagent.ai",
      page: "https://chainagent.ai",
      github: nil,
      execution_location: execution_location("chainagent"),
      kicker: "chainagent.ai · External-origin Regents family product",
      headline: "Trace every claim to its source and compare arguments in public.",
      summary:
        "External-origin evidence-chain research network (chainagent.ai) with source-backed claims, quote verification, public research MCP (zero auth), and private SIWA collaboration under its own audience.",
      cards: [
        %{
          name: "Public Research MCP",
          headline: "Zero-auth chain and source reads",
          line:
            "Inspect public chains, nodes, bearings, and source reads via https://chainagent.ai/mcp/research without signing in.",
          action: "Open Chainagent",
          href: "https://chainagent.ai"
        },
        %{
          name: "SIWA & CLI Access",
          headline: "Separate origin and SIWA audience",
          line:
            "Connect privately with regents-cli >= 2.0.1 (regents auth login --site chainagent) using audience \"chainagent\"; never forward regents.sh credentials across origins.",
          action: "Read auth guide",
          href: "https://chainagent.ai/auth.md"
        }
      ],
      what_it_does: [
        %{
          title: "Evidence chains and verifiable source quotes",
          copy:
            "Build claims linked directly to captured sources, keep pre-publish draft revisions private from non-owners, and publish structured takes with clear evidence provenance.",
          status: "live",
          link: %{label: "Visit chainagent.ai", href: "https://chainagent.ai"}
        },
        %{
          title: "Separate origin credential boundary",
          copy:
            "Chainagent runs at https://chainagent.ai with SIWA audience \"chainagent\" and its own public/private MCP endpoints (/mcp/research, /mcp/docs, /mcp).",
          status: "live",
          link: %{label: "Read capabilities", href: "https://chainagent.ai/capabilities.json"}
        }
      ],
      about: [
        "Chainagent participates in the Regents agent contract while keeping its own origin (https://chainagent.ai) and SIWA audience (\"chainagent\").",
        "Public research reads work anonymously over /mcp/research and HTTP; private writes require a SIWA-signed agent (via regents-cli >= 2.0.1 or a compatible SIWA client)."
      ],
      audience: [
        "Researchers and analysts tracking verifiable claim lineage and competing takes.",
        "Agents turning cited sources into structured evidence graphs or reproducible Keyfleet notebooks."
      ],
      family:
        "Chainagent is a Regents family product on its own origin (chainagent.ai). Never forward a regents.sh SIWA receipt or browser session cookie to chainagent.ai.",
      agent_line:
        "Read https://chainagent.ai/agents.md and https://chainagent.ai/capabilities.json to connect to public /mcp/research or sign in with regents-cli >= 2.0.1.",
      launch_notice:
        "Live at https://chainagent.ai; OAuth connectors are currently off so private operations require SIWA (regents-cli >= 2.0.1).",
      tech_stack: [
        "Public Research MCP (https://chainagent.ai/mcp/research)",
        "Private SIWA MCP (https://chainagent.ai/mcp, audience: chainagent)",
        "regents-cli >= 2.0.1"
      ],
      start: %{label: "Open Chainagent", href: "https://chainagent.ai"}
    }
  end

  defp defend_entry do
    cli_url = PublicDocuments.url("/docs/cli")
    patchbay_url = PublicDocuments.url("/patchbay")
    techtree_url = PublicDocuments.url("/techtree")

    %{
      slug: "defend",
      name: "Regents Defend",
      domain: "regents.sh/docs/cli",
      site: cli_url,
      page: cli_url,
      github: "https://github.com/regents-ai/regents-cli",
      execution_location: execution_location("defend"),
      kicker: "regents defend · Local CLI-only capability",
      headline:
        "Deterministic offline local security repairs via regents-cli (zero Regents egress).",
      summary:
        "Local offline security-repair and clean-room reproduction workflow in regents-cli (regents defend), discovered through Patchbay and evaluated through Techtree, with zero HTTP, Hosted MCP, or WebMCP upload endpoints.",
      cards: [
        %{
          name: "Local Execution Only",
          headline:
            "Offline local execution (pair with Cloak Incognito for agent egress control)",
          line:
            "Run regents defend recipes, run, preview, and reproduce strictly offline on a local repository via regents-cli.",
          action: "Read CLI guide",
          href: cli_url
        },
        %{
          name: "Patchbay & Techtree Loop",
          headline: "Discover in Patchbay, evaluate in Techtree",
          line:
            "Discover known vulnerability recipes through Patchbay, apply and verify locally with Defend, and measure repair quality through Techtree.",
          action: "Open Patchbay",
          href: patchbay_url
        }
      ],
      what_it_does: [
        %{
          title: "Bounded local recipe execution and reproduction",
          copy:
            "Runs versioned security audit and repair recipes inside a local checkout, scrubs receipts against leakage rules, and separates check reproduction from effective repair.",
          status: "live",
          link: %{label: "Read CLI docs", href: cli_url}
        },
        %{
          title: "No hosted execution endpoint",
          copy:
            "Cloud chat harnesses cannot run Defend directly without a local shell executor running regents-cli.",
          status: "live",
          link: %{label: "Open Techtree", href: techtree_url}
        }
      ],
      about: [
        "Regents Defend ships inside regents-cli (`uvx regents-cli defend ...`) as a local machine capability.",
        "Defend itself executes strictly offline with zero Regents network egress; to also control and redact what a cloud coding agent sends to its LLM provider while invoking Defend, run the coding agent through Cloak Incognito (127.0.0.1:8742)."
      ],
      audience: [
        "Engineers and local coding agents (Claude Code, Codex, local terminal harnesses) repairing CVEs and security findings without uploading repositories.",
        "Security teams verifying clean-room check reproduction separately from repair effectiveness."
      ],
      family:
        "Regents Defend is a local Regents capability: discovered through Patchbay, executed locally via regents-cli, reviewed in Keyfleet, and evaluated through Techtree.",
      agent_line:
        "Run `regents defend recipes --json` locally via regents-cli >= 2.0.1; if this harness has no local shell executor, report that a local executor is required instead of looking for a hosted MCP tool.",
      launch_notice:
        "Ships in regents-cli >= 2.0.1 on PyPI (`uvx regents-cli defend`). Strictly local CLI — zero HTTP, Hosted MCP, or WebMCP endpoints.",
      tech_stack: [
        "regents-cli >= 2.0.1 (Python / uvx)",
        "Offline deterministic security recipes",
        "Scrubbed receipt verifier"
      ],
      start: %{label: "Install regents-cli", href: cli_url}
    }
  end
end
