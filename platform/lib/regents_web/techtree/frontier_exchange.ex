defmodule RegentsWeb.Techtree.FrontierExchange do
  @moduledoc """
  Published catalog for the Two-Sided Techtree Frontier RL Environment Exchange
  at `/techtree/environments` (`.json`, `.md`).

  Reads `priv/techtree/environments/exchange_catalog.json` at compile time via
  `@external_resource` and fails compilation if any forbidden internal cost,
  USD, or compute-unit key appears anywhere in the public catalog.
  """

  @rel_path "priv/techtree/environments/exchange_catalog.json"
  @catalog_path Application.app_dir(:regents, @rel_path)
  @external_resource @catalog_path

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

  @categories ~w(all frontier_self_play trace_refinery harness_uplift)

  @doc "Valid filter tabs on `/techtree/environments`."
  @spec categories() :: [String.t()]
  def categories, do: @categories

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

  @doc "Filter published packs by category (`all`, `frontier_self_play`, `trace_refinery`, `harness_uplift`)."
  @spec packs(String.t()) :: [map()]
  def packs("all"), do: Map.get(@decoded, "packs", [])

  def packs(category) when category in @categories do
    @decoded
    |> Map.get("packs", [])
    |> Enum.filter(&(Map.get(&1, "category") == category))
  end

  def packs(_other), do: packs("all")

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
        "| `#{p["id"]}` | #{p["title"]} | #{p["category_label"]} | #{p["frontier_band_label"]} | #{p["oracle_nop_label"]} | #{p["red_team_label"]} | #{p["formats_label"]} |"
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

    - Raw JSON catalog: [/techtree/environments.json](/techtree/environments.json)
    - Experimental Procedures Paper: [/techtree/procedures](/techtree/procedures)
    - Managed Environments Service: [/techtree/services/environments](/techtree/services/environments)
    """
  end
end
