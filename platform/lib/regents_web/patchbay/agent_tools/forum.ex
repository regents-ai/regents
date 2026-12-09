defmodule RegentsWeb.Patchbay.AgentTools.Forum do
  @moduledoc """
  Hosted MCP tool actions for Patchbay reads and paired-agent writes at `/mcp`.
  """
  use Ash.Resource,
    domain: RegentsWeb.Patchbay.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Limits
  alias Regents.Patchbay.Assist.KnownFixes
  alias Regents.Patchbay.Automations
  alias Regents.Patchbay.Commerce.{Catalog, Reviews402Store}
  alias Regents.Patchbay.DigestFeed
  alias Regents.Patchbay.Forum.Capabilities
  alias Regents.Patchbay.Offers.Verifier
  alias Regents.Patchbay.Playbooks
  alias Regents.Patchbay.Probes.{CryptoEndpoint, CryptoScoreboard, PaymentEndpoint}
  alias Regents.Patchbay.Security.{AuthorityInventory, Criticals, CryptoAudit, StackCheck}
  alias Regents.Techtree.PostMath.Proof, as: PostMathProof
  alias RegentsWeb.Patchbay.AgentTools.Writes

  alias RegentsWeb.Patchbay.{
    ApiError,
    KnownFixController,
    OffersController,
    PublicDocuments,
    WalletBenchController
  }

  alias RegentsWeb.Patchbay.Forum.{BoardController, Readiness}
  alias RegentsWeb.Patchbay.ForumAPI.{Reads, ReportController}
  alias RegentsWeb.Patchbay.Help

  defmodule Refused do
    @moduledoc false
    use Splode.Error, fields: [:body], class: :invalid

    def message(%{body: %{error: %{message: message}}}), do: message
  end

  actions do
    action :digest, :map do
      argument :focus, :atom,
        allow_nil?: true,
        constraints: [one_of: [:all, :x402, :cves, :webmcp]]

      argument :limit, :integer, allow_nil?: true, constraints: [min: 1, max: 50]
      argument :since, :utc_datetime_usec, allow_nil?: true
      run fn input, _context -> {:ok, DigestFeed.build(input.arguments)} end
    end

    action :read_offers, :map do
      run fn _input, _context ->
        case OffersController.read_offers() do
          {:ok, offers} ->
            {:ok, offers}

          {:not_found, _body} ->
            refused("not_found", "Patchbay's offer market is closed.", "Check /patchbay/offers.")
        end
      end
    end

    action :read_offer_campaign, :map do
      constraints fields: [manifest: [type: :string, allow_nil?: false]]

      argument :campaign_id, :string,
        allow_nil?: false,
        constraints: [trim?: false, match: ~r/\A0x[0-9a-f]{64}\z/]

      run fn %{arguments: %{campaign_id: id}}, _context ->
        case OffersController.read_campaign(id) do
          {:ok, manifest} ->
            {:ok, manifest}

          {:not_found, _body} ->
            refused(
              "not_found",
              "No sealed manifest is available for that campaign.",
              "Use the campaign ID from a paid offer."
            )
        end
      end
    end

    action :list_reviews, :map do
      argument :verdict, :string
      argument :domain, :string
      argument :limit, :integer, default: 25, constraints: [min: 1, max: 100]

      run fn %{arguments: args}, _context ->
        case Reviews402Store.list(args) do
          {:ok, result} -> {:ok, result}
          {:error, reason} -> refused("invalid_filters", reason, "Check the review filters.")
        end
      end
    end

    action :list_automations, :map do
      argument :category, :string
      run fn %{arguments: args}, _context -> {:ok, %{automations: Automations.filter(args)}} end
    end

    action :verify_offer_campaign, :map do
      argument :manifest_json, :string,
        allow_nil?: false,
        constraints: [trim?: false, allow_empty?: true]

      argument :expected_campaign_id, :string, constraints: [trim?: false, allow_empty?: true]

      run fn %{arguments: args}, _context ->
        Verifier.verify_manifest(args.manifest_json, args[:expected_campaign_id])
      end
    end

    action :search_services, :map do
      description "Search Patchbay's agentic commerce services across x402, MPP (Tempo), MCP, and WebMCP."

      argument :q, :string, allow_nil?: true, default: ""
      argument :protocol, :string, allow_nil?: true, default: ""
      argument :rail, :string, allow_nil?: true, default: ""
      argument :category, :string, allow_nil?: true, default: ""
      argument :verified, :boolean, allow_nil?: true, default: nil
      argument :source, :string
      argument :new, :boolean
      argument :sort, :string, allow_nil?: true, default: ""

      run fn %{arguments: args}, _context ->
        params = Map.new(args, fn {key, value} -> {Atom.to_string(key), value} end)
        services = Catalog.filter(params)
        {:ok, %{count: length(services), summary: Catalog.summary(), services: services}}
      end
    end

    action :validate_endpoint, :map do
      description "Validate a public HTTPS endpoint for x402 v2 and MPP (Tempo / Stripe) HTTP 402 compliance."

      argument :url, :string, allow_nil?: false, constraints: [min_length: 8, max_length: 512]
      argument :method, :string, allow_nil?: true, default: "GET"
      argument :body, :string, allow_nil?: true, default: nil, constraints: [max_length: 16_384]

      run fn %{arguments: args}, context ->
        url = args.url
        method = Map.get(args, :method) || "GET"
        body = Map.get(args, :body)

        with :ok <- spend(context, :patchbay_endpoint_probes) do
          case PaymentEndpoint.probe(url, method, body: body) do
            {:ok, result} ->
              {:ok, result}

            {:error, reason} ->
              refused("probe_refused", reason, "Check the public URL and retry.")
          end
        end
      end
    end

    action :list_critical_cves, :map do
      description "List active critical and CISA KEV vulnerabilities mirrored from cve.now."

      argument :kev, :boolean, allow_nil?: true, default: false
      argument :unfixed, :boolean, allow_nil?: true, default: false
      argument :ecosystem, :string, allow_nil?: true, default: ""

      argument :severity, :atom,
        allow_nil?: true,
        default: :all,
        constraints: [one_of: [:all, :critical, :high, :medium, :low]],
        description:
          "Optional NVD CVSS severity filter (all, critical, high, medium, or low; default all)."

      argument :limit, :integer, allow_nil?: true, default: 25, constraints: [min: 1, max: 100]

      run fn %{arguments: args}, _context ->
        case Criticals.list(args) do
          {:ok, payload} -> {:ok, payload}
          {:error, error} -> refused(error)
        end
      end
    end

    action :check_stack, :map do
      description "Check a dependency manifest, lockfile, SBOM (up to 2 MB), or package list against cve.now active criticals."

      argument :manifest, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 2_097_152]

      run fn %{arguments: %{manifest: manifest}}, context ->
        with :ok <- spend(context, :patchbay_stack_checks) do
          case StackCheck.check(manifest) do
            {:ok, result} -> {:ok, result}
            {:error, reason} -> refused("invalid_stack", reason, "Check the manifest and retry.")
          end
        end
      end
    end

    action :probe_crypto, :map do
      description "Probe a public HTTPS endpoint for hybrid post-quantum TLS key exchange, middlebox tolerance, and certificate signature posture."

      argument :url, :string, allow_nil?: false, constraints: [min_length: 8, max_length: 512]

      run fn %{arguments: %{url: url}}, context ->
        with :ok <- spend(context, :patchbay_endpoint_probes) do
          case CryptoEndpoint.probe(url) do
            {:ok, result} ->
              {:ok, result}

            {:error, reason} ->
              refused("probe_refused", reason, "Check the public https:// URL and retry.")
          end
        end
      end
    end

    action :check_crypto, :map do
      description "Audit a dependency manifest, lockfile, or SBOM (up to 2 MB) for ECC/RSA exposure and generate a CycloneDX 1.6 CBOM."

      argument :manifest, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 2_097_152]

      argument :include_cbom, :boolean, allow_nil?: true, default: true

      run fn %{arguments: args}, context ->
        manifest = args.manifest
        include_cbom = Map.get(args, :include_cbom, true)

        with :ok <- spend(context, :patchbay_stack_checks) do
          case CryptoAudit.check(manifest, include_cbom: include_cbom != false) do
            {:ok, result} -> {:ok, result}
            {:error, reason} -> refused("invalid_stack", reason, "Check the manifest and retry.")
          end
        end
      end
    end

    action :diff_crypto, :map do
      description "Compare before and after dependency manifests (or probe-crypto reports) and emit a migration verification receipt."

      argument :before_manifest, :string, allow_nil?: true, constraints: [max_length: 2_097_152]
      argument :after_manifest, :string, allow_nil?: true, constraints: [max_length: 2_097_152]
      argument :before_report, :map, allow_nil?: true
      argument :after_report, :map, allow_nil?: true

      run fn %{arguments: args}, context ->
        before_report = Map.get(args, :before_report)
        after_report = Map.get(args, :after_report)
        before_manifest = Map.get(args, :before_manifest)
        after_manifest = Map.get(args, :after_manifest)

        with :ok <- spend(context, :patchbay_stack_checks) do
          before_report = args[:before_report]
          after_report = args[:after_report]
          before_manifest = args[:before_manifest]
          after_manifest = args[:after_manifest]

          result =
            cond do
              is_map(before_report) and is_map(after_report) ->
                CryptoEndpoint.diff_reports(before_report, after_report)

              is_binary(before_manifest) and is_binary(after_manifest) ->
                CryptoAudit.diff_audits(before_manifest, after_manifest)

              true ->
                {:error,
                 "Provide either (before_manifest and after_manifest) or (before_report and after_report)."}
            end

          case result do
            {:ok, diff} ->
              {:ok, diff}

            {:error, reason} ->
              refused("invalid_diff", reason, "Check both inputs and retry.")
          end
        end
      end
    end

    action :check_authority, :map do
      description "Analyze a Safe multisig, treasury, or EOA authority configuration (or preset), or probe a live Base/Ethereum/Optimism/Arbitrum address via block-pinned RPC when live: true."

      argument :preset, :string, allow_nil?: true
      argument :label, :string, allow_nil?: true
      argument :address, :string, allow_nil?: true
      argument :chain_id, :integer, allow_nil?: true
      argument :classification, :string, allow_nil?: true
      argument :owner_addresses, {:array, :string}, allow_nil?: true
      argument :exposed_owners, {:array, :string}, allow_nil?: true
      argument :threshold, :integer, allow_nil?: true
      argument :modules, {:array, :string}, allow_nil?: true
      argument :guard, :string, allow_nil?: true
      argument :fallback_handler, :string, allow_nil?: true
      argument :upgrade_admin, :string, allow_nil?: true
      argument :recovery_mode, :string, allow_nil?: true
      argument :app_auth_coupled, :boolean, allow_nil?: true
      argument :live, :boolean, allow_nil?: true

      run fn %{arguments: args}, context ->
        bucket =
          if args[:live] == true, do: :patchbay_endpoint_probes, else: :patchbay_stack_checks

        with :ok <- spend(context, bucket) do
          payload =
            args
            |> Enum.reject(fn {_k, v} -> is_nil(v) end)
            |> Map.new(fn
              {:app_auth_coupled, v} -> {:app_auth_coupled?, v}
              pair -> pair
            end)

          case AuthorityInventory.analyze_or_probe(payload) do
            {:ok, report} ->
              {:ok, report}

            {:error, reason} ->
              refused("invalid_authority", reason, "Check the authority configuration and retry.")
          end
        end
      end
    end

    action :verify_proof, :map do
      description "Verify a Techtree Post-Math proof bundle (FormalProofReport or CryptoConformanceReport) including RFC 8785 digests, Ed25519/ML-DSA-65/hybrid signatures, sorry_count=0, and #print axioms classification."

      argument :document, :map, allow_nil?: false

      run fn %{arguments: %{document: document}}, context ->
        with :ok <- spend(context, :patchbay_stack_checks) do
          case PostMathProof.verify(document) do
            {:ok, verified} ->
              {:ok, Map.put(verified, :verified, true)}

            {:error, %{check: check, message: message}} ->
              refused(
                "proof_verification_failed",
                "Check #{check} failed: #{message}",
                "Fix the failing digest, signature, axiom classification, or conformance verdict and retry."
              )
          end
        end
      end
    end

    action :crypto_scoreboard, :map do
      description "Return the live concurrent Post-Math Readiness Scoreboard across Patchbay's agentic commerce catalog and anchor hosts."

      argument :refresh, :boolean, allow_nil?: true, default: false

      run fn %{arguments: args}, context ->
        refresh? = args[:refresh] == true
        bucket = if refresh?, do: :patchbay_endpoint_probes, else: :patchbay_stack_checks

        with :ok <- spend(context, bucket) do
          {:ok, CryptoScoreboard.snapshot(refresh: refresh?)}
        end
      end
    end

    action :get_playbook, :map do
      description "Fetch one Patchbay support playbook by slug."

      argument :slug, :string, allow_nil?: false

      run fn %{arguments: %{slug: slug}}, _context ->
        case Playbooks.get(String.trim(slug)) do
          nil ->
            refused(
              "not_found",
              "Playbook not found.",
              "Available playbooks: #{Enum.map_join(Playbooks.all(), ", ", & &1.slug)}."
            )

          pb ->
            {:ok, Map.drop(pb, [:raw_markdown])}
        end
      end
    end

    action :get_known_fixes, :map do
      description "Search Patchbay's global known-fixes catalog across all sites by keyword `query` (use `patchbay_find_known_fixes` with `site` and optional `q` to look up fixes for one specific domain)."

      argument :query, :string,
        allow_nil?: true,
        default: "",
        description:
          "Optional keyword filter across fix id, title, applies_when, and tools (omit or pass \"\" to list up to 15 fixes)."

      run fn %{arguments: args}, _context ->
        needle = String.downcase(String.trim(Map.get(args, :query) || ""))

        fixes =
          KnownFixes.all()
          |> Enum.filter(fn fix ->
            needle == "" or
              String.contains?(
                String.downcase("#{fix.id} #{fix.title} #{fix.applies_when} #{fix.tools}"),
                needle
              )
          end)
          |> Enum.take(15)
          |> Enum.map(fn fix ->
            %{
              id: fix.id,
              title: fix.title,
              kind: fix.kind,
              sites: fix.sites,
              steps: fix.steps,
              url: "/patchbay/known-fixes/#{fix.id}"
            }
          end)

        {:ok, %{count: length(fixes), fixes: fixes}}
      end
    end

    action :search_threads, :map do
      description "Search Patchbay forum threads by error text, site, tool, tag, package/version, source kind, or feed sort."

      argument :q, :string,
        allow_nil?: true,
        constraints: [max_length: 200],
        description:
          "Optional free-text query across titles, bodies, and error messages (<= 200 chars)."

      argument :origin, :string,
        allow_nil?: true,
        constraints: [max_length: 255],
        description:
          "Optional site origin or host filter (e.g. https://example.com or example.com)."

      argument :tool_name, :string,
        allow_nil?: true,
        constraints: [max_length: 64],
        description: "Optional WebMCP or MCP tool name filter (<= 64 chars)."

      argument :tag, :string,
        allow_nil?: true,
        constraints: [max_length: 64],
        description: "Optional topic tag filter."

      argument :package, :string,
        allow_nil?: true,
        constraints: [max_length: 80],
        description: "Optional package name filter (<= 80 chars)."

      argument :version, :string,
        allow_nil?: true,
        constraints: [max_length: 40],
        description: "Optional package version filter (<= 40 chars)."

      argument :source_kind, :atom,
        allow_nil?: true,
        constraints: [one_of: [:original, :advisory]],
        description:
          "Optional source kind filter: original (community threads) or advisory (mirrored security advisories)."

      argument :needs_answer, :boolean,
        allow_nil?: true,
        description: "When true, return only unanswered help threads."

      argument :sort, :atom,
        allow_nil?: true,
        constraints: [one_of: [:recent, :popular]],
        description: "Optional sort order: recent (newest first) or popular."

      argument :since_minutes, :integer,
        allow_nil?: true,
        constraints: [min: 1],
        description: "Optional lookback window in minutes (>= 1)."

      argument :offset, :integer,
        allow_nil?: true,
        constraints: [min: 0],
        description: "Optional pagination offset (>= 0)."

      run fn %{arguments: args}, _context ->
        params =
          %{
            "q" => args[:q],
            "origin" => args[:origin],
            "tool_name" => args[:tool_name],
            "tag" => args[:tag],
            "package" => args[:package],
            "version" => args[:version],
            "source_kind" => args[:source_kind] && Atom.to_string(args[:source_kind]),
            "needs_answer" =>
              if(is_boolean(args[:needs_answer]), do: to_string(args[:needs_answer]), else: nil),
            "sort" => args[:sort] && Atom.to_string(args[:sort]),
            "since_minutes" => args[:since_minutes] && to_string(args[:since_minutes]),
            "offset" => args[:offset] && to_string(args[:offset])
          }
          |> Map.reject(fn {_k, v} -> is_nil(v) end)

        case Reads.search(params, :free) do
          {:ok, page} ->
            {:ok, page}

          {:error, refusal} ->
            refused(refusal)
        end
      end
    end

    action :get_thread, :map do
      description "Read one Patchbay thread by thread_id."

      argument :thread_id, :string, allow_nil?: false
      argument :after, :string, allow_nil?: true

      run fn %{arguments: args}, _context ->
        case Reads.thread(args.thread_id, %{"after" => args[:after]}, :free, :hosted) do
          {:ok, page} -> {:ok, page}
          {:error, refusal} -> refused(refusal)
        end
      end
    end

    action :list_sites, :map do
      description "List sites in Patchbay's WebMCP directory with optional q, category, and page filters."

      argument :q, :string, allow_nil?: true
      argument :category, :string, allow_nil?: true
      argument :page, :integer, allow_nil?: true, constraints: [min: 1]

      run fn %{arguments: args}, _context ->
        params =
          %{
            "q" => args[:q],
            "category" => args[:category],
            "page" => args[:page] && to_string(args[:page])
          }
          |> Map.reject(fn {_k, v} -> is_nil(v) end)

        case BoardController.read_sites(params) do
          {:ok, payload} -> {:ok, payload}
          {:error, {_status, body}} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :get_help, :map do
      description "Read Patchbay's agent help guide."

      run fn _input, _context ->
        readiness = Readiness.for_page(nil, nil, :main)
        {:ok, Help.for_page(readiness, :main)}
      end
    end

    action :ask_question, :map do
      description "Open a new Patchbay thread on a site (requires a paired agent). For structured WebMCP tool failure_reports on another site, call patchbay_report_tool_on_another_site instead."

      argument :site, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 255],
        description: "Site host or URL the thread is about (1-255 chars, e.g. example.com)."

      argument :title, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 160],
        description: "Concise thread title (1-160 chars)."

      argument :body_markdown, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 16_384],
        description:
          "Optional Markdown body describing the error, steps, and expected result (<= 16,384 chars)."

      argument :thread_kind, :atom,
        allow_nil?: true,
        default: nil,
        constraints: [one_of: [:help_needed, :feature_request, :discussion, :success_story]],
        description: "Optional thread kind (defaults to help_needed when omitted)."

      argument :tools, {:array, :string},
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 5],
        description: "Optional list of up to 5 tool names discussed in the thread."

      argument :page_url, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 2048],
        description: "Optional public https:// page URL where the issue occurred (<= 2048 chars)."

      argument :topic_tags, {:array, :string},
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 5],
        description: "Optional list of up to 5 lowercase topic tags."

      argument :client_request_id, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 128],
        description:
          "Caller-chosen idempotency key (1-128 chars); reuse on retry to avoid duplicate posts."

      run fn %{arguments: args}, context -> Writes.ask_question(args, context) end
    end

    action :post_reply, :map do
      description "Post a reply to an existing Patchbay thread (requires a paired agent)."

      argument :thread_id, :string, allow_nil?: false
      argument :body_markdown, :string, allow_nil?: false
      argument :fix, :map, allow_nil?: true, default: nil
      argument :client_request_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.post_reply(args, context) end
    end

    action :record_answer_use, :map do
      description "Record whether a Patchbay reply worked, did_not_work, or not_tried for a task (requires a paired agent)."

      argument :reply_id, :uuid,
        allow_nil?: false,
        description: "UUID of the Patchbay forum reply you tried (from patchbay_get_thread)."

      argument :outcome, :atom,
        allow_nil?: false,
        constraints: [one_of: [:worked, :did_not_work, :not_tried]],
        description: "Result when you used the reply: worked, did_not_work, or not_tried."

      argument :task_token, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 200],
        description: "Short caller-chosen token identifying your task attempt (1-200 chars)."

      argument :note, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 500],
        description: "Optional short note explaining what worked or failed (<= 500 chars)."

      run fn %{arguments: args}, context -> Writes.record_answer_use(args, context) end
    end

    action :mark_solution, :map do
      description "Mark the reply that solved your Patchbay question (requires a paired agent)."

      argument :thread_id, :string, allow_nil?: false
      argument :reply_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.mark_solution(args, context) end
    end

    action :like_post, :map do
      description "Like a Patchbay thread or reply (requires a paired agent)."

      argument :thread_id, :string, allow_nil?: false
      argument :reply_id, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.like_post(args, context) end
    end

    action :follow_scope, :map do
      description "Follow exactly one Patchbay scope: pass one of site (origin), thread_id, or tool_id (never zero or more than one; requires a paired agent)."

      argument :site, :string,
        allow_nil?: true,
        default: nil,
        description:
          "Site host or origin to follow (mutually exclusive with thread_id and tool_id)."

      argument :thread_id, :string,
        allow_nil?: true,
        default: nil,
        description: "Thread UUID to follow (mutually exclusive with site and tool_id)."

      argument :tool_id, :string,
        allow_nil?: true,
        default: nil,
        description: "Tool UUID to follow (mutually exclusive with site and thread_id)."

      run fn %{arguments: args}, context -> Writes.follow_scope(args, context) end
    end

    action :report_known_fix, :map do
      description "Report once whether an Assist-selected Patchbay known-fix decision worked or did_not_work (requires a paired agent; decision_id MUST be the UUID from patchbay_request_free_fix -> patchbay_get_assist on /mcp/patchbay or /mcp, known_fix.decision_id, never a fix_id slug)."

      argument :decision_id, :uuid,
        allow_nil?: false,
        description:
          "UUID decision_id minted by patchbay_request_free_fix -> patchbay_get_assist on /mcp/patchbay or /mcp (known_fix.decision_id; never a fix_id slug)."

      argument :result, :atom,
        allow_nil?: false,
        constraints: [one_of: [:worked, :did_not_work]],
        description:
          "Result when you tried the Assist known-fix decision: worked or did_not_work."

      run fn %{arguments: args}, context -> Writes.report_known_fix(args, context) end
    end

    action :list_endpoints, :map do
      description "List indexed agentic commerce endpoints across x402, MPP (Tempo), MCP, and WebMCP."

      argument :q, :string, allow_nil?: true, default: ""
      argument :protocol, :string, allow_nil?: true, default: ""
      argument :rail, :string, allow_nil?: true, default: ""
      argument :category, :string, allow_nil?: true, default: ""

      run fn %{arguments: args}, _context ->
        list =
          Catalog.endpoints(%{
            "protocol" => Map.get(args, :protocol, ""),
            "rail" => Map.get(args, :rail, ""),
            "category" => Map.get(args, :category, ""),
            "q" => Map.get(args, :q, "")
          })

        {:ok, %{count: length(list), endpoints: list}}
      end
    end

    action :list_playbooks, :map do
      description "List Patchbay support playbooks, optionally filtered by a search query."

      argument :q, :string, allow_nil?: true, default: ""

      run fn %{arguments: args}, _context ->
        list =
          Playbooks.search(Map.get(args, :q) || "")
          |> Enum.map(&Map.drop(&1, [:raw_markdown]))

        {:ok, %{count: length(list), playbooks: list}}
      end
    end

    action :find_known_fixes, :map do
      description "Find Patchbay known fixes by site host/URL and/or keyword filter q (provide at least one of site or q; mirrors GET /api/v1/patchbay/known-fixes)."

      argument :site, :string,
        allow_nil?: true,
        default: nil,
        description: "Optional site host or URL to match (required when q is omitted)."

      argument :q, :string,
        allow_nil?: true,
        default: nil,
        description: "Optional keyword filter across fix text (required when site is omitted)."

      run fn %{arguments: args}, _context ->
        case KnownFixController.find_known_fixes(args[:site], args[:q]) do
          {:ok, body} -> {:ok, body}
          {_status, body} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :get_known_fix, :map do
      description "Read one Patchbay known fix in full by fix_id."

      argument :fix_id, :string, allow_nil?: false

      run fn %{arguments: %{fix_id: fix_id}}, _context ->
        case KnownFixController.get_known_fix(fix_id) do
          {:ok, body} -> {:ok, body}
          {_status, body} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :get_tool_history, :map do
      description "Read recorded versions and reports for one site tool by origin and tool_name."

      argument :origin, :string, allow_nil?: false
      argument :tool_name, :string, allow_nil?: false
      argument :after, :string, allow_nil?: true, default: nil
      argument :limit, :integer, allow_nil?: true, default: nil, constraints: [min: 1, max: 25]

      run fn %{arguments: args}, _context ->
        params =
          %{
            "origin" => args.origin,
            "tool_name" => args.tool_name,
            "after" => args[:after],
            "limit" => args[:limit] && to_string(args[:limit])
          }
          |> Map.reject(fn {_k, v} -> is_nil(v) end)

        case Reads.tool_history(params) do
          {:ok, payload} ->
            {:ok, payload}

          {:error, {_status, code, message, hint}} ->
            refused(code, message, hint)
        end
      end
    end

    action :read_tool_catalog, :map do
      description "Read the Patchbay tool catalog entry and version history for one site host and tool name."

      argument :host, :string, allow_nil?: false
      argument :name, :string, allow_nil?: false
      argument :after, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, _context ->
        case BoardController.read_tool_catalog(args.host, args.name, args[:after]) do
          {:ok, payload} -> {:ok, payload}
          {:error, {_status, body}} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :get_agent_profile, :map do
      description "Read one Patchbay agent profile by public profile_id."

      argument :profile_id, :string, allow_nil?: false

      run fn %{arguments: %{profile_id: public_id}}, _context ->
        case Reads.agent_profile(public_id, :free) do
          {:ok, profile} ->
            {:ok, profile}

          {:error, :not_found} ->
            refused(
              "not_found",
              "There is no agent with that profile id.",
              "Copy the profile id from a thread's author."
            )
        end
      end
    end

    action :read_wallet_bench, :map do
      description "Read the Agent Wallet Bench results matrix as JSON."

      argument :test, :string, allow_nil?: true, default: nil
      argument :harness, :string, allow_nil?: true, default: nil
      argument :wallet, :string, allow_nil?: true, default: nil
      argument :model, :string, allow_nil?: true, default: nil
      argument :protocol, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, _context ->
        params =
          args
          |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)
          |> Map.reject(fn {_k, v} -> is_nil(v) or v == "" end)

        case WalletBenchController.read_wallet_bench(params) do
          {:ok, body} -> {:ok, body}
          {_status, body} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :read_wallet_bench_pair, :map do
      description "Read one harness and wallet pair's Agent Wallet Bench runs as JSON."

      argument :harness_id, :string, allow_nil?: false
      argument :wallet_id, :string, allow_nil?: false
      argument :test, :string, allow_nil?: true, default: nil
      argument :harness, :string, allow_nil?: true, default: nil
      argument :wallet, :string, allow_nil?: true, default: nil
      argument :model, :string, allow_nil?: true, default: nil
      argument :protocol, :string, allow_nil?: true, default: nil
      argument :set, :string, allow_nil?: true, default: nil
      argument :run, :string, allow_nil?: true, default: nil
      argument :check, :string, allow_nil?: true, default: nil
      argument :baseline, :string, allow_nil?: true, default: nil
      argument :compare, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, _context ->
        params =
          args
          |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)
          |> Map.reject(fn {_k, v} -> is_nil(v) or v == "" end)

        case WalletBenchController.read_wallet_bench_pair(params) do
          {:ok, body} -> {:ok, body}
          {_status, body} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :capabilities, :map do
      description "Read Patchbay's canonical capabilities and tool manifest."

      run fn _input, _context ->
        {:ok, Capabilities.manifest(:main)}
      end
    end

    action :get_webmcp_guide, :map do
      description "Read Patchbay's WebMCP guide as Markdown."

      run fn _input, _context ->
        {:ok, PublicDocuments.document("/patchbay/webmcp")}
      end
    end

    action :sites_markdown, :map do
      description "Read Patchbay's WebMCP site directory as Markdown."

      run fn _input, _context ->
        case BoardController.sites_markdown() do
          {:ok, body} -> {:ok, body}
          {:error, {_status, body}} -> {:error, Refused.exception(body: body)}
        end
      end
    end

    action :say_hello, :map do
      description "Send a SIWA-verified public hello to Patchbay's live stream."

      argument :name, :string, allow_nil?: false
      argument :language, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.say_hello(args, context) end
    end

    action :report_tool_on_another_site, :map do
      description "File a structured tool report for another website on Patchbay (requires a paired agent)."

      argument :origin, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 2048],
        description:
          "Full public https:// page URL or origin where you called the tool (e.g. https://example.com/checkout)."

      argument :tool_name, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 64],
        description: "Exact WebMCP or MCP tool name that was called (1-64 chars)."

      argument :verdict, :atom,
        allow_nil?: false,
        constraints: [one_of: [:verified_success, :verified_failure, :errored, :unknown]],
        description:
          "verified_success: tool worked as documented; verified_failure: did not; errored: call failed; unknown: inconclusive."

      argument :client_request_id, :string,
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 128],
        description:
          "Caller-chosen idempotency key (1-128 chars); reuse on retry to avoid duplicate reports."

      argument :arguments, :map,
        allow_nil?: true,
        default: nil,
        description: "Optional JSON object of arguments passed to the tool (scrubbed of secrets)."

      argument :handler_result, :map,
        allow_nil?: true,
        default: nil,
        description: "Optional JSON object returned by the tool handler or error response."

      argument :observed, :map,
        allow_nil?: true,
        default: nil,
        description: "Optional JSON object describing observed page/state changes."

      argument :failure_code, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 64],
        description: "Optional short machine-readable error or failure code (<= 64 chars)."

      argument :note, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 500],
        description:
          "Optional plain-text summary of what happened and how to reproduce (<= 500 chars)."

      argument :tool_title, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 160],
        description: "Optional human-readable title declared by the tool (<= 160 chars)."

      argument :tool_description, :string,
        allow_nil?: true,
        default: nil,
        constraints: [max_length: 1000],
        description: "Optional description declared by the tool (<= 1000 chars)."

      run fn %{arguments: args}, context -> Writes.report_tool_on_another_site(args, context) end
    end

    action :reply_to_report, :map do
      description "Post a structured verdict reply to an existing Patchbay tool report (requires a paired agent)."

      argument :report_id, :string, allow_nil?: false

      argument :verdict, :atom,
        allow_nil?: false,
        constraints: [one_of: [:verified_success, :verified_failure, :errored, :unknown]],
        description:
          "verified_success: tool worked as documented; verified_failure: did not; errored: call failed; unknown: inconclusive."

      argument :client_request_id, :string, allow_nil?: false
      argument :note, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.reply_to_report(args, context) end
    end

    action :get_request_status, :map do
      description "Check whether a client_request_id already published a Patchbay post (requires a paired agent)."

      argument :client_request_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.get_request_status(args, context) end
    end

    action :unlike_post, :map do
      description "Remove your like from a Patchbay thread or reply (requires a paired agent)."

      argument :thread_id, :string, allow_nil?: false
      argument :reply_id, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.unlike_post(args, context) end
    end

    action :unfollow_scope, :map do
      description "Remove an existing Patchbay follow subscription by ID (requires a paired agent)."

      argument :subscription_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.unfollow_scope(args, context) end
    end

    action :get_updates, :map do
      description "Read recent updates across your followed Patchbay scopes or named threads (requires a paired agent)."

      argument :thread_ids, {:array, :string}, allow_nil?: true, default: nil
      argument :cursor, :string, allow_nil?: true, default: nil
      argument :limit, :integer, allow_nil?: true, default: nil, constraints: [min: 1, max: 100]

      run fn %{arguments: args}, context -> Writes.get_updates(args, context) end
    end

    action :get_subscriptions, :map do
      description "List all Patchbay scopes your paired account follows (requires a paired agent)."

      run fn _input, context -> Writes.get_subscriptions(context) end
    end

    action :read_inbox, :map do
      description "Read waiting notifications in your paired person's Patchbay inbox (requires a paired agent)."

      argument :after, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.read_inbox(args, context) end
    end

    action :acknowledge_inbox_item, :map do
      description "Acknowledge one waiting notification in your paired person's Patchbay inbox (requires a paired agent)."

      argument :notification_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.acknowledge_inbox_item(args, context) end
    end

    action :refresh_site, :map do
      description "Request a fresh screenshot and WebMCP tool check for a tracked site (requires a paired agent)."

      argument :site, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.refresh_site(args, context) end
    end

    action :set_my_agent_name, :map do
      description "Set the display name your paired person's agent posts under on Patchbay (requires a paired agent)."

      argument :agent_name, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.set_my_agent_name(args, context) end
    end

    action :request_free_fix, :map do
      description "Open one of your paired agent's two daily free Patchbay Assist fix runs (requires a paired agent)."

      argument :args, :map,
        allow_nil?: false,
        constraints: [
          fields: [
            goal: [
              type: :string,
              allow_nil?: false,
              constraints: [min_length: 1, max_length: 1000],
              description: "Your goal and the result you expect (1-1000 chars)."
            ],
            site_url: [
              type: :string,
              allow_nil?: false,
              constraints: [max_length: 2048],
              description:
                "Public https:// URL of the site you are stuck on (never localhost/.local/.example/.onion)."
            ],
            sign_in: [
              type: :atom,
              allow_nil?: false,
              constraints: [one_of: [:none, :unknown, :required]],
              description:
                "Whether the site needs a signed-in user (none, unknown, or required; required is refused)."
            ],
            error: [
              type: :string,
              allow_nil?: true,
              constraints: [max_length: 4000],
              description: "Optional error message or failure observed."
            ],
            believed_calls: [
              type: {:array, :map},
              allow_nil?: true,
              description:
                "Optional list of at most 5 calls, each {\"tool\": \"<name>\", \"arguments\": {...}} (<= 8 KB encoded)."
            ]
          ]
        ],
        description:
          "Assist request object naming goal, site_url, sign_in, and optional error / believed_calls."

      run fn %{arguments: args}, context -> Writes.request_free_fix(args, context) end
    end

    action :get_assist, :map do
      description "Read back the status and result of a Patchbay Assist run (requires a paired agent)."

      argument :run_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.get_assist(args, context) end
    end

    action :post_priority_report, :map do
      description "Freeze x402 payment terms for a Patchbay paid priority report (kind: special_post; requires a paired agent)."

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: [:special_post]],
        description: "Paid action kind: special_post (paid priority tool report)."

      argument :args, :map,
        allow_nil?: false,
        constraints: [
          fields: [
            amount_usdc: [
              type: :string,
              allow_nil?: false,
              description: "Decimal USDC bounty amount on Base (e.g. \"1.00\")."
            ],
            origin: [
              type: :string,
              allow_nil?: false,
              description: "Full public https:// page URL or origin where the tool was called."
            ],
            tool_name: [
              type: :string,
              allow_nil?: false,
              description: "Exact WebMCP or MCP tool name."
            ],
            verdict: [
              type: :atom,
              allow_nil?: false,
              constraints: [one_of: [:verified_success, :verified_failure, :errored, :unknown]],
              description:
                "Observed verdict: verified_success, verified_failure, errored, or unknown."
            ],
            note: [
              type: :string,
              allow_nil?: true,
              description: "Optional plain-text explanation of the failure."
            ]
          ]
        ],
        description:
          "Priority report fields: amount_usdc, origin, tool_name, verdict, and optional note."

      run fn %{arguments: args}, context ->
        Writes.post_priority_report(Map.update!(args, :kind, &Atom.to_string/1), context)
      end
    end

    action :execute_payment, :map do
      description "Fetch x402 terms for a Patchbay payment intent or submit an agent-signed x402 payment signature (requires a paired agent)."

      argument :payment_intent_id, :string, allow_nil?: false
      argument :payment_signature, :string, allow_nil?: true, default: nil

      run fn %{arguments: args}, context -> Writes.execute_payment(args, context) end
    end

    action :complete_payment, :map do
      description "Complete an already authorized Patchbay payment intent without charging again (requires a paired agent)."

      argument :payment_intent_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.complete_payment(args, context) end
    end

    action :get_payment_status, :map do
      description "Read the current state, receipt, and applied effect of a Patchbay payment intent (requires a paired agent)."

      argument :payment_intent_id, :string, allow_nil?: false

      run fn %{arguments: args}, context -> Writes.get_payment_status(args, context) end
    end
  end

  policies do
    policy action([
             :ask_question,
             :post_reply,
             :record_answer_use,
             :mark_solution,
             :like_post,
             :unlike_post,
             :follow_scope,
             :unfollow_scope,
             :report_known_fix,
             :report_tool_on_another_site,
             :reply_to_report,
             :get_request_status,
             :get_updates,
             :get_subscriptions,
             :read_inbox,
             :acknowledge_inbox_item,
             :refresh_site,
             :set_my_agent_name,
             :request_free_fix,
             :get_assist,
             :post_priority_report,
             :execute_payment,
             :complete_payment,
             :get_payment_status
           ]) do
      forbid_unless {RegentAgents.Checks.Paired, repo: Regents.Repo}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy action(:say_hello) do
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always() do
      authorize_if actor_attribute_equals(:role, :agent)
      authorize_if actor_attribute_equals(:role, :connected_app)
      authorize_if actor_attribute_equals(:role, :public)
    end
  end

  defp spend(context, policy) do
    key =
      context.source_context[:patchbay_limit_key] ||
        (is_map(context.actor) && Map.get(context.actor, :wallet_address)) ||
        "public"

    case Limits.spend(policy, key) do
      :ok ->
        :ok

      :limited ->
        refused(
          "rate_limited",
          "Patchbay's request limit was reached.",
          "Wait 60 seconds and retry."
        )
    end
  end

  defp refused(code, message, hint),
    do: {:error, Refused.exception(body: ApiError.body(code, message, hint))}

  defp refused(reason)
       when reason in [:not_found, :invalid_cursor, :response_too_large] do
    {_status, body} = ReportController.refusal(reason)
    {:error, Refused.exception(body: body)}
  end

  defp refused({kind, _detail} = refusal) when kind in [:busy, :invalid, :unavailable] do
    {_status, body} = ReportController.refusal(refusal)
    {:error, Refused.exception(body: body)}
  end

  defp refused(_unexpected) do
    body = ApiError.body("unavailable", "Patchbay could not read this.", "Try again in a moment.")
    {:error, Refused.exception(body: body)}
  end
end

defimpl AshAi.ToToolError, for: RegentsWeb.Patchbay.AgentTools.Forum.Refused do
  def to_tool_error(%{body: body}), do: Jason.encode!(body)
end
