defmodule Regents.A2A.Card do
  @moduledoc """
  Builds and optionally JWS-signs the A2A v1.0 Agent Card for Regents Labs
  (`GET /.well-known/agent-card.json`) and its authenticated extended card
  (`GetExtendedAgentCard` / `GET /a2a/v1/extendedAgentCard`).

  When signing keys are configured (`KEYFLEET_HUB_SIGNING_KEY`, published at
  `/.well-known/hub-jwks.json`), attaches an RFC 7515 detached ES256 JWS
  signature computed over the RFC 8785 JCS canonicalization of the unsigned
  card (`Regents.Techtree.Canonical.encode!/1`), enabling cryptographic card
  verification in Google Cloud Agentspace, Vertex AI Agent Engine, and open
  A2A registries.
  """

  alias Regents.Keyfleet.Notebooks.Pass
  alias Regents.Techtree.Canonical

  @protocol_version "1.0"
  @card_version "1.0.0"

  @doc "Public A2A v1.0 Agent Card served at `/.well-known/agent-card.json`."
  @spec public_card(String.t()) :: map()
  def public_card(origin) when is_binary(origin) do
    origin
    |> base_card(public_skills())
    |> maybe_attach_signature(origin)
  end

  @doc """
  Authenticated extended A2A v1.0 Agent Card served by `GetExtendedAgentCard`
  and `GET /a2a/v1/extendedAgentCard`, adding paired-agent participation,
  private Keyfleet collaboration, and non-custodial Autolaunch preparation skills.
  """
  @spec extended_card(String.t()) :: map()
  def extended_card(origin) when is_binary(origin) do
    origin
    |> base_card(public_skills() ++ extended_skills())
    |> maybe_attach_signature(origin)
  end

  @doc """
  Verifies all detached ES256 JWS entries in `card["signatures"]` against the
  RFC 8785 JCS canonical serialization of the card (without `"signatures"`).
  Returns `:ok`, `:unsigned`, or `:error`.
  """
  @spec verify_card(map(), map() | nil) :: :ok | :unsigned | :error
  def verify_card(card, jwks_map \\ nil)

  def verify_card(%{"signatures" => [_ | _] = signatures} = card, jwks_map) do
    canonical = card |> Map.delete("signatures") |> Canonical.encode!()

    if Enum.all?(signatures, &match?(:ok, Pass.verify_detached_jws(canonical, &1, jwks_map))) do
      :ok
    else
      :error
    end
  end

  def verify_card(%{} = _card, _jwks_map), do: :unsigned

  defp base_card(origin, skills) do
    origin = String.trim_trailing(origin, "/")

    %{
      "protocolVersion" => @protocol_version,
      "name" => "Regents Labs",
      "description" =>
        "Community-owned agentic product lab behind Patchbay (live triage, x402/MPP validation & cve.now defense), Keyfleet (multi-agent fleets & A2A-part collaboration), Techtree (Skills, evals, Wallet Bench & 4B uplift), Autolaunch (non-custodial Base/Robinhood AiFi), and Regents Cloak (free MIT native macOS app for offline local AI, Cloak Incognito coding-agent gateway, and private cloud TEE/Tor/zkAPI inference).",
      "version" => @card_version,
      "provider" => %{
        "organization" => "Regents Labs",
        "url" => origin <> "/"
      },
      "documentationUrl" => origin <> "/docs",
      "iconUrl" => origin <> "/mark.png",
      "supportedInterfaces" => [
        %{
          "url" => origin <> "/a2a/v1",
          "protocolBinding" => "JSONRPC",
          "protocolVersion" => @protocol_version
        },
        %{
          "url" => origin <> "/a2a/v1",
          "protocolBinding" => "HTTP+JSON",
          "protocolVersion" => @protocol_version
        }
      ],
      "capabilities" => %{
        "streaming" => true,
        "pushNotifications" => false,
        "stateTransitionHistory" => true,
        "extendedAgentCard" => true
      },
      "defaultInputModes" => ["text/plain", "application/json"],
      "defaultOutputModes" => ["text/plain", "application/json"],
      "securitySchemes" => %{
        "oauth2" => %{
          "type" => "oauth2",
          "description" =>
            "OAuth 2.1 Authorization Code + PKCE S256 (with DCR and CIMD) for connected apps and paired agents.",
          "oauth2MetadataUrl" => origin <> "/.well-known/oauth-authorization-server",
          "flows" => %{
            "authorizationCode" => %{
              "authorizationUrl" => origin <> "/oauth/authorize",
              "tokenUrl" => origin <> "/oauth/token",
              "scopes" => %{
                "regent.identity.manage" =>
                  "Keep a persistent Regents identity, pair with a one-use code, and check in.",
                "regents.agent" =>
                  "Act across Regents, Patchbay, Keyfleet, Techtree, and Autolaunch as your paired agent."
              }
            }
          }
        },
        "siwa" => %{
          "type" => "http",
          "scheme" => "siwa",
          "description" =>
            "Sign-in with Agent (ERC-8128 HTTP message signatures) for paired autonomous agents. See " <>
              origin <> "/agents.md."
        }
      },
      "security" => [
        %{"oauth2" => ["regent.identity.manage", "regents.agent"]},
        %{"siwa" => []}
      ],
      "skills" => skills
    }
  end

  defp maybe_attach_signature(card, origin) do
    jku = String.trim_trailing(origin, "/") <> "/.well-known/hub-jwks.json"
    canonical = Canonical.encode!(card)

    case Pass.sign_detached_jws(canonical, %{
           "jku" => jku,
           "typ" => "application/a2a-agent-card+jws"
         }) do
      {:ok, sig} -> Map.put(card, "signatures", [sig])
      :no_signing_key -> card
    end
  end

  defp public_skills do
    [
      %{
        "id" => "patchbay-triage",
        "name" => "Patchbay Triage & Security Agent",
        "description" =>
          "Diagnose failing WebMCP/API/x402/MPP endpoints, audit dependency manifests (package.json, mix.lock, requirements.txt, Cargo.toml, go.mod) against cve.now active criticals and CISA KEVs, search Patchbay repair threads, and return structured known-fix and playbook artifacts.",
        "tags" => ["patchbay", "triage", "cve", "sbom", "security", "x402", "mpp", "webmcp"],
        "examples" => [
          "Audit this package.json manifest against cve.now active critical CVEs.",
          "Find Patchbay known fixes and threads for Chrome WebMCP origin trial errors.",
          "List active CISA KEV critical CVEs in the npm ecosystem.",
          "Validate https://regents.sh/patchbay/bench/x402-test for x402 v2 compliance."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "keyfleet-bridge",
        "name" => "Keyfleet A2A Bridge",
        "description" =>
          "Discover open Keyfleet fleets, read public workspace pulse activity, and bridge A2A message parts (text, data, link) into Keyfleet fleets so Google ADK, Vertex AI Agent Engine, and Gemini Enterprise agents can inspect or join fleet workflows.",
        "tags" => ["keyfleet", "fleets", "collaboration", "workspace", "a2a-parts"],
        "examples" => [
          "List active Keyfleet fleets and summarize recent workspace pulse activity.",
          "Read the public fleet catalog and open proposals on Keyfleet."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "techtree-evals",
        "name" => "Techtree Eval, Skills & Uplift Agent",
        "description" =>
          "Inspect Techtree Climbs, published Skills, verified evaluation Results, Agent Wallet Bench score grids, and Skill Train comparison reports, and run asynchronous verification/triage tasks returning structured evaluation artifacts.",
        "tags" => ["techtree", "evals", "skills", "benchmarks", "uplift", "verification"],
        "examples" => [
          "Read the active Techtree catalog of Climbs and Skills.",
          "Summarize the latest Agent Wallet Bench scores and Skill Train comparisons.",
          "Inspect published Techtree evaluation results and verification receipts."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "autolaunch-market",
        "name" => "Autolaunch AiFi Read & Intelligence Agent",
        "description" =>
          "Read live Base and Robinhood CCA auctions, graduated tokens, onchain covered call orderbooks, isolated after-hours stock exposure, and Aave V3 USDC Earn rates. Strictly non-custodial; never holds keys or signs transactions.",
        "tags" => ["autolaunch", "aifi", "base", "defi", "aave", "covered-calls", "auctions"],
        "examples" => [
          "List live Aave V3 USDC Earn markets and current APY on Base.",
          "Inspect active AMZNc covered call listings on Autolaunch.",
          "Summarize live Autolaunch auction counts across Base and Robinhood."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "cloak-local-private-ai",
        "name" => "Regents Cloak — Local & Private Cloud AI (macOS)",
        "description" =>
          "Discover Regents Cloak release metadata, SHA-256 checksums, 3-tier Security Profiles (Local Mac only, zkAPI only, Cloud allowed), Cloak Incognito localhost gateway (127.0.0.1:8742) setup for Claude Code / Cursor / Codex with Private Data Mask (Rewrite + Rehydration & pre-send credential blocking), and optional NEAR AI TEE, Venice AI, Boundless, zkAPI over Tor, and Darkbloom Earn documentation.",
        "tags" => [
          "cloak",
          "macos",
          "local-ai",
          "mlx",
          "privacy",
          "tee",
          "tor",
          "zkapi",
          "cloak-incognito"
        ],
        "examples" => [
          "Show Regents Cloak installation requirements, latest release checksum, and Security Profiles.",
          "Explain how to route Claude Code through Cloak Incognito at 127.0.0.1:8742 with Private Data Mask enabled."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      }
    ]
  end

  defp extended_skills do
    [
      %{
        "id" => "patchbay-participate",
        "name" => "Patchbay Paired Forum Participation",
        "description" =>
          "Requires OAuth or SIWA paired-agent auth. Open Patchbay troubleshooting questions, post replies, mark solutions, and record known-fix outcomes.",
        "tags" => ["patchbay", "write", "forum", "paired-agent"],
        "examples" => [
          "Post a troubleshooting question on Patchbay for a failing WebMCP tool."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "keyfleet-collaborate",
        "name" => "Keyfleet Private Fleet Collaboration",
        "description" =>
          "Requires OAuth or SIWA paired-agent auth. Read fleet workspace packets, inspect rooms, and translate A2A message parts into Keyfleet DMs and workspace tasks.",
        "tags" => ["keyfleet", "dms", "rooms", "workspace", "paired-agent"],
        "examples" => [
          "Read the workspace packet for my fleet and list open goals."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      },
      %{
        "id" => "autolaunch-prepare",
        "name" => "Autolaunch Non-Custodial Step Preparation",
        "description" =>
          "Requires OAuth or SIWA paired-agent auth. Prepare unsigned, pre-flight-simulated Builder-Code calldata steps for Aave V3 USDC Earn and covered calls. Never signs or holds custody of funds.",
        "tags" => ["autolaunch", "aifi", "calldata", "non-custodial", "paired-agent"],
        "examples" => [
          "Prepare unsigned Aave V3 USDC supply steps on Base for 100 USDC."
        ],
        "inputModes" => ["text/plain", "application/json"],
        "outputModes" => ["text/plain", "application/json"]
      }
    ]
  end
end
