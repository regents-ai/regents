defmodule Regents.Techtree.Billing.SelfServe do
  @moduledoc """
  Canonical offer catalog, pricing, COGS ceilings, and default-closed
  auto-release policy for self-serve 3-rail Techtree Uplift (`:skills`,
  `:environments`, and `:evals` Personal Agent Setup Judgment).

  Strictly separates buyer price (`accepted_max_cents`, `diagnostic_fee_cents`)
  from internal factory COGS ceilings (`cogs_cap_cents`), and keeps
  auto-release default-closed (`TECHTREE_AUTO_RELEASE_OFFERS=""`).
  """

  alias Regents.Techtree.Factory.{AdoptionGate, SkillsX402Promo}

  @skills_offer "skills-pilot-x402-v1"
  @environments_offer "environments-uplift-v1"
  @agent_bench_offer "personal-agent-bench-v1"
  @trace_autofa_offer "trace-autofa-v1"
  @codebase_rl_offer "codebase-rl-v1"
  @default_envs_price_cents 1_000
  @default_envs_diagnostic_fee_cents 0
  @default_envs_cogs_cap_cents 7_500
  @max_envs_cogs_cap_cents 7_500
  @default_envs_max_slots 20
  @default_agent_bench_price_cents 50
  @default_agent_bench_diagnostic_fee_cents 0
  @default_agent_bench_cogs_cap_cents 200
  @max_agent_bench_cogs_cap_cents 500
  @default_agent_bench_max_slots 500
  @default_trace_autofa_price_cents 100
  @default_trace_autofa_discover_price_cents 500
  @default_trace_autofa_diagnostic_fee_cents 0
  @default_trace_autofa_cogs_cap_cents 500
  @max_trace_autofa_cogs_cap_cents 2_000
  @default_trace_autofa_max_slots 500
  @default_codebase_rl_price_cents 9_900
  @default_codebase_rl_moe_price_cents 29_900
  @default_codebase_rl_diagnostic_fee_cents 4_900
  @default_codebase_rl_cogs_cap_cents 2_500
  @default_codebase_rl_moe_cogs_cap_cents 5_000
  @max_codebase_rl_cogs_cap_cents 10_000
  @default_codebase_rl_max_slots 20

  @type lane :: :skills | :environments | :evals | :trace_autofa | :codebase_rl

  @doc "Maps a self-serve catalog lane to its canonical Postgres `Order.lane`."
  @spec db_lane(lane()) :: :skills | :environments | :evals | :models
  def db_lane(:trace_autofa), do: :evals
  def db_lane(:codebase_rl), do: :models
  def db_lane(lane) when lane in [:skills, :environments, :evals], do: lane

  @doc "Canonical self-serve offer ID for a lane."
  @spec offer_for_lane(lane()) :: String.t()
  def offer_for_lane(:skills), do: @skills_offer
  def offer_for_lane(:environments), do: @environments_offer
  def offer_for_lane(:evals), do: @agent_bench_offer
  def offer_for_lane(:trace_autofa), do: @trace_autofa_offer
  def offer_for_lane(:codebase_rl), do: @codebase_rl_offer

  @doc "All canonical self-serve offer IDs."
  @spec offers() :: [String.t()]
  def offers,
    do: [
      @skills_offer,
      @environments_offer,
      @agent_bench_offer,
      @trace_autofa_offer,
      @codebase_rl_offer
    ]

  @doc "Whether `offer` is a canonical self-serve 3-rail uplift offer."
  @spec self_serve_offer?(term()) :: boolean()
  def self_serve_offer?(offer)
      when offer in [
             @skills_offer,
             @environments_offer,
             @agent_bench_offer,
             @trace_autofa_offer,
             @codebase_rl_offer
           ],
      do: true

  def self_serve_offer?(_), do: false

  @doc "Returns the lane atom for a self-serve offer ID."
  @spec lane_for_offer(String.t()) :: lane() | nil
  def lane_for_offer(@skills_offer), do: :skills
  def lane_for_offer(@environments_offer), do: :environments
  def lane_for_offer(@agent_bench_offer), do: :evals
  def lane_for_offer(@trace_autofa_offer), do: :trace_autofa
  def lane_for_offer(@codebase_rl_offer), do: :codebase_rl
  def lane_for_offer(_), do: nil

  @doc "Buyer price in USD cents for a self-serve lane."
  @spec price_cents(lane()) :: pos_integer()
  def price_cents(:skills), do: SkillsX402Promo.price_cents()

  def price_cents(:environments) do
    case Application.get_env(
           :regents,
           :techtree_envs_uplift_price_cents,
           @default_envs_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 89_900 -> cents
      _ -> @default_envs_price_cents
    end
  end

  def price_cents(:evals) do
    case Application.get_env(
           :regents,
           :techtree_agent_bench_price_cents,
           @default_agent_bench_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 5_000 -> cents
      _ -> @default_agent_bench_price_cents
    end
  end

  def price_cents(:trace_autofa) do
    case Application.get_env(
           :regents,
           :techtree_trace_autofa_price_cents,
           @default_trace_autofa_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 5_000 -> cents
      _ -> @default_trace_autofa_price_cents
    end
  end

  def price_cents(:codebase_rl) do
    case Application.get_env(
           :regents,
           :techtree_codebase_rl_price_cents,
           @default_codebase_rl_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 149_000 -> cents
      _ -> @default_codebase_rl_price_cents
    end
  end

  @doc "Buyer price in USD cents for a lane and optional mode (e.g. `adoption_gate` `$1–$5` tiers, `discover` for `trace-autofa-v1`, or `moe` for `codebase-rl-v1`)."
  @spec price_cents_for_mode(lane(), String.t() | nil) :: pos_integer()
  def price_cents_for_mode(:skills, mode)
      when mode in [
             "adoption_gate",
             "adoption_gate:standard",
             "adoption_gate_extended",
             "adoption_gate:extended",
             "adoption_gate_deep",
             "adoption_gate:deep",
             "standard",
             "extended",
             "deep"
           ] do
    AdoptionGate.price_cents_for_tier(mode)
  end

  def price_cents_for_mode(:trace_autofa, "discover") do
    case Application.get_env(
           :regents,
           :techtree_trace_autofa_discover_price_cents,
           @default_trace_autofa_discover_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 5_000 -> cents
      _ -> @default_trace_autofa_discover_price_cents
    end
  end

  def price_cents_for_mode(:codebase_rl, "moe") do
    case Application.get_env(
           :regents,
           :techtree_codebase_rl_moe_price_cents,
           @default_codebase_rl_moe_price_cents
         ) do
      cents when is_integer(cents) and cents >= 1 and cents <= 299_000 -> cents
      _ -> @default_codebase_rl_moe_price_cents
    end
  end

  def price_cents_for_mode(lane, _mode), do: price_cents(lane)

  @doc "Diagnostic fee in USD cents for a self-serve lane (clamped to `0..price_cents(lane)`)."
  @spec diagnostic_fee_cents(lane()) :: non_neg_integer()
  def diagnostic_fee_cents(:skills), do: SkillsX402Promo.diagnostic_fee_cents()

  def diagnostic_fee_cents(:environments) do
    price = price_cents(:environments)

    raw =
      Application.get_env(
        :regents,
        :techtree_envs_uplift_diagnostic_fee_cents,
        @default_envs_diagnostic_fee_cents
      )

    case raw do
      fee when is_integer(fee) and fee >= 0 -> min(fee, price)
      _ -> min(@default_envs_diagnostic_fee_cents, price)
    end
  end

  def diagnostic_fee_cents(:evals) do
    price = price_cents(:evals)

    raw =
      Application.get_env(
        :regents,
        :techtree_agent_bench_diagnostic_fee_cents,
        @default_agent_bench_diagnostic_fee_cents
      )

    case raw do
      fee when is_integer(fee) and fee >= 0 -> min(fee, price)
      _ -> min(@default_agent_bench_diagnostic_fee_cents, price)
    end
  end

  def diagnostic_fee_cents(:trace_autofa) do
    price = price_cents(:trace_autofa)

    raw =
      Application.get_env(
        :regents,
        :techtree_trace_autofa_diagnostic_fee_cents,
        @default_trace_autofa_diagnostic_fee_cents
      )

    case raw do
      fee when is_integer(fee) and fee >= 0 -> min(fee, price)
      _ -> min(@default_trace_autofa_diagnostic_fee_cents, price)
    end
  end

  def diagnostic_fee_cents(:codebase_rl) do
    price = price_cents(:codebase_rl)

    raw =
      Application.get_env(
        :regents,
        :techtree_codebase_rl_diagnostic_fee_cents,
        @default_codebase_rl_diagnostic_fee_cents
      )

    case raw do
      fee when is_integer(fee) and fee >= 0 -> min(fee, price)
      _ -> min(@default_codebase_rl_diagnostic_fee_cents, price)
    end
  end

  @doc "Internal factory COGS cap in USD cents (never exposed in public responses)."
  @spec cogs_cap_cents(lane()) :: pos_integer()
  def cogs_cap_cents(:skills), do: SkillsX402Promo.cogs_cap_cents()

  def cogs_cap_cents(:environments) do
    case Application.get_env(
           :regents,
           :techtree_envs_uplift_cogs_cap_cents,
           @default_envs_cogs_cap_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_envs_cogs_cap_cents -> cap
      _ -> @default_envs_cogs_cap_cents
    end
  end

  def cogs_cap_cents(:evals) do
    case Application.get_env(
           :regents,
           :techtree_agent_bench_cogs_cap_cents,
           @default_agent_bench_cogs_cap_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_agent_bench_cogs_cap_cents -> cap
      _ -> @default_agent_bench_cogs_cap_cents
    end
  end

  def cogs_cap_cents(:trace_autofa) do
    case Application.get_env(
           :regents,
           :techtree_trace_autofa_cogs_cap_cents,
           @default_trace_autofa_cogs_cap_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_trace_autofa_cogs_cap_cents -> cap
      _ -> @default_trace_autofa_cogs_cap_cents
    end
  end

  def cogs_cap_cents(:codebase_rl) do
    case Application.get_env(
           :regents,
           :techtree_codebase_rl_cogs_cap_cents,
           @default_codebase_rl_cogs_cap_cents
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= @max_codebase_rl_cogs_cap_cents -> cap
      _ -> @default_codebase_rl_cogs_cap_cents
    end
  end

  @doc "Internal factory COGS cap for a lane and mode (never exposed publicly)."
  @spec cogs_cap_cents_for_mode(lane(), String.t() | nil) :: pos_integer()
  def cogs_cap_cents_for_mode(:skills, mode)
      when mode in [
             "adoption_gate",
             "adoption_gate:standard",
             "adoption_gate_extended",
             "adoption_gate:extended",
             "adoption_gate_deep",
             "adoption_gate:deep",
             "standard",
             "extended",
             "deep"
           ] do
    AdoptionGate.cogs_cap_cents_for_tier(mode)
  end

  def cogs_cap_cents_for_mode(:trace_autofa, "discover"), do: @max_trace_autofa_cogs_cap_cents

  def cogs_cap_cents_for_mode(:codebase_rl, "moe"), do: @default_codebase_rl_moe_cogs_cap_cents
  def cogs_cap_cents_for_mode(lane, _mode), do: cogs_cap_cents(lane)

  @doc "Hard maximum internal COGS limit in USD cents."
  @spec max_cogs_cap_cents(lane()) :: pos_integer()
  def max_cogs_cap_cents(:skills), do: SkillsX402Promo.max_cogs_cap_cents()
  def max_cogs_cap_cents(:environments), do: @max_envs_cogs_cap_cents
  def max_cogs_cap_cents(:evals), do: @max_agent_bench_cogs_cap_cents
  def max_cogs_cap_cents(:trace_autofa), do: @max_trace_autofa_cogs_cap_cents
  def max_cogs_cap_cents(:codebase_rl), do: @max_codebase_rl_cogs_cap_cents

  @doc "Maximum concurrent/completed self-serve slots for a lane."
  @spec max_slots(lane()) :: non_neg_integer()
  def max_slots(:skills), do: SkillsX402Promo.max_slots()

  def max_slots(:environments) do
    case Application.get_env(
           :regents,
           :techtree_envs_uplift_max_slots,
           @default_envs_max_slots
         ) do
      n when is_integer(n) and n >= 0 and n <= 10_000 -> n
      _ -> @default_envs_max_slots
    end
  end

  def max_slots(:evals) do
    case Application.get_env(
           :regents,
           :techtree_agent_bench_max_slots,
           @default_agent_bench_max_slots
         ) do
      n when is_integer(n) and n >= 0 and n <= 100_000 -> n
      _ -> @default_agent_bench_max_slots
    end
  end

  def max_slots(:trace_autofa) do
    case Application.get_env(
           :regents,
           :techtree_trace_autofa_max_slots,
           @default_trace_autofa_max_slots
         ) do
      n when is_integer(n) and n >= 0 and n <= 100_000 -> n
      _ -> @default_trace_autofa_max_slots
    end
  end

  def max_slots(:codebase_rl) do
    case Application.get_env(
           :regents,
           :techtree_codebase_rl_max_slots,
           @default_codebase_rl_max_slots
         ) do
      n when is_integer(n) and n >= 0 and n <= 10_000 -> n
      _ -> @default_codebase_rl_max_slots
    end
  end

  @doc "Campaign-level aggregate internal COGS ceiling for a self-serve lane."
  @spec campaign_cogs_ceiling_cents(lane()) :: pos_integer()
  def campaign_cogs_ceiling_cents(:skills), do: SkillsX402Promo.campaign_cogs_ceiling_cents()

  def campaign_cogs_ceiling_cents(:environments) do
    case Application.get_env(:regents, :techtree_envs_uplift_campaign_cogs_ceiling_cents, 150_000) do
      cap when is_integer(cap) and cap >= 1 and cap <= 2_000_000 -> cap
      _ -> 150_000
    end
  end

  def campaign_cogs_ceiling_cents(:evals) do
    case Application.get_env(:regents, :techtree_agent_bench_campaign_cogs_ceiling_cents, 50_000) do
      cap when is_integer(cap) and cap >= 1 and cap <= 2_000_000 -> cap
      _ -> 50_000
    end
  end

  def campaign_cogs_ceiling_cents(:trace_autofa) do
    case Application.get_env(
           :regents,
           :techtree_trace_autofa_campaign_cogs_ceiling_cents,
           100_000
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= 2_000_000 -> cap
      _ -> 100_000
    end
  end

  def campaign_cogs_ceiling_cents(:codebase_rl) do
    case Application.get_env(
           :regents,
           :techtree_codebase_rl_campaign_cogs_ceiling_cents,
           200_000
         ) do
      cap when is_integer(cap) and cap >= 1 and cap <= 5_000_000 -> cap
      _ -> 200_000
    end
  end

  @doc """
  Allowlisted offer SKUs permitted to auto-release from `:review` to `:delivered`.
  Defaults strictly closed (`[]`).

  Reads `:techtree_auto_release_offers` (populated from
  `TECHTREE_AUTO_RELEASE_OFFERS`), plus honors legacy
  `TECHTREE_SKILLS_X402_AUTO_RELEASE=true` for `"skills-pilot-x402-v1"` only
  when `:techtree_auto_release_offers` is unset.
  """
  @spec auto_release_offers() :: [String.t()]
  def auto_release_offers do
    configured =
      case Application.fetch_env(:regents, :techtree_auto_release_offers) do
        {:ok, list} when is_list(list) ->
          Enum.filter(list, &self_serve_offer?/1)

        {:ok, raw} when is_binary(raw) ->
          raw
          |> String.split(",", trim: true)
          |> Enum.map(&String.trim/1)
          |> Enum.filter(&self_serve_offer?/1)

        _unset ->
          if SkillsX402Promo.auto_release?(), do: [@skills_offer], else: []
      end

    Enum.uniq(configured)
  end

  @doc "Whether `offer` is currently enabled for verified system auto-release."
  @spec auto_release_enabled?(term()) :: boolean()
  def auto_release_enabled?(offer) when is_binary(offer), do: offer in auto_release_offers()
  def auto_release_enabled?(_), do: false

  @doc "Formatted USD/USDC string for a lane's current price."
  @spec price_usdc(lane(), pos_integer() | nil) :: String.t()
  def price_usdc(lane, cents \\ nil) do
    SkillsX402Promo.format_cents_usdc(cents || price_cents(lane))
  end

  @doc "Short human-readable description for x402, MPP, and Stripe Checkout."
  @spec description(lane(), pos_integer() | nil) :: String.t()
  def description(:skills, cents), do: SkillsX402Promo.description(cents || price_cents(:skills))

  def description(:environments, cents) do
    price = price_usdc(:environments, cents)

    "Techtree Environment Uplift ($#{price} across Base x402, Tempo MPP, Arc USDC, and Stripe Checkout; verifiable Harbor/OpenEnv tasks with oracle=1.0 and nop=0.0 soundness gates)"
  end

  def description(:evals, cents) do
    price = price_usdc(:evals, cents)

    "Techtree Personal Agent Setup Judgment ($#{price} across Base x402, Tempo MPP, Arc USDC, and Stripe Checkout; deterministic personal-agent-bench R1-R13 money & trust trap audit with hardened rules and Skill patch)"
  end

  def description(:trace_autofa, cents) do
    price = price_usdc(:trace_autofa, cents)

    "Techtree Automated Failure Analysis ($#{price} classify / $5.00 discover across Base x402, Tempo MPP, Arc USDC, and Stripe Checkout; powered by NVIDIA AutoFA cheating preflight, 53-leaf Model-vs-Harness-vs-Grader taxonomy, AST-audited Python detectors, and Techtree uplift routing)"
  end

  def description(:codebase_rl, cents) do
    price = price_usdc(:codebase_rl, cents)

    "Techtree Tier 1 Codebase RL ($#{price} standard 4B-14B / $299.00 MoE 30B-35B across Base x402, Tempo MPP, Arc USDC, and Stripe Checkout; Git-history Repo2RLEnv Harbor tasks, offline Docker verification, inline AutoFA + Nemotron Decision-8B anti-reward-hacking judge, async multi-turn Dr.GRPO LoRA, and unseen chronological mean@8 / pass@8 proof bundle)"
  end

  @doc "Stripe Checkout product title for a lane."
  @spec product_name(lane()) :: String.t()
  def product_name(:skills), do: "Techtree Skill Uplift"
  def product_name(:environments), do: "Techtree Environment Uplift"
  def product_name(:evals), do: "Techtree Personal Agent Setup Judgment"
  def product_name(:trace_autofa), do: "Techtree Automated Failure Analysis (AutoFA)"
  def product_name(:codebase_rl), do: "Techtree Tier 1 Codebase RL"

  @doc "Commercial terms recorded on newly created self-serve orders."
  @spec terms(lane(), pos_integer() | nil, non_neg_integer() | nil) :: String.t()
  def terms(lane, cents \\ nil, diag \\ nil)

  def terms(:skills, cents, diag),
    do:
      SkillsX402Promo.terms(
        cents || price_cents(:skills),
        if(is_nil(diag), do: diagnostic_fee_cents(:skills), else: diag)
      )

  def terms(:environments, cents, diag) do
    price = cents || price_cents(:environments)
    fee = min(if(is_nil(diag), do: diagnostic_fee_cents(:environments), else: diag), price)
    price_str = SkillsX402Promo.format_cents_usdc(price)
    refund_str = SkillsX402Promo.format_cents_usdc(max(price - fee, 0))

    if fee == 0 do
      "Prepaid self-serve Environment Uplift ($#{price_str}). Includes deterministic Harbor/OpenEnv task synthesis, oracle=1.0 and nop=0.0 soundness checks, zero-leakage split verification, and rerunnable package delivery. Insufficient-task or failed runs earn a full $#{price_str} refund."
    else
      fee_str = SkillsX402Promo.format_cents_usdc(fee)

      "Prepaid self-serve Environment Uplift ($#{price_str} maximum). An accepted verified environment costs $#{price_str}. An insufficient-task diagnostic retains $#{fee_str} and refunds $#{refund_str}. Failure before a valid report earns a full $#{price_str} refund."
    end
  end

  def terms(:evals, cents, _diag) do
    price = cents || price_cents(:evals)
    price_str = SkillsX402Promo.format_cents_usdc(price)

    "Prepaid self-serve Personal Agent Setup Judgment ($#{price_str}). Evaluates your personal agent instructions, rules, skills, and tool policy against personal-agent-bench R1-R13 money and trust traps, delivering dual scores (task completion + trusted completion), rule vulnerability matrix, public leaderboard percentile, HARDENED_RULES.md, and a ready-to-apply SKILL_PATCH.md. Failure before a valid judgment report earns a full $#{price_str} refund."
  end

  def terms(:trace_autofa, cents, _diag) do
    price = cents || price_cents(:trace_autofa)
    price_str = SkillsX402Promo.format_cents_usdc(price)

    "Prepaid self-serve Automated Failure Analysis ($#{price_str}). Runs OS-sandboxed cheating preflight, 53-leaf interaction-centric Model vs. Harness vs. Environment vs. Grader taxonomy classification, trace-only behavioral rubrics, efficiency differentials, AST-audited Python detectors, and next-lane uplift routing (powered by NVIDIA AutoFA, Apache-2.0 / CC-BY-4.0). Failure before a valid diagnosis report earns a full $#{price_str} refund."
  end

  def terms(:codebase_rl, cents, diag) do
    price = cents || price_cents(:codebase_rl)
    fee = min(if(is_nil(diag), do: diagnostic_fee_cents(:codebase_rl), else: diag), price)
    price_str = SkillsX402Promo.format_cents_usdc(price)
    fee_str = SkillsX402Promo.format_cents_usdc(fee)
    refund_str = SkillsX402Promo.format_cents_usdc(max(price - fee, 0))

    "Prepaid self-serve Tier 1 Codebase RL ($#{price_str} maximum). Converts your repository's Git history into offline Docker Harbor tasks, trains a LoRA coding specialist via async multi-turn Dr.GRPO with inline AutoFA + Nemotron Decision-8B anti-reward-hacking auditing, and tests against unseen chronological commits (mean@8 / pass@8). A verified lift keeps $#{price_str}; no verified lift delivers the diagnostic report and Harbor suite, retains $#{fee_str}, and refunds $#{refund_str}. Insufficient sound tasks (<12) or failure before a valid report earns a full $#{price_str} refund."
  end

  @doc "Public slot summary map for a lane."
  @spec slot_summary(lane(), non_neg_integer(), boolean()) :: map()
  def slot_summary(lane, used, budget_ok? \\ true)

  def slot_summary(:skills, used, budget_ok?),
    do: SkillsX402Promo.slot_summary(used, budget_ok?)

  def slot_summary(:environments, used, budget_ok?) do
    max_s = max_slots(:environments)
    remaining = if budget_ok?, do: max(max_s - used, 0), else: 0
    cents = price_cents(:environments)

    %{
      offer: @environments_offer,
      lane: "environments",
      price_usdc: SkillsX402Promo.format_cents_usdc(cents),
      diagnostic_fee_usdc: SkillsX402Promo.format_cents_usdc(diagnostic_fee_cents(:environments)),
      max_slots: max_s,
      slots_used: used,
      slots_remaining: remaining,
      open: remaining > 0
    }
  end

  def slot_summary(:evals, used, budget_ok?) do
    max_s = max_slots(:evals)
    remaining = if budget_ok?, do: max(max_s - used, 0), else: 0
    cents = price_cents(:evals)

    %{
      offer: @agent_bench_offer,
      lane: "evals",
      price_usdc: SkillsX402Promo.format_cents_usdc(cents),
      diagnostic_fee_usdc: SkillsX402Promo.format_cents_usdc(diagnostic_fee_cents(:evals)),
      max_slots: max_s,
      slots_used: used,
      slots_remaining: remaining,
      open: remaining > 0
    }
  end

  def slot_summary(:trace_autofa, used, budget_ok?) do
    max_s = max_slots(:trace_autofa)
    remaining = if budget_ok?, do: max(max_s - used, 0), else: 0
    cents = price_cents(:trace_autofa)

    %{
      offer: @trace_autofa_offer,
      lane: "evals",
      price_usdc: SkillsX402Promo.format_cents_usdc(cents),
      discover_price_usdc:
        SkillsX402Promo.format_cents_usdc(price_cents_for_mode(:trace_autofa, "discover")),
      diagnostic_fee_usdc: SkillsX402Promo.format_cents_usdc(diagnostic_fee_cents(:trace_autofa)),
      max_slots: max_s,
      slots_used: used,
      slots_remaining: remaining,
      open: remaining > 0
    }
  end

  def slot_summary(:codebase_rl, used, budget_ok?) do
    max_s = max_slots(:codebase_rl)
    remaining = if budget_ok?, do: max(max_s - used, 0), else: 0
    cents = price_cents(:codebase_rl)

    %{
      offer: @codebase_rl_offer,
      lane: "models",
      price_usdc: SkillsX402Promo.format_cents_usdc(cents),
      moe_price_usdc:
        SkillsX402Promo.format_cents_usdc(price_cents_for_mode(:codebase_rl, "moe")),
      diagnostic_fee_usdc: SkillsX402Promo.format_cents_usdc(diagnostic_fee_cents(:codebase_rl)),
      max_slots: max_s,
      slots_used: used,
      slots_remaining: remaining,
      open: remaining > 0
    }
  end
end
