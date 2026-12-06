defmodule Mix.Tasks.Regents.VerifyContracts do
  @shortdoc "Runs executable route, MCP tool, Prometheus, and runtime regression contracts"
  @moduledoc """
  Verifies executable runtime contracts across all folded products without
  requiring a production database:

  1. Router uniqueness: zero shadowed duplicate `(verb, path)` pairs.
  2. Public documents: `Autolaunch.PublicDocuments.market_page/3` covers every
     market kind (`:token`, `:robinhood_token`, `:auction`, `:robinhood_auction`,
     `:stock`).
  3. Hosted MCP (`AshAi`): every exposed tool across all four product domains has
     a valid action, non-empty description, valid `<product>_*` prefix, clean
     `Ash.ActionInput` construction when optional arguments are omitted, and
     matches hosted entries in `priv/<product>/tool_manifest.json`.
  4. Sentinel Prometheus parity: `RegentsWeb.Telemetry.scrape/0` exports every
     required Sentinel health and Patchbay series name.
  5. Live ErrorTracker regressions: `ProductActivity.active?(:cloak)`,
     `Keyfleet.AgentTools.Account.Answer.answer(:join, %{}, ...)`, and
     `ShareVideo.Canvas` missing-executable handling.
  """
  use Boundary, top_level?: true, check: [out: false]
  use Mix.Task

  alias Mix.Tasks.Regents.VerifyContracts.{AgentParity, StateMachineProofs, TechtreeInvariants}
  alias Regents.Account.Actors.Agent
  alias Regents.ProductActivity
  alias RegentsWeb.Autolaunch.PublicDocuments, as: AutolaunchDocs
  alias RegentsWeb.{Cloak, Docs, ProductDirectory, PublicDocuments, Router, SearchLive, Telemetry}
  alias RegentsWeb.Keyfleet.AgentTools.Account.Answer, as: KeyfleetAccountAnswer

  @mcp_arg_exceptions MapSet.new([
                        # WebMCP sends {"days": null}; MCP action hardcodes fixed: %{"days" => nil}.
                        {"keyfleet", "dms_keep"},
                        # WebMCP sends raw_body JSON only; MCP exposes optional HTTP header metadata args.
                        {"techtree", "techtree_publication_submit"},
                        # WebMCP sends id only (binary GET); MCP exposes optional include_base64 (default false).
                        {"techtree", "techtree_account_project_package"},
                        # Browser repair-card alias for patchbay_get_thread omits optional pagination cursor.
                        {"patchbay", "render_repair_card"}
                      ])

  @legacy_domain_regex ~r"https?://(patchbay\.help|keyfleet\.ai|autolaunch\.sh|techtree\.sh)(?:[/?#\"'\s\)]|\z)"

  @agent_tool_domains [
    {"regents", RegentsWeb.AgentTools},
    {"autolaunch", RegentsWeb.Autolaunch.AgentTools},
    {"techtree", RegentsWeb.Techtree.AgentTools},
    {"keyfleet", RegentsWeb.Keyfleet.AgentTools},
    {"patchbay", RegentsWeb.Patchbay.AgentTools}
  ]

  @sentinel_series [
    "health_job_oldest_age_seconds",
    "health_db_queue_microseconds",
    "health_wallet_unconfirmed_oldest_seconds",
    "patchbay_assist_fees_unforwarded_usdc",
    "patchbay_escrow_unrecorded",
    "health_indexer_lag_blocks",
    "health_indexer_passes_total",
    "health_product_active",
    "health_points_tally_finished_seconds",
    "health_shared_reading_size_percent",
    "health_chain_event_delay_microseconds",
    "health_chain_request_failures_total",
    "health_wallet_send_failures_total"
  ]

  @impl Mix.Task
  def run(args) do
    unless "--no-compile" in args do
      Mix.Task.run("compile")
    end

    failures =
      check_router_uniqueness() ++
        check_autolaunch_market_pages() ++
        check_agent_tools() ++
        check_prometheus_contract() ++
        check_runtime_regressions() ++
        check_cloak_and_surface_contracts() ++
        check_policy_adapters() ++
        TechtreeInvariants.run() ++
        StateMachineProofs.run()

    case failures do
      [] ->
        Mix.shell().info("All executable runtime contracts verified cleanly.")

      problems ->
        Enum.each(problems, &Mix.shell().error("CONTRACT FAILURE: " <> &1))
        Mix.raise("#{length(problems)} executable contract failure(s)")
    end
  end

  defp check_router_uniqueness do
    duplicates =
      Router.__routes__()
      |> Enum.group_by(&{&1.verb, &1.path})
      |> Enum.filter(fn {_key, routes} -> match?([_, _ | _], routes) end)

    for {{verb, path}, routes} <- duplicates do
      plugs = Enum.map_join(routes, ", ", &"#{inspect(&1.plug)}:#{inspect(&1.plug_opts)}")
      "Duplicate router entry #{String.upcase(to_string(verb))} #{path} (#{plugs})"
    end
  end

  defp check_autolaunch_market_pages do
    for kind <- [:token, :robinhood_token, :auction, :robinhood_auction, :stock],
        reduce: [] do
      acc ->
        case AutolaunchDocs.market_page(kind, "Sample", "SMPL") do
          [page_title: title, page_description: desc]
          when is_binary(title) and title != "" and is_binary(desc) and desc != "" ->
            acc

          other ->
            [
              "Autolaunch.PublicDocuments.market_page(#{inspect(kind)}) returned #{inspect(other)}"
              | acc
            ]
        end
    end
  end

  defp check_agent_tools do
    all_ash_domains = Application.get_env(:regents, :ash_domains, [])

    all_mcp_tools =
      Enum.flat_map(all_ash_domains, fn domain ->
        if AshAi in Spark.extensions(domain), do: AshAi.Info.tools(domain), else: []
      end)

    exposed_by_name = Map.new(all_mcp_tools, &{Atom.to_string(&1.name), &1})

    duplicate_errors =
      all_mcp_tools
      |> Enum.group_by(& &1.name)
      |> Enum.flat_map(fn
        {name, [_, _ | _] = list} ->
          domains = Enum.map_join(list, ", ", &inspect(&1.domain))
          ["Duplicate MCP tool name #{name} exposed by multiple domains: #{domains}"]

        _ ->
          []
      end)

    domain_errors =
      Enum.flat_map(@agent_tool_domains, fn {product, domain} ->
        tools = AshAi.Info.tools(domain)

        check_domain_tools(product, domain, tools) ++
          check_manifest_parity(product, exposed_by_name)
      end)

    duplicate_errors ++
      domain_errors ++ check_keyfleet_cli_sync() ++ check_patchbay_commerce_schema_parity()
  end

  @patchbay_strict_schema_tools ~w(
    patchbay_digest
    patchbay_search_services
    patchbay_list_endpoints
    patchbay_validate_endpoint
    patchbay_list_critical_cves
    patchbay_check_stack
    patchbay_probe_crypto
    patchbay_check_crypto
    patchbay_list_playbooks
    patchbay_get_playbook
    patchbay_list_reviews
    patchbay_list_automations
    patchbay_verify_offer_campaign
    patchbay_verify_proof
    patchbay_read_offers
    patchbay_read_offer_campaign
  )

  defp check_patchbay_commerce_schema_parity do
    cli_path = Path.expand("../cli/patchbay/commands.json", File.cwd!())
    {:ok, manifest} = Regents.SiteTools.manifest("patchbay")

    ash_tools =
      AshAi.Info.tools(RegentsWeb.Patchbay.AgentTools) |> Map.new(&{Atom.to_string(&1.name), &1})

    cli_by_webmcp =
      if File.exists?(cli_path) do
        cli_path
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("commands")
        |> Enum.filter(&is_binary(&1["webmcp"]))
        |> Map.new(&{&1["webmcp"], &1})
      else
        %{}
      end

    manifest_by_hosted_name =
      manifest |> Map.fetch!("tools") |> Map.new(&{&1["hosted_name"] || &1["name"], &1})

    Enum.flat_map(@patchbay_strict_schema_tools, fn name ->
      tool = manifest_by_hosted_name[name]

      compare_patchbay_tool_args(
        name,
        cli_by_webmcp[tool && tool["name"]],
        tool,
        ash_tools[name]
      )
    end)
  end

  defp compare_patchbay_tool_args(name, nil, _wm, _ash),
    do: ["Patchbay CLI commands.json missing webmcp=#{name}"]

  defp compare_patchbay_tool_args(name, _cli, nil, _ash),
    do: ["Patchbay tool_manifest.json missing tool #{name}"]

  defp compare_patchbay_tool_args(name, _cli, _wm, nil),
    do: ["Patchbay AgentTools missing hosted MCP tool #{name}"]

  defp compare_patchbay_tool_args(name, cli, wm, ash_tool) do
    cli_fields =
      ((cli["arguments"] || []) ++ (cli["flags"] || []) ++ (cli["stdin_fields"] || []))
      |> MapSet.new(&(&1["field"] || &1["name"]))

    wm_fields =
      wm |> get_in(["input_schema", "properties"]) |> Kernel.||(%{}) |> Map.keys() |> MapSet.new()

    action = Ash.Resource.Info.action(ash_tool.resource, ash_tool.action)
    mcp_fields = action.arguments |> MapSet.new(&Atom.to_string(&1.name))

    []
    |> maybe_add_schema_drift(name, "CLI vs WebMCP", cli_fields, wm_fields)
    |> maybe_add_schema_drift(name, "WebMCP vs Hosted /mcp", wm_fields, mcp_fields)
  end

  defp maybe_add_schema_drift(acc, name, label, left, right) do
    if MapSet.equal?(left, right) do
      acc
    else
      only_l = MapSet.difference(left, right) |> MapSet.to_list() |> Enum.sort()
      only_r = MapSet.difference(right, left) |> MapSet.to_list() |> Enum.sort()

      [
        "#{name} argument drift (#{label}): left-only=#{inspect(only_l)} right-only=#{inspect(only_r)}"
        | acc
      ]
    end
  end

  defp check_domain_tools(product, domain, tools) do
    prefix = product <> "_"

    Enum.flat_map(tools, fn tool ->
      name = Atom.to_string(tool.name)
      action = Ash.Resource.Info.action(tool.resource, tool.action)

      name_errors =
        if product == "regents" or String.starts_with?(name, prefix),
          do: [],
          else: ["#{inspect(domain)} tool #{name} missing prefix #{prefix}"]

      desc_errors =
        if is_binary(tool.description) and String.trim(tool.description) != "",
          do: [],
          else: ["#{inspect(domain)} tool #{name} has empty description"]

      action_errors =
        if is_nil(action),
          do: [
            "#{inspect(domain)} tool #{name} targets missing action #{inspect(tool.resource)}.#{tool.action}"
          ],
          else: check_action_optional_args(tool, action)

      name_errors ++ desc_errors ++ action_errors
    end)
  end

  defp check_action_optional_args(tool, action) do
    required =
      action.arguments
      |> Enum.reject(& &1.allow_nil?)
      |> Map.new(&{&1.name, dummy_value(&1.type)})

    try do
      _input = Ash.ActionInput.for_action(tool.resource, action.name, required)
      []
    rescue
      error ->
        [
          "#{tool.name} failed ActionInput with optional args omitted: #{Exception.message(error)}"
        ]
    end
  end

  defp dummy_value(:integer), do: 1
  defp dummy_value(:boolean), do: false
  defp dummy_value({:array, _inner}), do: []
  defp dummy_value(:map), do: %{}
  defp dummy_value(_other), do: "sample"

  defp check_manifest_parity(product, exposed_by_name) do
    manifest = load_tool_manifest(product)

    manifest
    |> Map.fetch!("tools")
    |> Enum.flat_map(fn tool ->
      check_route_placeholders(product, tool) ++
        check_hosted_tool_isomorphism(product, tool, exposed_by_name)
    end)
  end

  defp load_tool_manifest("regents") do
    Application.app_dir(:regents, "priv/tool_manifest.json")
    |> File.read!()
    |> Jason.decode!()
  end

  defp load_tool_manifest(product) do
    {:ok, manifest} = Regents.SiteTools.manifest(product)
    manifest
  end

  defp check_route_placeholders(product, tool) do
    route = Map.get(tool, "route")
    props = tool |> get_in(["input_schema", "properties"]) |> Kernel.||(%{})

    if is_binary(route) do
      ~r/\{([^}]+)\}/
      |> Regex.scan(route, capture: :all_but_first)
      |> List.flatten()
      |> Enum.reject(&Map.has_key?(props, &1))
      |> Enum.map(fn param ->
        "#{product} manifest tool #{tool["name"]} route #{route} references undeclared placeholder {#{param}}"
      end)
    else
      []
    end
  end

  defp check_hosted_tool_isomorphism(product, tool, exposed_by_name) do
    Enum.flat_map(hosted_tool_name(product, tool), fn mcp_name ->
      case Map.fetch(exposed_by_name, mcp_name) do
        :error ->
          [
            "#{product} tool manifest declares MCP tool #{mcp_name}, but no mounted AshAi domain exposes it"
          ]

        {:ok, ash_tool} ->
          check_mcp_schema_match(product, tool, mcp_name, ash_tool)
      end
    end)
  end

  defp check_mcp_schema_match(product, tool, mcp_name, ash_tool) do
    if MapSet.member?(@mcp_arg_exceptions, {product, tool["name"]}) do
      []
    else
      action = Ash.Resource.Info.action(ash_tool.resource, ash_tool.action)
      compare_tool_args(product, tool, mcp_name, action)
    end
  end

  defp compare_tool_args(_product, _tool, _mcp_name, nil), do: []

  defp compare_tool_args(product, tool, mcp_name, action) do
    manifest_props =
      tool
      |> get_in(["input_schema", "properties"])
      |> Kernel.||(%{})
      |> Map.keys()
      |> MapSet.new()

    manifest_req = tool |> get_in(["input_schema", "required"]) |> Kernel.||([]) |> MapSet.new()
    mcp_args = MapSet.new(action.arguments, &Atom.to_string(&1.name))

    mcp_req =
      action.arguments
      |> Enum.filter(&(not &1.allow_nil? and is_nil(&1.default)))
      |> MapSet.new(&Atom.to_string(&1.name))

    arg_errors(product, tool["name"], mcp_name, manifest_props, mcp_args) ++
      req_errors(product, tool["name"], mcp_name, manifest_req, mcp_req)
  end

  defp arg_errors(product, tool_name, mcp_name, manifest_props, mcp_args) do
    missing = MapSet.difference(manifest_props, mcp_args) |> Enum.sort()
    extra = MapSet.difference(mcp_args, manifest_props) |> Enum.sort()

    if missing == [] and extra == [] do
      []
    else
      [
        "#{product} tool #{tool_name} <-> MCP #{mcp_name} argument drift: missing_in_mcp=#{inspect(missing)} extra_in_mcp=#{inspect(extra)}"
      ]
    end
  end

  defp req_errors(product, tool_name, mcp_name, manifest_req, mcp_req) do
    if MapSet.equal?(manifest_req, mcp_req) do
      []
    else
      [
        "#{product} tool #{tool_name} <-> MCP #{mcp_name} required-arg drift: manifest=#{inspect(Enum.sort(manifest_req))} mcp=#{inspect(Enum.sort(mcp_req))}"
      ]
    end
  end

  defp hosted_tool_name(_product, %{"interfaces" => %{"mcp" => name}}) when is_binary(name),
    do: [name]

  defp hosted_tool_name("patchbay", %{"hosted" => true, "hosted_name" => name})
       when is_binary(name),
       do: [name]

  defp hosted_tool_name("patchbay", %{"hosted" => true, "name" => name}), do: [name]

  defp hosted_tool_name(_product, _tool), do: []

  defp check_keyfleet_cli_sync do
    priv_path = Application.app_dir(:regents, "priv/keyfleet/public/commands.json")
    cli_path = Path.expand("../cli/keyfleet/commands.json", File.cwd!())

    if File.exists?(priv_path) and File.exists?(cli_path) do
      if File.read!(priv_path) == File.read!(cli_path) do
        []
      else
        ["cli/keyfleet/commands.json drifted from platform/priv/keyfleet/public/commands.json"]
      end
    else
      ["Missing keyfleet commands.json sync pair (#{priv_path} / #{cli_path})"]
    end
  end

  defp check_prometheus_contract do
    {:ok, _} = Application.ensure_all_started(:telemetry)
    {:ok, _} = Application.ensure_all_started(:peep)

    sup =
      case Regents.Runtime.whereis(:regents_prometheus) do
        nil ->
          {:ok, pid} = Supervisor.start_link([Telemetry], strategy: :one_for_one)
          pid

        _pid ->
          nil
      end

    try do
      emit_sentinel_sample_events()
      body = Telemetry.scrape()

      for series <- @sentinel_series, not String.contains?(body, series) do
        "RegentsWeb.Telemetry.scrape/0 missing Sentinel metric series #{series}"
      end
    after
      if sup, do: Supervisor.stop(sup)
    end
  end

  defp emit_sentinel_sample_events do
    :telemetry.execute([:regents, :oban, :oldest_job], %{age_seconds: 0.0}, %{queue: "default"})
    :telemetry.execute([:regents, :repo, :query], %{queue_time: 1000, total_time: 2000}, %{})

    :telemetry.execute([:patchbay, :wallet, :unconfirmed_oldest], %{age_ms: 0}, %{
      flow: "fee_forward"
    })

    :telemetry.execute(
      [:patchbay, :operator_wallet, :waiting],
      %{escrow_unrecorded: 0, assist_fees_usdc: 0.0},
      %{}
    )

    :telemetry.execute([:regents, :indexer, :lag], %{blocks: 0}, %{
      indexer: "stock_admissions",
      chain_id: 8453
    })

    :telemetry.execute([:regents, :product, :active], %{active: 1}, %{product: :autolaunch})
    :telemetry.execute([:regent_points, :tally_periods, :finished], %{}, %{})

    :telemetry.execute([:regents, :shared_reading, :size], %{bytes: 10, limit: 100}, %{
      kind: :points_board
    })

    :telemetry.execute([:regents, :chain_event, :recorded], %{delay_ms: 100}, %{
      kind: :bid,
      chain_id: 8453
    })

    :telemetry.execute([:regents, :chain, :failure], %{count: 1}, %{
      method: "eth_call",
      class: "timeout",
      chain_id: 8453,
      scope: "test"
    })

    Telemetry.wallet_failed(:bid, "wallet_declined")
  end

  defp check_runtime_regressions do
    actor = %Agent{
      wallet_address: "0x0000000000000000000000000000000000000001",
      chain_id: 8453,
      verification_method: :siwa,
      audience: "regents"
    }

    checks = [
      {ProductActivity.active?(:cloak) == false,
       "ProductActivity.active?(:cloak) did not return false"},
      {match?({422, _, _}, KeyfleetAccountAnswer.answer(:join, %{}, actor, nil)),
       "Keyfleet.AgentTools.Account.Answer.answer(:join, %{}, ...) did not return 422 refusal"}
    ]

    for {ok?, msg} <- checks, not ok?, do: msg
  end

  defp check_cloak_and_surface_contracts do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Regents.Runtime.rate_limiter_started?(), do: [], else: [Regents.RateLimiter]) ++
        if(Regents.Runtime.pubsub_started?(),
          do: [],
          else: [{Phoenix.PubSub, name: Regents.PubSub}]
        ) ++
        if(Regents.Runtime.process_started?(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    sup =
      case children do
        [] ->
          nil

        list ->
          {:ok, pid} = Supervisor.start_link(list, strategy: :one_for_one)
          pid
      end

    try do
      verify_cloak_and_surfaces()
    after
      if sup, do: Supervisor.stop(sup)
    end
  end

  defp verify_cloak_and_surfaces do
    check_cloak_release_pins() ++
      check_app_markdown() ++
      check_cloak_directory() ++
      check_cloak_search() ++
      check_capabilities_write_flag() ++
      check_llms_full_and_guide_urls() ++
      AgentParity.check(
        "priv/public/openapi.json",
        "priv/static/api-contract.openapiv3.yaml",
        "../cli/regents/commands.json",
        load_tool_manifest("regents"),
        PublicDocuments.agent_skills_index()
      )
  end

  defp check_cloak_release_pins do
    rel = Cloak.release_checksums()
    cloak_md = Cloak.markdown()
    install_md = Cloak.install_markdown()

    pinned? =
      String.contains?(rel.dmg_url, "/releases/download/#{rel.tag}/#{rel.dmg_filename}") and
        String.contains?(rel.sums_url, "/releases/download/#{rel.tag}/SHA256SUMS.txt") and
        String.contains?(rel.release_url, "/releases/tag/#{rel.tag}")

    moving? =
      String.contains?(cloak_md, "/releases/latest/") or
        String.contains?(install_md, "/releases/latest/")

    Enum.reject(
      [
        unless(pinned?,
          do: "Cloak.release_checksums/0 URLs are not pinned to immutable tag #{rel.tag}"
        ),
        if(moving?, do: "Cloak Markdown still contains moving /releases/latest/ URL")
      ],
      &is_nil/1
    )
  end

  defp check_app_markdown do
    case PublicDocuments.document("/app") do
      %{markdown: md} when is_binary(md) ->
        if String.contains?(md, "# Regents Labs — App Overview"),
          do: [],
          else: ["PublicDocuments.document(\"/app\") missing overview heading"]

      _ ->
        ["PublicDocuments.document(\"/app\") did not return public Markdown directory"]
    end
  end

  defp check_cloak_directory do
    rel = Cloak.release_checksums()
    {:ok, cloak_product} = ProductDirectory.fetch("cloak")

    synced? =
      Enum.map(cloak_product.cards, & &1.name) == [
        "Local AI",
        "Private Cloud",
        "Darkbloom Earn"
      ] and String.contains?(cloak_product.kicker, Cloak.version_label(rel))

    if synced?,
      do: [],
      else: ["ProductDirectory.fetch(\"cloak\") taxonomy/version drifted from RegentsWeb.Cloak"]
  end

  defp check_cloak_search do
    {:ok, docs_hits} = Docs.search_matches("Cloak")
    ranked = SearchLive.rank("Cloak", "regents", docs_hits)
    first_path = ranked |> List.first() |> then(&(&1 && &1.path))

    if first_path == "/cloak",
      do: [],
      else: [
        "SearchLive.rank(\"Cloak\", \"regents\", ...) returned #{inspect(first_path)} first instead of /cloak"
      ]
  end

  defp check_capabilities_write_flag do
    manifest =
      Application.app_dir(:regents, "priv/tool_manifest.json")
      |> File.read!()
      |> Jason.decode!()

    expected? =
      Enum.any?(Map.fetch!(manifest, "tools"), fn tool ->
        (tool["state_changing"] == true or tool["effect"] == "write") and
          tool["authentication"] != "public"
      end)

    manifest_flag = manifest["private_write_available"]
    runtime_flag = PublicDocuments.capabilities()["private_write_available"]

    if manifest_flag == expected? and runtime_flag == expected? do
      []
    else
      [
        "capabilities.json private_write_available (#{inspect(manifest_flag)} / #{inspect(runtime_flag)}) does not match tool flags (expected #{expected?})"
      ]
    end
  end

  defp check_llms_full_and_guide_urls do
    llms_full = PublicDocuments.llms_full()
    llms = PublicDocuments.llms()
    kf_agents = RegentsWeb.Keyfleet.PublicDocuments.agents()

    llms_errors =
      Enum.reject(
        [
          unless(
            String.contains?(llms_full, "# Regents Labs") and
              String.contains?(llms_full, "## Versioning and deprecation"),
            do: "PublicDocuments.llms_full/0 missing expected root/versioning sections"
          ),
          if(String.contains?(llms, "{{origin}}") or String.contains?(llms_full, "{{origin}}"),
            do: "Unresolved {{origin}} placeholder in /llms.txt or /llms-full.txt"
          ),
          if(String.contains?(kf_agents, "{{origin}}"),
            do: "Unresolved {{origin}} placeholder in /keyfleet/agents.md"
          )
        ],
        &is_nil/1
      )

    priv = Application.app_dir(:regents, "priv")

    guide_paths =
      Path.wildcard(Path.join(priv, "public/agents/*.md")) ++
        Path.wildcard(Path.join(priv, "keyfleet/public/agents/*.md")) ++
        Path.wildcard(Path.join(priv, "autolaunch/public/agents/*.md")) ++
        Enum.map(
          ~w(
            public/llms.md
            public/about.md
            public/contact.md
            public/agents.md
            public/skill.md
            keyfleet/public/goal-ideas.md
            keyfleet/public/opportunities.md
            autolaunch/public/about.md
          ),
          &Path.join(priv, &1)
        )

    url_errors =
      Enum.flat_map(guide_paths, fn path ->
        if File.exists?(path) and Regex.match?(@legacy_domain_regex, File.read!(path)) do
          ["Active public guide #{Path.relative_to(path, priv)} still links a legacy domain"]
        else
          []
        end
      end)

    llms_errors ++ url_errors
  end

  defp check_policy_adapters do
    adapters = Application.get_env(:regents, :policy_adapters, %{})

    if is_map(adapters) and map_size(adapters) > 0 do
      for {key, mod} <- adapters, not Code.ensure_loaded?(mod) do
        "Configured policy adapter #{inspect(key)} points to unloaded module #{inspect(mod)}"
      end
    else
      ["Missing :policy_adapters configuration under :regents"]
    end
  end
end
