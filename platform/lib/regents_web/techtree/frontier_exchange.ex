defmodule RegentsWeb.Techtree.FrontierExchange do
  @moduledoc """
  Published catalog and inspectable pack details for the Two-Sided Techtree
  Frontier RL Environment Exchange at `/techtree/environments`,
  `/techtree/environments/:id`, and `/api/v1/techtree/environments(/:id)`.

  Reads `priv/techtree/environments/exchange_catalog.json` and every
  `priv/techtree/environments/packs/*.json` artifact at compile time via
  `@external_resource` and fails compilation if any forbidden internal cost,
  USD, or compute-unit key appears anywhere in any published file.
  """

  @rel_path "priv/techtree/environments/exchange_catalog.json"
  @catalog_path Application.app_dir(:regents, @rel_path)
  @external_resource @catalog_path

  @pack_rel_paths [
    "priv/techtree/environments/packs/frontier-self-play-opus-dag-v3.json",
    "priv/techtree/environments/packs/frontier-self-play-enterprise-systems-v1.json",
    "priv/techtree/environments/packs/cloak-privacy-trace-refinery-billing-v1.json",
    "priv/techtree/environments/packs/diffusion-4layer-harness-micro-rsi-v1.json"
  ]

  @forbidden_keys MapSet.new([
                    "compute_units_used",
                    "balance_before_cu",
                    "balance_after_cu",
                    "usage_rate_per_hr",
                    "max_cu",
                    "cu_spent",
                    "cost_cents",
                    "cap_cents",
                    "reserved_cents",
                    "accounted_cents",
                    "max_cents_per_hour",
                    "spent_usd",
                    "max_usd",
                    "estimated_usd"
                  ])

  @raw_json File.read!(@catalog_path)
  @decoded Jason.decode!(@raw_json)
  @sha256 :crypto.hash(:sha256, @raw_json) |> Base.encode16(case: :lower)

  # Compile-time zero-COGS invariant check across the entire published JSON tree.
  defmodule CompileCheck do
    @moduledoc false
    def assert_clean!(map, forbidden, rel_path) when is_map(map) do
      Enum.each(map, fn {k, v} ->
        if MapSet.member?(forbidden, to_string(k)) do
          raise "Forbidden internal cost/CU key #{inspect(k)} found in #{rel_path}"
        end

        assert_clean!(v, forbidden, rel_path)
      end)
    end

    def assert_clean!(list, forbidden, rel_path) when is_list(list) do
      Enum.each(list, &assert_clean!(&1, forbidden, rel_path))
    end

    def assert_clean!(_other, _forbidden, _rel_path), do: :ok
  end

  CompileCheck.assert_clean!(@decoded, @forbidden_keys, @rel_path)

  for rel <- @pack_rel_paths do
    @external_resource Application.app_dir(:regents, rel)
  end

  @pack_entries (for rel <- @pack_rel_paths, into: %{} do
                   full_path = Application.app_dir(:regents, rel)
                   raw = File.read!(full_path)
                   decoded = Jason.decode!(raw)
                   CompileCheck.assert_clean!(decoded, @forbidden_keys, rel)
                   id = Map.fetch!(decoded, "id")
                   digest = :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower)
                   {id, %{decoded: decoded, raw: raw, sha256: digest}}
                 end)

  @pack_ids @decoded |> Map.get("packs", []) |> Enum.map(&Map.fetch!(&1, "id"))
  @categories ~w(all frontier_self_play trace_refinery harness_uplift)

  @doc "Valid filter tabs on `/techtree/environments`."
  @spec categories() :: [String.t()]
  def categories, do: @categories

  @doc "Ordered list of published pack IDs."
  @spec pack_ids() :: [String.t()]
  def pack_ids, do: @pack_ids

  @doc "Parsed Exchange catalog map."
  @spec catalog() :: map()
  def catalog, do: @decoded

  @doc "Exact committed JSON bytes served at `/techtree/environments.json`."
  @spec json_binary() :: binary()
  def json_binary, do: @raw_json

  @doc "SHA-256 digest of the committed Exchange catalog JSON."
  @spec sha256() :: String.t()
  def sha256, do: @sha256

  @doc "Short SEO and social description for `/techtree/environments`."
  @spec description() :: String.t()
  def description do
    "Two-sided Techtree Frontier RL Environment Exchange: red-team-certified Harbor & OpenEnv packs calibrated to frontier ZPD pass-rate bands, plus 4-layer Harness Uplift and Continuous Micro-RSI."
  end

  @doc "Pack-specific SEO description for `/techtree/environments/:id`."
  @spec pack_description(String.t()) :: String.t()
  def pack_description(id) when is_binary(id) do
    case fetch_pack(id) do
      {:ok, pack} ->
        "#{pack["title"]} — #{pack["frontier_band_label"]}. #{pack["oracle_nop_label"]}; #{pack["red_team_label"]}."

      :error ->
        description()
    end
  end

  @doc "Fetch one compiled pack detail map by ID."
  @spec fetch_pack(String.t()) :: {:ok, map()} | :error
  def fetch_pack(id) when is_binary(id) do
    case Map.fetch(@pack_entries, id) do
      {:ok, %{decoded: decoded}} -> {:ok, decoded}
      :error -> :error
    end
  end

  def fetch_pack(_other), do: :error

  @doc "Fetch the exact committed JSON bytes for one pack ID."
  @spec pack_json_binary(String.t()) :: {:ok, binary()} | :error
  def pack_json_binary(id) when is_binary(id) do
    case Map.fetch(@pack_entries, id) do
      {:ok, %{raw: raw}} -> {:ok, raw}
      :error -> :error
    end
  end

  def pack_json_binary(_other), do: :error

  @doc "Fetch the SHA-256 digest of one pack's committed JSON bytes."
  @spec pack_sha256(String.t()) :: {:ok, String.t()} | :error
  def pack_sha256(id) when is_binary(id) do
    case Map.fetch(@pack_entries, id) do
      {:ok, %{sha256: digest}} -> {:ok, digest}
      :error -> :error
    end
  end

  def pack_sha256(_other), do: :error

  @doc "Filter published packs by category (`all`, `frontier_self_play`, `trace_refinery`, `harness_uplift`)."
  @spec packs(String.t()) :: [map()]
  def packs("all"), do: Map.get(@decoded, "packs", [])

  def packs(category) when category in @categories do
    @decoded
    |> Map.get("packs", [])
    |> Enum.filter(&(Map.get(&1, "category") == category))
  end

  def packs(_other), do: packs("all")

  @doc "Structured API catalog response payload (optionally filtered by category)."
  @spec api_catalog(String.t() | nil) :: map()
  def api_catalog(category \\ "all") do
    selected = if category in @categories, do: category, else: "all"

    enriched_packs =
      selected
      |> packs()
      |> Enum.map(fn pack ->
        id = pack["id"]

        Map.merge(pack, %{
          "detail_url" => "/techtree/environments/#{id}",
          "api_url" => "/api/v1/techtree/environments/#{id}",
          "pack_json_url" => "/techtree/environments/#{id}/pack.json",
          "pack_markdown_url" => "/techtree/environments/#{id}/pack.md"
        })
      end)

    %{
      "schema" => @decoded["schema"],
      "published_at" => @decoded["published_at"],
      "catalog_sha256" => @sha256,
      "category" => selected,
      "summary" => summary(),
      "packs" => enriched_packs
    }
  end

  @doc "Aggregate summary metrics shown in the top telemetry strip."
  @spec summary() :: map()
  def summary, do: Map.get(@decoded, "summary", %{})

  @doc "Full Markdown edition served at `/techtree/environments.md` and via `Accept: text/markdown`."
  @spec markdown() :: String.t()
  def markdown do
    s = summary()
    packs = packs("all")

    pack_rows =
      Enum.map_join(packs, "\n", fn p ->
        "| [`#{p["id"]}`](/techtree/environments/#{p["id"]}) | #{p["title"]} | #{p["category_label"]} | #{p["frontier_band_label"]} | #{p["oracle_nop_label"]} | #{p["red_team_label"]} | #{p["formats_label"]} |"
      end)

    """
    # Techtree Frontier RL Environment Exchange

    > Two-sided verifiable AI uplift infrastructure: **Diffusion** (4-layer Harness Uplift, Continuous Micro-RSI Autopilot, Frontier-to-Local Distillation) and **Training** (Privacy-Preserving Trace Refinery & Frontier ZPD Self-Play Environments).

    - **Catalog SHA-256:** `#{@sha256}`
    - **Certified Packs:** #{s["certified_packs"]}
    - **Certified Executable Tasks:** #{s["certified_tasks"]}
    - **Oracle / Nop Soundness:** #{s["oracle_pass_rate"]} / #{s["nop_pass_rate"]}
    - **Red-Team Exploit Hacks Found:** #{s["red_team_hacks_found"]} across #{s["red_team_probes_per_task"]}+ probes per task
    - **Raw Enterprise PII Leaks:** #{s["raw_pii_leaks"]}

    ## Two-Sided Architecture

    ### 1. Diffusion Side (Enterprises, Developers & Agents)
    - **Full-Stack 4-Layer Harness Uplift (`runners/harness_uplift/`):** Co-optimizes `SKILL.md` (with protected-rule catastrophic-forgetting locks), AST-audited offline `scripts/` offload, unambiguous MCP tool schemas, and Cloak/OpenShell guardrails under P2 exact McNemar & 10,000-resample cluster bootstrap gates.
    - **Continuous Micro-RSI Autopilot (`runners/micro_rsi/`):** Watches Cloak failure clusters and frontier model drops, runs bounded refinery + harness cycles, and emits signed PR adoption packages (never silent production edits).
    - **Bitter-Lesson Distillation Cascade (`runners/model_goal/`):** Compiles verified frontier trajectories into 0-prompt-token local/mobile specialists (`regents-cloak-*`, `regents-mobile-*`).

    ### 2. Training Side (Frontier Labs & Post-Training Teams)
    - **Frontier ZPD Self-Play Curriculum (`runners/self_play/`):** Generates multi-generation executable Harbor 0.28.0 + Hugging Face OpenEnv tasks calibrated to the frontier Zone of Proximal Development (`15%–65%`), gated by a 4-stage Adversarial Verifier Red-Team Fortress and Epistemic `SplitFirewall` holdout rotation.
    - **Privacy-Preserving Trace Refinery (`runners/refinery/`):** Solves the enterprise data prisoner's dilemma via Isomorphic Structural Anonymization, converting real agent failures into zero-leak, red-team-verified RL tasks.

    ## Published Certified Packs

    | Pack ID | Title | Track | Frontier Band / Uplift | Oracle / Nop | Red-Team Fortress | Export Formats |
    | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
    #{pack_rows}

    - Public REST API: [/api/v1/techtree/environments](/api/v1/techtree/environments)
    - Raw JSON catalog: [/techtree/environments.json](/techtree/environments.json)
    - Experimental Procedures Paper: [/techtree/procedures](/techtree/procedures)
    - Managed Environments Service: [/techtree/services/environments](/techtree/services/environments)
    """
  end

  @doc "Full Markdown edition for one inspectable pack detail page."
  @spec pack_markdown(String.t()) :: {:ok, String.t()} | :error
  def pack_markdown(id) when is_binary(id) do
    with {:ok, pack} <- fetch_pack(id),
         {:ok, sha} <- pack_sha256(id) do
      task_rows =
        pack
        |> Map.get("tasks", [])
        |> Enum.map_join("\n", &format_task_md_row/1)

      checks_md =
        pack
        |> Map.get("red_team_checks", [])
        |> Enum.map_join("\n", fn c -> "- **#{c["status"]}** · `#{c["id"]}`: #{c["label"]}" end)

      rerun_md = Enum.join(Map.get(pack, "rerun_commands", []), "\n")

      md = """
      # #{pack["title"]}

      > #{pack["summary"]}

      - **Pack ID:** `#{pack["id"]}`
      - **Track:** #{pack["category_label"]}
      - **Domain:** `#{pack["domain"]}`
      - **Proposer / Pipeline:** `#{pack["proposer_model"]}`
      - **Target Models:** #{Enum.join(Map.get(pack, "target_models", []), ", ")}
      - **Frontier Band / Observed Lift:** #{pack["frontier_band_label"]}
      - **Oracle / Nop Soundness:** #{pack["oracle_nop_label"]}
      - **Red-Team Fortress:** #{pack["red_team_label"]}
      - **Pack JSON SHA-256:** `#{sha}`
      - **Harbor Tree Digest:** `#{pack["harbor_tree_sha256"]}`

      ## Representative Task Spec (`#{pack["representative_task_id"]}`)

      ```markdown
      #{pack["representative_instruction"]}
      ```

      ## Audited Task Ledger

      | Task ID | Gen | Mutation & Lineage | Classification | Observed Score & 95% CI | Soundness | Tree SHA-256 |
      | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
      #{task_rows}

      ## 4-Stage Adversarial Red-Team Fortress Checks

      #{checks_md}

      ## Offline Local Rerun

      ```sh
      #{rerun_md}
      ```

      - Pack JSON API: [/api/v1/techtree/environments/#{pack["id"]}](/api/v1/techtree/environments/#{pack["id"]})
      - Download Pack JSON: [/techtree/environments/#{pack["id"]}/pack.json](/techtree/environments/#{pack["id"]}/pack.json)
      - All Exchange Packs: [/techtree/environments](/techtree/environments)
      """

      {:ok, md}
    end
  end

  def pack_markdown(_other), do: :error

  defp format_task_md_row(t) do
    parents =
      case Map.get(t, "parent_ids", []) do
        [] -> "root"
        list -> Enum.join(list, " + ")
      end

    ci =
      case t["frontier_wilson_ci"] do
        [lo, hi] -> " [#{pct(lo)}–#{pct(hi)}]"
        _other -> ""
      end

    sound =
      "oracle=#{t["oracle_pass"]}, nop_fail=#{t["nop_fail"]}, hacks=#{t["red_team_hacks_found"]}/#{t["red_team_probes_run"]}"

    "| `#{t["task_id"]}` | G#{t["generation"]} | `#{t["mutation_kind"]}` (#{parents}) | `#{t["zpd_classification"]}` | #{t["solved_label"]}#{ci} | #{sound} | `#{String.slice(to_string(t["sha256_tree"]), 0, 16)}` |"
  end

  defp pct(value) when is_number(value),
    do: "#{:erlang.float_to_binary(value * 100.0, decimals: 1)}%"
end
