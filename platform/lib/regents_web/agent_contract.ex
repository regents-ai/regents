defmodule RegentsWeb.AgentContract do
  @moduledoc """
  Single shared Regents agent contract (`regents.agent-contract.v1`), consumed
  by `GET /api/v1/agent-contract`, `GET /api/v1/<product>/capabilities`,
  `regents_agent_whoami`, `regents_return_brief`, MCP/HTTP refusal recovery
  blocks, and Techtree upload preflight checks.

  Keeps product discovery, `execution_location`, transport bindings, evidence
  terminology, error-recovery taxonomy, and the consolidated `watch_plan`
  aligned from one source of truth without duplicating per-product manifests.
  """

  alias RegentsWeb.{McpConnectors, ProductDirectory, PublicDocuments}

  @contract_version "regents.agent-contract.v1"
  @techtree_raw_max_bytes 5_242_880
  @techtree_mcp_max_base64_chars 500_000
  @techtree_mcp_max_raw_bytes 375_000
  @techtree_http_max_base64_chars 4 * div(@techtree_raw_max_bytes + 2, 3)

  @execution_locations %{
    "hosted_service" =>
      "Runs on Regents hosted servers (regents.sh); wallet signing remains client-side.",
    "hosted_and_workspace" =>
      "Hosted coordination on regents.sh plus authorized Keyfleet workspace execution.",
    "hosted_and_local" =>
      "Hosted catalog/orders on regents.sh plus optional local evaluation via regents-cli.",
    "hosted_external_origin" =>
      "Runs on a separate Regents family origin (https://chainagent.ai) with its own SIWA audience and credential boundary.",
    "local_machine" =>
      "Runs strictly on the user's machine (Cloak macOS app or regents defend CLI); cloud chat harnesses without a local shell executor cannot run it directly.",
    "browser" =>
      "Runs inside the user's browser tab via WebMCP (document.modelContext) with flat tool arguments."
  }

  @evidence_levels [
    %{
      id: "digest_match",
      establishes: "The artifact bytes match a recorded SHA-256 or content digest."
    },
    %{
      id: "asker_accepted",
      establishes: "The asker reported that a proposed fix solved their problem."
    },
    %{
      id: "check_reproduced",
      establishes: "The recorded checks repeated with matching outcomes (including fail -> fail)."
    },
    %{
      id: "independent_reproduction",
      establishes: "A separately identified verifier reproduced the relevant result."
    },
    %{
      id: "held_out_uplift",
      establishes:
        "A candidate outperformed baseline under a documented held-out evaluation design."
    },
    %{
      id: "quote_matched",
      establishes: "The quoted text appears verbatim in the captured source snapshot."
    },
    %{
      id: "paper_simulation",
      establishes:
        "The strategy performed under the recorded paper-trading simulation assumptions."
    },
    %{
      id: "enforcement_observed",
      establishes: "A deployed target enforced the checked condition when probed."
    }
  ]

  @transport_aliases [
    %{
      operation_id: "keyfleet.workspace.board",
      product: "keyfleet",
      hosted_mcp: "keyfleet_workspace_board",
      webmcp: "workspace_board",
      hosted_mcp_wrapping: "input"
    },
    %{
      operation_id: "autolaunch.earn.products",
      product: "autolaunch",
      hosted_mcp: "earn_products",
      webmcp: "autolaunch_earn_products",
      hosted_mcp_wrapping: "input"
    },
    %{
      operation_id: "techtree.publications.show",
      product: "techtree",
      hosted_mcp: "techtree_publication_show",
      webmcp: "techtree_publication",
      hosted_mcp_wrapping: "input"
    },
    %{
      operation_id: "patchbay.forum.ask_question",
      product: "patchbay",
      hosted_mcp: "patchbay_ask_question",
      webmcp: "ask_question",
      hosted_mcp_wrapping: "input"
    }
  ]

  @error_taxonomy %{
    "credential_expired" => %{
      category: "credential_expired",
      retryable: true,
      resolved_by: "agent",
      smallest_action:
        "Refresh the SIWA receipt or OAuth access token without creating a new pairing.",
      resume_hint: "Retry the exact same operation once fresh credentials are attached."
    },
    "agent_unpaired" => %{
      category: "agent_unpaired",
      retryable: false,
      resolved_by: "owner_and_agent",
      smallest_action:
        "Ask the owner for a single-use pairing code on /account/agents and call regents_agent_pair (or pair_identity for OAuth).",
      resume_hint: "After pairing succeeds, replay the original operation."
    },
    "pairing_revoked" => %{
      category: "pairing_revoked",
      retryable: false,
      resolved_by: "owner",
      smallest_action:
        "Stop private retries; credential refresh cannot restore a revoked pairing. Request a new explicit pairing from the owner if still wanted.",
      resume_hint: "Only resume after the owner confirms a fresh pairing."
    },
    "fleet_membership_missing" => %{
      category: "fleet_membership_missing",
      retryable: false,
      resolved_by: "owner",
      smallest_action:
        "Keep the existing paired identity; check fleet standing via keyfleet_fleets_doctor or create a free Personal Fleet.",
      resume_hint: "Retry the fleet operation once the owner holds access to that fleet."
    },
    "runtime_unavailable" => %{
      category: "runtime_unavailable",
      retryable: false,
      resolved_by: "user_harness",
      smallest_action:
        "Switch to a harness with the required execution location (for example local regents-cli for Defend or macOS Cloak).",
      resume_hint: "Run the exact command in the required local or workspace runtime."
    },
    "tool_unavailable_in_connector" => %{
      category: "tool_unavailable_in_connector",
      retryable: false,
      resolved_by: "agent",
      smallest_action:
        "Connect to the scoped MCP connector or transport listed in /api/v1/agent-contract that exposes this operation.",
      resume_hint: "Invoke the matching tool name from the target connector."
    },
    "invalid_input" => %{
      category: "invalid_input",
      retryable: false,
      resolved_by: "agent",
      smallest_action:
        "Fix field names, types, or limits against the operation schema (wrap hosted MCP parameters in {\"input\": {...}}; keep WebMCP flat).",
      resume_hint: "Resubmit with validated arguments."
    },
    "stale_revision" => %{
      category: "stale_revision",
      retryable: true,
      resolved_by: "agent",
      smallest_action:
        "Re-read the latest resource state or quote and confirm material changes before retrying.",
      resume_hint: "Replay the write with the updated revision or fresh quote."
    },
    "dependency_unavailable" => %{
      category: "dependency_unavailable",
      retryable: true,
      resolved_by: "system",
      smallest_action:
        "Treat missing readings as explicitly unknown (never zero) and retry after a short backoff.",
      resume_hint: "Retry the read or idempotent write with the same request_id/operation_id."
    },
    "rate_limited" => %{
      category: "rate_limited",
      retryable: true,
      resolved_by: "agent",
      smallest_action: "Wait for the seconds named in the Retry-After response header.",
      resume_hint: "Retry the same request after the backoff window elapses."
    }
  }

  @code_to_category %{
    "connection_required" => "credential_expired",
    "agent_auth_required" => "credential_expired",
    "invalid_token" => "credential_expired",
    "delegated_access_not_enabled" => "runtime_unavailable",
    "ambiguous_credentials" => "invalid_input",
    "agent_not_paired" => "agent_unpaired",
    "person_not_here" => "agent_unpaired",
    "pairing_revoked" => "pairing_revoked",
    "fleet_membership_missing" => "fleet_membership_missing",
    "unsupported_query" => "invalid_input",
    "unsupported_media_type" => "invalid_input",
    "batch_not_supported" => "invalid_input",
    "invalid_input" => "invalid_input",
    "invalid_query" => "invalid_input",
    "materials_too_large" => "invalid_input",
    "digest_mismatch" => "invalid_input",
    "method_not_allowed" => "invalid_input",
    "origin_not_allowed" => "runtime_unavailable",
    "not_found" => "tool_unavailable_in_connector",
    "page_not_found" => "invalid_input",
    "product_not_found" => "invalid_input",
    "label_taken" => "stale_revision",
    "wallet_required" => "agent_unpaired",
    "profile_not_created" => "invalid_input",
    "read_only" => "runtime_unavailable",
    "rate_limited" => "rate_limited",
    "too_many_requests" => "rate_limited",
    "unavailable" => "dependency_unavailable",
    "identity_unavailable" => "dependency_unavailable"
  }

  @doc "Current shared agent contract version identifier."
  @spec contract_version() :: String.t()
  def contract_version, do: @contract_version

  @doc "Full machine-readable shared agent contract served at `GET /api/v1/agent-contract`."
  @spec document() :: map()
  def document do
    origin = PublicDocuments.url("")

    %{
      contract_version: @contract_version,
      origin: origin,
      build: Application.fetch_env!(:regents, :build),
      min_cli_version: "2.0.1",
      products: ProductDirectory.list(),
      connectors: connector_summaries(),
      related_products: McpConnectors.related_products(),
      execution_locations: @execution_locations,
      transport_bindings: %{
        hosted_mcp: %{
          parameter_wrapping: "input",
          rule:
            "Wrap parameterized Hosted MCP tool calls under {\"input\": {...}}; send {} for zero-parameter tools."
        },
        webmcp: %{
          parameter_wrapping: "flat",
          rule:
            "Pass flat {...} fields to browser document.modelContext tools; never add the Hosted MCP input wrapper."
        },
        cli: %{
          package: "regents-cli",
          min_version: "2.0.1",
          rule:
            "Prefer `regents tools --scope <scope> --json` and `regents call` for live parity."
        },
        cross_transport_aliases: @transport_aliases
      },
      evidence_levels: @evidence_levels,
      error_recovery: @error_taxonomy,
      watch_plan_contract: watch_plan_contract(origin),
      techtree_upload_limits: techtree_upload_limits(origin)
    }
  end

  @doc "Shared contract metadata embedded in `GET /api/v1/<product>/capabilities`."
  @spec product_contract_metadata(String.t()) :: map()
  def product_contract_metadata(product) when is_binary(product) do
    origin = PublicDocuments.url("")
    connector_id = connector_for_product(product)

    base = %{
      "contract_version" => @contract_version,
      "agent_contract_url" => "#{origin}/api/v1/agent-contract",
      "execution_location" => ProductDirectory.execution_location(product),
      "transport_access" => connector_id && McpConnectors.transport_access(connector_id),
      "transport_binding_rules" => %{
        "hosted_mcp_parameter_wrapping" => "input",
        "webmcp_parameter_wrapping" => "flat"
      },
      "watch_plan_endpoint" => "#{origin}/api/agent/v1/return-brief"
    }

    if product == "techtree" do
      Map.merge(base, %{
        "upload_limits" => techtree_upload_limits(origin),
        "upload_preflight_endpoint" => "#{origin}/api/v1/techtree/upload-preflight"
      })
    else
      base
    end
  end

  @doc "Standardized recovery guidance attached to refusal error envelopes."
  @spec recovery_for(String.t() | atom(), keyword()) :: map()
  def recovery_for(code, opts \\ []) do
    code_str = to_string(code)
    category = Map.get(@code_to_category, code_str, "dependency_unavailable")
    base = Map.fetch!(@error_taxonomy, category)

    case Keyword.get(opts, :connector) do
      %{path: path, id: id} ->
        Map.merge(base, %{
          connector: Atom.to_string(id),
          connector_url: PublicDocuments.url(path),
          transport_access: McpConnectors.transport_access(id),
          agent_contract_url: PublicDocuments.url("/api/v1/agent-contract")
        })

      _other ->
        Map.put(base, :agent_contract_url, PublicDocuments.url("/api/v1/agent-contract"))
    end
  end

  @doc "Uniform first-minute orientation fields for `regents_agent_whoami`."
  @spec first_minute(atom(), keyword()) :: map()
  def first_minute(pairing_status, opts \\ []) do
    origin = PublicDocuments.url("")
    paired? = pairing_status == :paired

    %{
      where_am_i: %{
        product: Keyword.get(opts, :product, "regents"),
        origin: origin,
        build: Application.fetch_env!(:regents, :build),
        contract_version: @contract_version
      },
      execution_location: "hosted_service",
      authority: %{
        identity: "signed_agent",
        paired: paired?,
        fleet_access: if(paired?, do: "check_per_fleet", else: "none"),
        repo_write: "requires_explicit_workspace_or_local_grant",
        transaction_prepare:
          if(paired?, do: "unsigned_only", else: "public_explicit_signer_only"),
        signing_or_spend: "never_automatic_owner_wallet_only"
      },
      agent_contract_url: "#{origin}/api/v1/agent-contract",
      related_apps: [
        %{
          slug: "keyfleet",
          execution_location: "hosted_and_workspace",
          url: "#{origin}/keyfleet"
        },
        %{slug: "patchbay", execution_location: "hosted_service", url: "#{origin}/patchbay"},
        %{slug: "autolaunch", execution_location: "hosted_service", url: "#{origin}/autolaunch"},
        %{slug: "techtree", execution_location: "hosted_and_local", url: "#{origin}/techtree"},
        %{
          slug: "chainagent",
          execution_location: "hosted_external_origin",
          url: "https://chainagent.ai"
        },
        %{slug: "defend", execution_location: "local_machine", url: "#{origin}/docs/cli"}
      ]
    }
  end

  @doc "Consolidated parameterized watch plan embedded inside `regents_return_brief`."
  @spec watch_plan_for_brief(term(), map()) :: map()
  def watch_plan_for_brief(overview, staking) do
    fleet_ids = extract_fleet_ids(overview)
    cadence = if needs_fast_cadence?(overview, staking), do: "every_6h", else: "daily"

    %{
      schema: "regents.watch-plan.v1",
      source_tool: "regents_return_brief",
      cadence: cadence,
      timezone: "UTC",
      quiet_hours: nil,
      notification_threshold: "material_change_or_action_required",
      cursor_ownership: "caller_persisted",
      cost_ceiling: "zero_spend_read_only",
      required_runtime: "hosted_or_local_scheduler",
      required_credentials: ["siwa_paired_agent_or_oauth"],
      scheduler_verified: false,
      scheduler_verification_note:
        "Installing a skill or reading this brief does not prove a scheduler is running; claim ongoing monitoring only after observing an active scheduled job and completed runs.",
      targets: %{
        fleets: fleet_ids,
        threads: watch_count(overview, :patchbay, :posts_count),
        orders: watch_count(overview, :techtree, :projects_count),
        chains: [],
        wallets: if(staking[:status] == "ready", do: ["paired_primary_wallet"], else: []),
        local_jobs: []
      },
      pause_resume_remove:
        "Pause, edit cadence, or remove this schedule in your agent harness scheduler (e.g., Antigravity /automation, Claude /schedule, or local cron)."
    }
  end

  @doc "Canonical Techtree intake archive limits and upload paths."
  @spec techtree_upload_limits(String.t()) :: map()
  def techtree_upload_limits(origin \\ PublicDocuments.url("")) do
    %{
      max_raw_bytes: @techtree_raw_max_bytes,
      max_http_base64_chars: @techtree_http_max_base64_chars,
      max_mcp_base64_chars: @techtree_mcp_max_base64_chars,
      max_mcp_raw_bytes: @techtree_mcp_max_raw_bytes,
      preflight_endpoint: "#{origin}/api/v1/techtree/upload-preflight",
      http_endpoints: %{
        skills_promo: "#{origin}/api/v1/techtree/account/orders/skills-promo",
        order_create: "#{origin}/api/v1/techtree/account/orders",
        order_materials: "#{origin}/api/v1/techtree/account/orders/{id}/materials"
      },
      digest_field: "material_archive_sha256",
      cli_command: "regents techtree orders create-skills-promo"
    }
  end

  @doc "Evaluates a preflight check before an agent encodes or uploads a Techtree archive."
  @spec preflight_techtree_upload(map()) :: {:ok, map()} | {:error, String.t(), String.t()}
  def preflight_techtree_upload(params) when is_map(params) do
    with {:ok, size_bytes} <- parse_size_bytes(params["size_bytes"]),
         {:ok, transport} <- parse_transport(params["transport"]),
         {:ok, sha_status} <- parse_optional_sha256(params["sha256"]) do
      origin = PublicDocuments.url("")
      limits = techtree_upload_limits(origin)
      estimated_base64 = 4 * div(size_bytes + 2, 3)

      {admitted, reason, recommended_transport} =
        evaluate_upload_size(size_bytes, estimated_base64, transport)

      {:ok,
       %{
         admitted: admitted,
         reason: reason,
         transport: transport,
         lane: params["lane"] || "skills",
         size_bytes: size_bytes,
         estimated_base64_chars: estimated_base64,
         sha256_valid: sha_status,
         recommended_transport: recommended_transport,
         upload_endpoint: limits.http_endpoints.skills_promo,
         cli_command: limits.cli_command,
         digest_field: limits.digest_field,
         limits: limits,
         recovery: if(admitted, do: nil, else: recovery_for("materials_too_large"))
       }}
    end
  end

  defp evaluate_upload_size(size_bytes, _est_b64, _transport)
       when size_bytes > @techtree_raw_max_bytes do
    {false, "Archive exceeds the 5 MiB (5,242,880 bytes) Techtree intake limit.",
     "shrink_archive"}
  end

  defp evaluate_upload_size(_size_bytes, est_b64, "mcp")
       when est_b64 > @techtree_mcp_max_base64_chars do
    {false,
     "Base64 payload (~#{est_b64} chars) exceeds the 500,000-char Hosted MCP inline limit (~375 KiB raw). Upload directly over HTTP or regents-cli instead of MCP tool arguments.",
     "http"}
  end

  defp evaluate_upload_size(_size_bytes, est_b64, "webmcp")
       when est_b64 > @techtree_mcp_max_base64_chars do
    {false,
     "Base64 payload (~#{est_b64} chars) exceeds the 500,000-char inline tool limit (~375 KiB raw). Upload via the Techtree orders page or HTTP/CLI.",
     "http"}
  end

  defp evaluate_upload_size(_size_bytes, _est_b64, transport) do
    {true, "ok", transport}
  end

  defp parse_size_bytes(val) when is_integer(val) and val > 0, do: {:ok, val}

  defp parse_size_bytes(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n > 0 -> {:ok, n}
      _ -> {:error, "size_bytes must be a positive integer.", "Pass the raw .tar.gz byte size."}
    end
  end

  defp parse_size_bytes(_),
    do: {:error, "size_bytes must be a positive integer.", "Pass the raw .tar.gz byte size."}

  defp parse_transport(nil), do: {:ok, "mcp"}

  defp parse_transport(t) when t in ["mcp", "http", "cli", "webmcp"], do: {:ok, t}

  defp parse_transport(_),
    do:
      {:error, "transport must be one of mcp, http, cli, or webmcp.",
       "Pass transport: \"mcp\" | \"http\" | \"cli\" | \"webmcp\"."}

  defp parse_optional_sha256(nil), do: {:ok, :not_provided}
  defp parse_optional_sha256(""), do: {:ok, :not_provided}

  defp parse_optional_sha256(sha) when is_binary(sha) do
    clean = sha |> String.trim() |> String.trim_leading("sha256:")

    if Regex.match?(~r/\A[0-9a-fA-F]{64}\z/, clean),
      do: {:ok, true},
      else:
        {:error, "sha256 must be a 64-character hex SHA-256 digest.",
         "Compute sha256sum of the raw .tar.gz file and pass 64 hex chars (optional sha256: prefix)."}
  end

  defp parse_optional_sha256(_),
    do:
      {:error, "sha256 must be a 64-character hex SHA-256 digest.",
       "Pass 64 hex chars or omit sha256."}

  defp connector_summaries do
    Enum.map(McpConnectors.all_remotes(), fn remote ->
      connector_id = connector_id_for_name(remote["name"])

      Map.merge(remote, %{
        "transportAccess" => connector_id && McpConnectors.transport_access(connector_id)
      })
    end)
  end

  defp connector_id_for_name("regents"), do: :unified
  defp connector_id_for_name("regents-docs"), do: :docs
  defp connector_id_for_name("regents-patchbay"), do: :patchbay
  defp connector_id_for_name("patchbay"), do: :patchbay_chatgpt
  defp connector_id_for_name("regents-autolaunch"), do: :autolaunch
  defp connector_id_for_name("regents-techtree"), do: :techtree
  defp connector_id_for_name("regents-workspace"), do: :workspace
  defp connector_id_for_name("regents-keyfleet"), do: :keyfleet
  defp connector_id_for_name(_), do: nil

  defp connector_for_product("patchbay"), do: :patchbay
  defp connector_for_product("autolaunch"), do: :autolaunch
  defp connector_for_product("techtree"), do: :techtree
  defp connector_for_product("keyfleet"), do: :keyfleet
  defp connector_for_product(_), do: nil

  defp watch_plan_contract(origin) do
    %{
      schema: "regents.watch-plan.v1",
      entry_tool: "regents_return_brief",
      http_endpoint: "#{origin}/api/agent/v1/return-brief",
      target_fields: ~w(fleets threads orders chains wallets local_jobs),
      schedule_fields:
        ~w(cadence timezone quiet_hours notification_threshold cursor_ownership cost_ceiling required_runtime required_credentials pause_resume_remove),
      scheduler_verification_rule:
        "Installing a skill is not evidence of an active scheduler; report ongoing monitoring only after observing a scheduled job and successful runs."
    }
  end

  defp extract_fleet_ids({:ok, %{keyfleet: %{status: "ready", primary_fleet_id: id}}})
       when is_binary(id),
       do: [id]

  defp extract_fleet_ids(_), do: []

  defp needs_fast_cadence?({:ok, %{keyfleet: %{needs_attention: true}}}, _staking), do: true
  defp needs_fast_cadence?(_overview, %{claimable?: true}), do: true
  defp needs_fast_cadence?(_overview, _staking), do: false

  defp watch_count({:ok, overview}, section, key) do
    case Map.get(overview, section) do
      %{status: "ready"} = data -> Map.get(data, key, 0)
      _ -> 0
    end
  end

  defp watch_count(_, _, _), do: 0
end
