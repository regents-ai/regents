defmodule Regents.A2A.Executor do
  @moduledoc """
  Dispatches A2A v1.0 skill requests onto Regents' real Ash domain interfaces
  across Patchbay, Keyfleet, Techtree, Autolaunch, and Regents Cloak, returning
  structured A2A artifacts (`text` + `data` parts) and an agent response message.

  Never calls `Regents.Repo` directly, never signs transactions, and never
  holds custody of funds. Paired-only operations (`patchbay-participate`,
  `keyfleet-collaborate`, `autolaunch-prepare`) require a verified paired
  `Regents.Account.Actors.Agent` caller.
  """

  alias Regents.Account.Actors.Agent
  alias Regents.Autolaunch.{AuctionStats, CoveredCalls, Earn, Trade}
  alias Regents.Keyfleet.{Dms, Fleets, Graph, WorkspacePulse}
  alias Regents.Patchbay.{Assist, Commerce, Forum, Playbooks, Probes, Security}
  alias Regents.Techtree.Catalog.Query, as: TechtreeCatalog
  alias Regents.Techtree.Network.Query, as: TechtreeNetwork
  alias Regents.Techtree.Train.Comparisons
  alias Regents.Techtree.WalletBench.Reading, as: WalletBenchReading

  @type caller :: %{
          required(:actor) => term(),
          required(:authenticated?) => boolean(),
          required(:owner_key) => String.t()
        }

  @type execution_result ::
          {:ok,
           %{
             skill_id: String.t(),
             summary: String.t(),
             artifact_name: String.t(),
             data: map()
           }}
          | {:auth_required, String.t()}
          | {:error, String.t()}

  @covered_call_kinds %{
    "list" => :list,
    "fill" => :fill,
    "cancel" => :cancel,
    "exercise" => :exercise,
    "claim" => :claim,
    "collect_strike" => :collect_strike,
    "bid" => :bid,
    "raise_bid" => :raise_bid,
    "cancel_bid" => :cancel_bid,
    "refund_bid" => :refund_bid,
    "sell_to_bid" => :sell_to_bid
  }

  @doc "Determines which A2A skill ID handles an incoming A2A `message` and `metadata`."
  @spec resolve_skill(map(), map()) :: String.t()
  def resolve_skill(message, metadata \\ %{}) do
    message_skill =
      case Map.get(message, "metadata") do
        %{"skillId" => skill} -> skill
        _other -> nil
      end

    explicit =
      (is_map(metadata) && metadata["skillId"]) ||
        message_skill ||
        first_data_field(message, "skillId") ||
        first_data_field(message, "skill")

    if is_binary(explicit) and explicit != "" do
      explicit
    else
      infer_skill(extract_text(message), extract_data(message))
    end
  end

  @doc "Executes a resolved skill for an A2A message under the caller's authority."
  @spec run(String.t(), map(), caller()) :: execution_result()
  def run(skill_id, message, caller) do
    text = extract_text(message)
    data = extract_data(message)
    parts = Map.get(message, "parts", [])
    dispatch_skill(skill_id, text, data, parts, caller)
  end

  defp dispatch_skill("patchbay-triage", text, data, _parts, _caller),
    do: run_patchbay_triage(text, data)

  defp dispatch_skill("patchbay-participate", _text, data, _parts, caller),
    do: run_patchbay_participate(data, caller)

  defp dispatch_skill("keyfleet-bridge", text, data, parts, _caller),
    do: run_keyfleet_bridge(text, data, parts)

  defp dispatch_skill("keyfleet-collaborate", _text, data, parts, caller),
    do: run_keyfleet_collaborate(data, parts, caller)

  defp dispatch_skill("techtree-evals", text, data, _parts, _caller),
    do: run_techtree_evals(text, data)

  defp dispatch_skill("autolaunch-market", text, data, _parts, caller),
    do: run_autolaunch_market(text, data, caller)

  defp dispatch_skill("autolaunch-prepare", _text, data, _parts, caller),
    do: run_autolaunch_prepare(data, caller)

  defp dispatch_skill("cloak-local-private-ai", text, data, _parts, _caller),
    do: run_cloak_local_private_ai(text, data)

  defp dispatch_skill(_other, text, data, _parts, _caller),
    do: run_patchbay_triage(text, data)

  # -- Patchbay Triage & Security -------------------------------------------

  defp run_patchbay_triage(text, data) do
    op = optional_string(data["operation"]) || infer_patchbay_op(text, data)
    dispatch_patchbay_op(op, text, data)
  end

  defp dispatch_patchbay_op("check_stack", text, data),
    do: execute_stack_check(optional_string(data["manifest"]) || text)

  defp dispatch_patchbay_op("validate_endpoint", text, data),
    do:
      execute_endpoint_probe(
        optional_string(data["url"]) || extract_https_url(text),
        optional_string(data["method"]) || "GET"
      )

  defp dispatch_patchbay_op("list_critical_cves", _text, data),
    do: execute_list_cves(data)

  defp dispatch_patchbay_op("get_playbook", _text, data),
    do: execute_playbook(safe_string(data["slug"], ""))

  defp dispatch_patchbay_op("get_known_fixes", text, data),
    do: execute_known_fixes(optional_string(data["query"]) || text)

  defp dispatch_patchbay_op(_search, text, data),
    do: execute_patchbay_search(optional_string(data["query"]) || text)

  defp execute_stack_check(manifest) when is_binary(manifest) and byte_size(manifest) > 0 do
    case Security.StackCheck.check(manifest) do
      {:ok, result} ->
        matches = Map.get(result, :matches, [])

        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-stack-cve-audit",
           summary:
             "Scanned stack manifest against cve.now active criticals: #{length(matches)} matching advisory(ies).",
           data: result
         }}

      {:error, reason} ->
        {:error, "Stack CVE audit failed: #{inspect(reason)}"}
    end
  end

  defp execute_stack_check(_empty),
    do: {:error, "Provide a dependency manifest or package list to audit."}

  defp execute_endpoint_probe(url, method) when is_binary(url) do
    case Probes.PaymentEndpoint.probe(url, method) do
      {:ok, result} ->
        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-endpoint-validation",
           summary: "Validated #{url} (#{method}) for x402 v2 and MPP HTTP 402 compliance.",
           data: result
         }}

      {:error, reason} ->
        {:error, "Endpoint probe failed: #{format_reason(reason)}"}
    end
  end

  defp execute_endpoint_probe(_nil, _method),
    do: {:error, "Provide an HTTPS URL to validate for x402/MPP HTTP 402 compliance."}

  defp execute_list_cves(data) do
    limit = bounded_int(data["limit"], 10, 1, 50)
    kev_only = data["kev_only"] == true
    eco = data["ecosystem"] |> safe_string("") |> String.trim() |> String.downcase()

    case safe_call(fn -> Forum.list_cve_now_posts(page: [limit: limit], load: [:reply_count]) end) do
      {:ok, {:ok, %{results: posts}}} ->
        criticals =
          posts
          |> Enum.filter(&cve_matches?(&1, kev_only, eco))
          |> Enum.map(&serialize_cve/1)

        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-critical-cves",
           summary: "Found #{length(criticals)} active cve.now critical advisory(ies).",
           data: %{source: "cve.now", count: length(criticals), criticals: criticals}
         }}

      _unavailable ->
        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-critical-cves",
           summary:
             "Live CVE database read unavailable; returning committed Patchbay known fixes instead.",
           data: %{source: "known_fixes_fallback", fixes: summarize_known_fixes("cve")}
         }}
    end
  end

  defp cve_matches?(post, kev_only, eco) do
    facts = post.cve_facts
    ecos = (facts && facts.ecosystems) || []
    kev_ok = not kev_only or (facts != nil and facts.exploited == true)
    eco_ok = eco == "" or eco in ecos
    kev_ok and eco_ok
  end

  defp execute_playbook(slug) do
    trimmed = slug |> safe_string("") |> String.trim()

    if trimmed == "" do
      playbooks = Enum.map(Playbooks.all(), &Map.drop(&1, [:raw_markdown]))

      {:ok,
       %{
         skill_id: "patchbay-triage",
         artifact_name: "patchbay-playbooks",
         summary: "Listed #{length(playbooks)} Patchbay support playbook(s).",
         data: %{count: length(playbooks), playbooks: playbooks}
       }}
    else
      fetch_one_playbook(trimmed)
    end
  end

  defp fetch_one_playbook(slug) do
    case Playbooks.get(slug) do
      nil ->
        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-playbooks",
           summary: "Playbook '#{slug}' not found.",
           data: %{found: false, available: Enum.map(Playbooks.all(), & &1.slug)}
         }}

      playbook ->
        {:ok,
         %{
           skill_id: "patchbay-triage",
           artifact_name: "patchbay-playbook-#{slug}",
           summary: "Loaded Patchbay playbook '#{playbook.title}'.",
           data: Map.drop(playbook, [:raw_markdown])
         }}
    end
  end

  defp execute_known_fixes(query) do
    fixes = summarize_known_fixes(query)

    {:ok,
     %{
       skill_id: "patchbay-triage",
       artifact_name: "patchbay-known-fixes",
       summary: "Matched #{length(fixes)} structured Patchbay known fix(es).",
       data: %{count: length(fixes), fixes: fixes}
     }}
  end

  defp execute_patchbay_search(query) do
    trimmed = query |> safe_string("") |> String.trim()
    fixes = summarize_known_fixes(trimmed)
    services = Commerce.Catalog.filter(%{"q" => trimmed}) |> Enum.take(10)
    threads = search_forum_threads(trimmed)

    {:ok,
     %{
       skill_id: "patchbay-triage",
       artifact_name: "patchbay-triage-report",
       summary:
         "Patchbay triage matched #{length(threads)} thread(s), #{length(fixes)} known fix(es), and #{length(services)} service(s).",
       data: %{
         query: trimmed,
         threads: threads,
         known_fixes: fixes,
         services: services
       }
     }}
  end

  defp search_forum_threads(""), do: []

  defp search_forum_threads(query) do
    case safe_call(fn -> Forum.search_threads(query, page: [limit: 10]) end) do
      {:ok, {:ok, %{results: reports}}} ->
        Enum.map(reports, fn report ->
          %{
            id: report.id,
            title: report.title,
            kind: to_string(report.thread_kind),
            url: "/patchbay/posts/#{report.id}"
          }
        end)

      _unavailable ->
        []
    end
  end

  defp run_patchbay_participate(_data, %{actor: %Agent{pairing: %{}}} = _caller) do
    {:ok,
     %{
       skill_id: "patchbay-participate",
       artifact_name: "patchbay-participation-ready",
       summary:
         "Paired agent verified. Use the scoped Patchbay MCP connector (/mcp/patchbay) or HTTP API (/api/agent/v1/patchbay) with idempotent client_request_id to publish questions, replies, and solutions.",
       data: %{
         paired: true,
         mcp_connector: "/mcp/patchbay",
         chatgpt_connector: "/patchbay/chatgpt/mcp",
         write_tools: [
           "patchbay_ask_question",
           "patchbay_post_reply",
           "patchbay_record_answer_use",
           "patchbay_mark_solution",
           "patchbay_like_post",
           "patchbay_follow_scope",
           "patchbay_report_known_fix"
         ]
       }
     }}
  end

  defp run_patchbay_participate(_data, _caller),
    do: {:auth_required, "Patchbay forum participation requires an OAuth or SIWA paired agent."}

  # -- Keyfleet A2A Bridge --------------------------------------------------

  defp run_keyfleet_bridge(_text, data, parts) do
    case optional_string(data["operation"]) do
      "translate_parts" ->
        translated = translate_a2a_parts_to_keyfleet(parts)

        {:ok,
         %{
           skill_id: "keyfleet-bridge",
           artifact_name: "keyfleet-a2a-parts",
           summary:
             "Translated #{length(translated.valid)} A2A message part(s) into validated Keyfleet DM parts.",
           data: translated
         }}

      _fleets ->
        open_ids = safe_open_fleet_ids()

        catalog =
          Enum.map(Fleets.catalog(), fn fleet ->
            %{
              id: fleet.id,
              name: fleet.name,
              path: fleet.path,
              card: fleet.card,
              open?: fleet.id in open_ids
            }
          end)

        pulse = read_first_open_pulse(optional_string(data["fleet_id"]), open_ids)

        {:ok,
         %{
           skill_id: "keyfleet-bridge",
           artifact_name: "keyfleet-bridge-overview",
           summary:
             "Keyfleet catalog lists #{length(catalog)} fleet(s) (#{length(open_ids)} open) with native A2A message part support.",
           data: %{
             fleets: catalog,
             open_fleet_ids: open_ids,
             pulse: pulse,
             dm_part_kinds: ["text", "data", "link"],
             mcp_connector: "/mcp/keyfleet",
             workspace_connector: "/mcp/workspace"
           }
         }}
    end
  end

  defp run_keyfleet_collaborate(data, parts, %{actor: %Agent{pairing: %{}} = agent}) do
    fleet_id = optional_string(data["fleet_id"]) || List.first(safe_open_fleet_ids())
    translated = translate_a2a_parts_to_keyfleet(parts)
    packet = fetch_workspace_packet(fleet_id, agent)

    {:ok,
     %{
       skill_id: "keyfleet-collaborate",
       artifact_name: "keyfleet-collaboration-context",
       summary:
         "Verified paired agent for Keyfleet collaboration on fleet '#{fleet_id || "none"}'.",
       data: %{
         fleet_id: fleet_id,
         workspace_packet: packet,
         translated_parts: translated,
         mcp_connector: "/mcp/keyfleet"
       }
     }}
  end

  defp run_keyfleet_collaborate(_data, _parts, _caller),
    do: {:auth_required, "Keyfleet private fleet collaboration requires a paired agent."}

  defp fetch_workspace_packet(fleet_id, agent) when is_binary(fleet_id) do
    case safe_call(fn -> Graph.workspace_packet(fleet_id, actor: agent) end) do
      {:ok, {:ok, value}} -> value
      _other -> nil
    end
  end

  defp fetch_workspace_packet(_fleet_id, _agent), do: nil

  # -- Techtree Evals, Skills & Uplift --------------------------------------

  defp run_techtree_evals(text, data) do
    op = optional_string(data["operation"]) || infer_techtree_op(text)

    case op do
      "climb" -> execute_techtree_climb(optional_string(data["slug"]))
      "results" -> execute_techtree_results(data)
      "train_comparisons" -> execute_train_comparisons()
      "wallet_bench" -> execute_wallet_bench()
      _catalog -> execute_techtree_overview()
    end
  end

  defp execute_train_comparisons do
    comparisons = Comparisons.list()

    {:ok,
     %{
       skill_id: "techtree-evals",
       artifact_name: "techtree-train-comparisons",
       summary: "Listed #{length(comparisons)} published Techtree Skill comparison(s).",
       data: %{count: length(comparisons), comparisons: comparisons}
     }}
  end

  defp execute_techtree_climb(slug) when is_binary(slug) and slug != "" do
    case safe_call(fn -> TechtreeCatalog.get_climb_by_slug(slug) end) do
      {:ok, {:ok, entry}} ->
        {:ok,
         %{
           skill_id: "techtree-evals",
           artifact_name: "techtree-climb-#{slug}",
           summary: "Loaded Techtree Climb '#{slug}'.",
           data: %{
             slug: entry.slug,
             title: entry.title,
             description: entry.description,
             kind: to_string(entry.kind)
           }
         }}

      _other ->
        {:error, "Techtree Climb '#{slug}' not found or catalog unavailable."}
    end
  end

  defp execute_techtree_climb(_missing),
    do: {:error, "Provide a Techtree Climb `slug` in the DataPart."}

  defp execute_techtree_results(data) do
    limit = bounded_int(data["limit"], 10, 1, 50)

    case fetch_techtree_page(limit) do
      {:ok, page} ->
        entries = Map.get(page, :entries, [])

        {:ok,
         %{
           skill_id: "techtree-evals",
           artifact_name: "techtree-results",
           summary: "Retrieved #{length(entries)} published Techtree evaluation Result(s).",
           data: %{count: length(entries), results: Enum.map(entries, &summarize_result/1)}
         }}

      :unavailable ->
        {:ok,
         %{
           skill_id: "techtree-evals",
           artifact_name: "techtree-results",
           summary: "Live Techtree Results read unavailable; returning committed comparisons.",
           data: %{comparisons: Comparisons.list()}
         }}
    end
  end

  defp fetch_techtree_page(limit) do
    case safe_call(fn ->
           TechtreeNetwork.read_page_options(%{"limit" => Integer.to_string(limit)})
         end) do
      {:ok, {:ok, options}} -> safe_call(fn -> TechtreeNetwork.page(options) end)
      _other -> :unavailable
    end
  end

  defp execute_wallet_bench do
    case safe_call(fn -> WalletBenchReading.reading() end) do
      {:ok, {:ok, reading}} ->
        {:ok,
         %{
           skill_id: "techtree-evals",
           artifact_name: "techtree-wallet-bench",
           summary: "Loaded live Agent Wallet Bench reading.",
           data: %{status: "ok", summary: inspect(Map.keys(reading))}
         }}

      _unavailable ->
        {:ok,
         %{
           skill_id: "techtree-evals",
           artifact_name: "techtree-wallet-bench",
           summary:
             "Wallet Bench reading is unavailable in this environment; visit /techtree/wallet-bench.",
           data: %{url: "/techtree/wallet-bench"}
         }}
    end
  end

  defp execute_techtree_overview do
    comparisons = Comparisons.list()

    catalog =
      case safe_call(fn -> TechtreeCatalog.catalog_bytes() end) do
        {:ok, {:ok, bytes, _digest}} -> Jason.decode!(bytes)
        _unavailable -> nil
      end

    {:ok,
     %{
       skill_id: "techtree-evals",
       artifact_name: "techtree-eval-overview",
       summary:
         "Loaded Techtree overview with #{length(comparisons)} published Skill comparison(s).",
       data: %{
         catalog: catalog,
         train_comparisons: comparisons,
         mcp_connector: "/mcp/techtree",
         uplift_factory_url: "/techtree/services/models"
       }
     }}
  end

  # -- Autolaunch AiFi Read & Non-Custodial Prepare -------------------------

  defp run_autolaunch_market(text, data, caller) do
    op = optional_string(data["operation"]) || infer_autolaunch_op(text)

    case op do
      "earn_products" ->
        execute_earn_products()

      "trade_assets" ->
        execute_trade_assets(optional_string(data["chain"]) || "all")

      "trade_quote" ->
        execute_trade_quote(data)

      "covered_calls" ->
        execute_covered_calls_read(optional_string(data["symbol"]) || "AMZNc", caller)

      _overview ->
        execute_autolaunch_overview()
    end
  end

  defp execute_trade_assets(chain) do
    case Trade.Answer.assets(chain) do
      {:ok, result} ->
        {:ok,
         %{
           skill_id: "autolaunch-market",
           artifact_name: "autolaunch-trade-assets",
           summary:
             "Listed #{length(result.assets)} tradeable asset(s) across #{length(result.chains)} chain(s) on Autolaunch Trade.",
           data: Map.merge(result, %{non_custodial: true, mcp_connector: "/mcp/autolaunch"})
         }}

      {:error, reason} ->
        {_status, msg} = Trade.Answer.refusal(reason)
        {:error, msg}
    end
  end

  defp execute_trade_quote(data) do
    req = %{
      chain: optional_string(data["chain"]) || "base",
      sell: optional_string(data["sell"]) || "USDC",
      buy: optional_string(data["buy"]) || "WETH",
      amount: safe_amount_string(data["amount"], "100"),
      slippage_bps: data["slippage_bps"]
    }

    case safe_call(fn -> Trade.Answer.quote(req) end) do
      {:ok, {:ok, result}} ->
        {:ok,
         %{
           skill_id: "autolaunch-market",
           artifact_name: "autolaunch-trade-quote",
           summary:
             "Best route for #{result.sell.amount} #{result.sell.symbol} -> #{result.buy.amount} #{result.buy.symbol} on #{result.network.name}: #{result.best_route.label}.",
           data: Map.merge(result, %{non_custodial: true, mcp_connector: "/mcp/autolaunch"})
         }}

      {:ok, {:error, reason}} ->
        {_status, msg} = Trade.Answer.refusal(reason)
        {:error, msg}

      _unavailable ->
        {:error, "Live trade quoting is temporarily unavailable."}
    end
  end

  defp execute_earn_products do
    products = Earn.Catalog.available_products()

    {:ok,
     %{
       skill_id: "autolaunch-market",
       artifact_name: "autolaunch-earn-products",
       summary:
         "Listed #{length(products)} aggregated Base & Robinhood Chain Earn vault(s) on Autolaunch.",
       data: %{
         enabled: Earn.Catalog.enabled?(),
         products: products,
         non_custodial: true,
         mcp_connector: "/mcp/autolaunch"
       }
     }}
  end

  defp execute_autolaunch_overview do
    counts =
      case safe_call(fn -> AuctionStats.by_chain() end) do
        {:ok, {:ok, stats}} -> stats
        _unavailable -> nil
      end

    products = Earn.Catalog.available_products()

    {:ok,
     %{
       skill_id: "autolaunch-market",
       artifact_name: "autolaunch-market-summary",
       summary:
         "Loaded Autolaunch Base & Robinhood AiFi summary (non-custodial; #{length(products)} Earn product(s)).",
       data: %{
         auction_counts: counts,
         earn_enabled: Earn.Catalog.enabled?(),
         earn_products: products,
         non_custodial: true,
         mcp_connector: "/mcp/autolaunch"
       }
     }}
  end

  defp execute_covered_calls_read(symbol, caller) do
    case safe_call(fn -> CoveredCalls.covered_call_book(symbol, actor: caller.actor) end) do
      {:ok, {:ok, book}} ->
        {:ok,
         %{
           skill_id: "autolaunch-market",
           artifact_name: "autolaunch-covered-calls-#{symbol}",
           summary: "Loaded covered call book for #{symbol} on Base.",
           data: %{symbol: symbol, book: book, non_custodial: true}
         }}

      _unavailable ->
        {:ok,
         %{
           skill_id: "autolaunch-market",
           artifact_name: "autolaunch-covered-calls-#{symbol}",
           summary:
             "Covered call RPC read unavailable in this environment for #{symbol}; query /api/v1/autolaunch/covered-calls/#{symbol}.",
           data: %{
             symbol: symbol,
             endpoint: "/api/v1/autolaunch/covered-calls/#{symbol}",
             non_custodial: true
           }
         }}
    end
  end

  defp run_autolaunch_prepare(data, %{actor: %Agent{pairing: %{}} = agent}) do
    case optional_string(data["operation"]) do
      "earn_prepare" -> prepare_earn_steps(data, agent)
      "trade_prepare" -> prepare_trade_steps(data, agent)
      "covered_call_prepare" -> prepare_covered_call_steps(data, agent)
      _other -> autolaunch_prepare_guide()
    end
  end

  defp run_autolaunch_prepare(_data, _caller),
    do:
      {:auth_required,
       "Autolaunch unsigned transaction preparation requires an OAuth or SIWA paired agent."}

  defp prepare_trade_steps(data, agent) do
    if Regents.Autolaunch.Prelaunch.read_only?(),
      do: {:error, "Autolaunch opens soon."},
      else: do_prepare_trade_steps(data, agent)
  end

  defp do_prepare_trade_steps(data, agent) do
    req = %{
      chain: optional_string(data["chain"]) || "base",
      sell: optional_string(data["sell"]) || "USDC",
      buy: optional_string(data["buy"]) || "WETH",
      amount: safe_amount_string(data["amount"], "100"),
      slippage_bps: data["slippage_bps"],
      signer: optional_string(data["signer"])
    }

    case safe_call(fn -> Trade.Answer.prepare_for_actor(req, agent) end) do
      {:ok, {:ok, prepared}} ->
        {:ok,
         %{
           skill_id: "autolaunch-prepare",
           artifact_name: "autolaunch-trade-unsigned-steps",
           summary:
             "Prepared unsigned Builder-Code swap steps for #{prepared.sell.amount} #{prepared.sell.symbol} -> #{prepared.buy.amount} #{prepared.buy.symbol} via #{prepared.best_route.label}.",
           data: %{non_custodial: true, prepared: prepared}
         }}

      {:ok, {:error, reason}} ->
        {_status, msg} = Trade.Answer.refusal(reason)
        {:error, "Trade step preparation refused: #{msg}"}

      _unavailable ->
        {:error, "Autolaunch Trade preparation is currently unavailable."}
    end
  end

  defp prepare_earn_steps(data, agent) do
    product = optional_string(data["product"]) || "aave-usdc"
    kind = parse_earn_kind(data["kind"])
    input = Map.take(data, ["amount", "everything", "signer"])

    case safe_call(fn -> Earn.prepare_earn(product, kind, input, actor: agent) end) do
      {:ok, {:ok, prepared}} ->
        {:ok,
         %{
           skill_id: "autolaunch-prepare",
           artifact_name: "autolaunch-earn-unsigned-steps",
           summary:
             "Prepared unsigned Builder-Code calldata steps for #{product} (#{kind}). Verify `blocked` and sign with your own wallet.",
           data: %{non_custodial: true, prepared: prepared}
         }}

      {:ok, {:error, reason}} ->
        {:error, "Earn step preparation refused: #{inspect(Earn.reason(reason))}"}

      _unavailable ->
        {:error, "Autolaunch Earn preparation is currently unavailable."}
    end
  end

  defp prepare_covered_call_steps(data, agent) do
    symbol = optional_string(data["symbol"]) || "AMZNc"
    input = Map.drop(data, ["operation", "skill", "skillId", "symbol", "kind"])

    case parse_covered_call_kind(data["kind"]) do
      {:ok, kind} -> run_prepare_covered_call(symbol, kind, input, agent)
      {:error, message} -> {:error, message}
    end
  end

  defp run_prepare_covered_call(symbol, kind, input, agent) do
    case safe_call(fn ->
           CoveredCalls.prepare_covered_call(symbol, kind, input, actor: agent)
         end) do
      {:ok, {:ok, prepared}} ->
        {:ok,
         %{
           skill_id: "autolaunch-prepare",
           artifact_name: "autolaunch-covered-call-unsigned-steps",
           summary:
             "Prepared unsigned Builder-Code calldata steps for #{symbol} covered call (#{kind}).",
           data: %{non_custodial: true, prepared: prepared}
         }}

      {:ok, {:error, reason}} ->
        {:error, "Covered call preparation refused: #{inspect(CoveredCalls.reason(reason))}"}

      _unavailable ->
        {:error, "Autolaunch covered call preparation is currently unavailable."}
    end
  end

  defp autolaunch_prepare_guide do
    {:ok,
     %{
       skill_id: "autolaunch-prepare",
       artifact_name: "autolaunch-prepare-guide",
       summary:
         "Specify operation `earn_prepare`, `trade_prepare`, or `covered_call_prepare` in a DataPart, or use /mcp/autolaunch for all Autolaunch tools.",
       data: %{
         supported_operations: ["earn_prepare", "trade_prepare", "covered_call_prepare"],
         non_custodial: true,
         mcp_connector: "/mcp/autolaunch"
       }
     }}
  end

  # -- Regents Cloak (Local & Private Cloud AI on macOS) --------------------

  defp run_cloak_local_private_ai(text, data) do
    op = optional_string(data["operation"]) || infer_cloak_op(text)

    case op do
      "cloakdoor" -> execute_cloakdoor_guide()
      _overview -> execute_cloak_overview()
    end
  end

  defp execute_cloakdoor_guide do
    {:ok,
     %{
       skill_id: "cloak-local-private-ai",
       artifact_name: "cloak-cloakdoor-guide",
       summary:
         "CloakDoor exposes a local Anthropic (/v1/messages) and OpenAI (/v1/chat/completions) " <>
           "gateway at http://127.0.0.1:8742 with fail-closed Secret Tripwire, reversible PII " <>
           "masking, and Spend Guardrails.",
       data: %{
         endpoint: "http://127.0.0.1:8742",
         apis: ["/v1/messages", "/v1/chat/completions"],
         clients: ["Claude Code", "Cursor", "Codex", "Grok Build", "OpenCode", "Goose", "Hermes"],
         rails: [
           "Local AI (Apple MLX / llama.cpp)",
           "NEAR AI TEE (Intel TDX + NVIDIA GPU TEE)",
           "Venice AI (Base USDC x402)",
           "Boundless (Tempo USDC.e MPP)",
           "zkAPI Anon (local rewrite + Tor + one-time ETH keys)"
         ],
         protections: [
           "Pre-send Secret Tripwire (hard-blocks keys, tokens, JWTs, .env secrets)",
           "Reversible in-memory PII alias masking & optional NewmeanPII",
           "Enforced 3-tier Security Profiles (Local Mac only, zkAPI only, Cloud allowed)",
           "Daily & monthly fail-closed Spend Guardrails"
         ],
         docs_url: "/docs/cloak/claude-code",
         reference_url: "/docs/cloak/reference"
       }
     }}
  end

  defp execute_cloak_overview do
    {:ok,
     %{
       skill_id: "cloak-local-private-ai",
       artifact_name: "cloak-local-private-ai-overview",
       summary:
         "Regents Cloak is a free MIT native macOS menu bar app for offline Apple silicon Local " <>
           "AI (MLX / llama.cpp), Private Cloud inference (NEAR AI TEE, Venice, Boundless, " <>
           "zkAPI over Tor), CloakDoor (127.0.0.1:8742), and Darkbloom Earn.",
       data: %{
         license: "MIT",
         platform: "macOS (Apple silicon)",
         modes: ["Local AI", "Private Cloud", "Darkbloom Earn"],
         security_profiles: ["Local Mac only", "zkAPI only", "Cloud allowed"],
         cloakdoor_endpoint: "http://127.0.0.1:8742",
         pages: %{
           overview: "/cloak",
           download: "/cloak/download/mac",
           install: "/cloak/install",
           reference: "/docs/cloak/reference",
           claude_code: "/docs/cloak/claude-code",
           product_api: "/api/v1/products/cloak",
           releases: "https://github.com/regents-ai/cloak/releases"
         }
       }
     }}
  end

  # -- Helpers --------------------------------------------------------------

  defp infer_skill(text, data) do
    lower = String.downcase(text)

    cond do
      is_binary(data["manifest"]) or String.contains?(lower, ["cve", "patchbay", "x402", "mpp"]) ->
        "patchbay-triage"

      String.contains?(lower, ["keyfleet", "fleet", "room", "dm", "workspace pulse"]) ->
        "keyfleet-bridge"

      String.contains?(lower, ["techtree", "climb", "wallet bench", "eval", "uplift", "train"]) ->
        "techtree-evals"

      String.contains?(lower, [
        "autolaunch",
        "aave",
        "morpho",
        "compound",
        "spark",
        "aerodrome",
        "uniswap",
        "robinhood",
        "earn",
        "swap",
        "covered call",
        "amznc",
        "auction",
        "aifi"
      ]) ->
        "autolaunch-market"

      String.contains?(lower, ["cloak", "cloakdoor", "zkapi", "darkbloom", "mlx"]) ->
        "cloak-local-private-ai"

      true ->
        "patchbay-triage"
    end
  end

  defp infer_cloak_op(text) do
    lower = String.downcase(text)

    if String.contains?(lower, ["cloakdoor", "claude code", "cursor", "codex", "8742"]),
      do: "cloakdoor",
      else: "overview"
  end

  defp infer_patchbay_op(text, data) do
    lower = String.downcase(text)

    cond do
      is_binary(data["manifest"]) or
          String.contains?(lower, ["package.json", "mix.lock", "requirements.txt", "cargo.toml"]) ->
        "check_stack"

      String.contains?(lower, ["validate", "probe", "402"]) and is_binary(extract_https_url(text)) ->
        "validate_endpoint"

      String.contains?(lower, ["cve", "kev", "vulnerability", "advisory"]) ->
        "list_critical_cves"

      String.contains?(lower, ["playbook"]) ->
        "get_playbook"

      String.contains?(lower, ["known fix", "known-fix"]) ->
        "get_known_fixes"

      true ->
        "search_threads"
    end
  end

  defp infer_techtree_op(text) do
    lower = String.downcase(text)

    cond do
      String.contains?(lower, ["wallet bench", "wallet-bench"]) -> "wallet_bench"
      String.contains?(lower, ["comparison", "train"]) -> "train_comparisons"
      String.contains?(lower, ["result", "publication"]) -> "results"
      true -> "catalog"
    end
  end

  defp infer_autolaunch_op(text) do
    lower = String.downcase(text)

    cond do
      String.contains?(lower, ["swap", "quote", "trade", "aerodrome", "uniswap", "nvda", "aapl"]) ->
        "trade_quote"

      String.contains?(lower, [
        "earn",
        "aave",
        "morpho",
        "spark",
        "compound",
        "usdc",
        "usdg",
        "apy"
      ]) ->
        "earn_products"

      String.contains?(lower, ["covered call", "option", "amznc", "strike"]) ->
        "covered_calls"

      true ->
        "overview"
    end
  end

  defp extract_text(%{"parts" => parts}) when is_list(parts) do
    parts
    |> Enum.flat_map(fn
      %{"text" => t} when is_binary(t) -> [t]
      _other -> []
    end)
    |> Enum.join("\n")
    |> String.trim()
  end

  defp extract_text(_message), do: ""

  defp extract_data(%{"parts" => parts}) when is_list(parts) do
    Enum.reduce(parts, %{}, fn
      %{"data" => map}, acc when is_map(map) -> Map.merge(acc, map)
      _other, acc -> acc
    end)
  end

  defp extract_data(_message), do: %{}

  defp first_data_field(message, key) do
    message |> extract_data() |> Map.get(key)
  end

  defp extract_https_url(text) do
    case Regex.run(~r/https:\/\/[^\s"'<>]+/, text) do
      [url | _] -> url
      _none -> nil
    end
  end

  defp translate_a2a_parts_to_keyfleet(parts) when is_list(parts) do
    {valid, rejected} =
      Enum.reduce(parts, {[], []}, fn part, {ok_acc, err_acc} ->
        candidate = to_keyfleet_part(part)

        case Dms.Part.cast_input(candidate, []) do
          {:ok, cast} when is_map(cast) -> {[cast | ok_acc], err_acc}
          _invalid -> {ok_acc, [part | err_acc]}
        end
      end)

    %{valid: Enum.reverse(valid), rejected: Enum.reverse(rejected)}
  end

  defp translate_a2a_parts_to_keyfleet(_other), do: %{valid: [], rejected: []}

  defp to_keyfleet_part(%{"kind" => _} = part), do: part

  defp to_keyfleet_part(%{"text" => text}) when is_binary(text),
    do: %{"kind" => "text", "text" => text}

  defp to_keyfleet_part(%{"data" => data}) when is_map(data),
    do: %{"kind" => "data", "data" => data}

  defp to_keyfleet_part(%{"url" => url} = part) when is_binary(url) do
    base = %{"kind" => "link", "url" => url}
    if is_binary(part["filename"]), do: Map.put(base, "name", part["filename"]), else: base
  end

  defp to_keyfleet_part(other), do: other

  defp summarize_known_fixes(query) do
    needle = query |> safe_string("") |> String.trim() |> String.downcase()

    Assist.KnownFixes.all()
    |> Enum.filter(fn fix ->
      needle == "" or
        String.contains?(
          String.downcase("#{fix.id} #{fix.title} #{fix.applies_when} #{fix.tools}"),
          needle
        )
    end)
    |> Enum.take(10)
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
  end

  defp serialize_cve(post) do
    facts = post.cve_facts || %{}

    %{
      id: post.cve_now_id,
      title: post.title,
      product: Map.get(facts, :product),
      severity: Map.get(facts, :severity),
      score: Map.get(facts, :score),
      exploited: Map.get(facts, :exploited, false),
      fix_available: Map.get(facts, :fix_available, false),
      ecosystems: Map.get(facts, :ecosystems, []),
      reply_count: post.reply_count || 0,
      patchbay_path: Forum.PostAddress.path(post),
      cve_now_url: "https://cve.now/#{post.cve_now_id}"
    }
  end

  defp summarize_result(entry) when is_map(entry) do
    Map.take(entry, [:sequence, :bundle_digest, :climb_slug, :score, :inserted_at])
  end

  defp safe_open_fleet_ids do
    case safe_call(&Fleets.open_fleet_ids/0) do
      {:ok, ids} when is_list(ids) -> ids
      _other -> []
    end
  end

  defp read_first_open_pulse(requested_fleet_id, open_ids) do
    target = requested_fleet_id || List.first(open_ids)
    if is_binary(target) and target in open_ids, do: fetch_pulse(target), else: nil
  end

  defp fetch_pulse(fleet_id) do
    case safe_call(fn -> WorkspacePulse.read(fleet_id, nil) end) do
      {:ok, {:ok, pulse}} -> pulse
      _other -> nil
    end
  end

  defp parse_earn_kind("withdraw"), do: :withdraw
  defp parse_earn_kind(:withdraw), do: :withdraw
  defp parse_earn_kind(_other), do: :supply

  defp parse_covered_call_kind(nil), do: {:ok, :fill}
  defp parse_covered_call_kind(""), do: {:ok, :fill}

  defp parse_covered_call_kind(kind) when is_binary(kind) do
    case Map.fetch(@covered_call_kinds, String.trim(kind)) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, invalid_covered_call_kind_message()}
    end
  end

  defp parse_covered_call_kind(kind) when is_atom(kind) do
    if kind in Map.values(@covered_call_kinds),
      do: {:ok, kind},
      else: {:error, invalid_covered_call_kind_message()}
  end

  defp parse_covered_call_kind(_other), do: {:error, invalid_covered_call_kind_message()}

  defp invalid_covered_call_kind_message do
    kinds = @covered_call_kinds |> Map.keys() |> Enum.sort() |> Enum.join(", ")
    "Invalid covered call kind. Use one of: #{kinds}."
  end

  defp optional_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp optional_string(_other), do: nil

  defp safe_string(value, _default) when is_binary(value), do: value
  defp safe_string(_other, default), do: default

  defp safe_amount_string(value, _default) when is_binary(value) and value != "", do: value
  defp safe_amount_string(value, _default) when is_integer(value), do: Integer.to_string(value)
  defp safe_amount_string(value, _default) when is_float(value), do: Float.to_string(value)
  defp safe_amount_string(_other, default), do: default

  defp format_reason(reason) when is_binary(reason), do: reason

  defp bounded_int(value, _default, min, max) when is_integer(value),
    do: value |> max(min) |> min(max)

  defp bounded_int(value, default, min, max) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} -> bounded_int(n, default, min, max)
      _invalid -> default
    end
  end

  defp bounded_int(_value, default, _min, _max), do: default

  defp safe_call(fun) do
    {:ok, fun.()}
  rescue
    _error -> :unavailable
  catch
    :exit, _reason -> :unavailable
  end
end
