defmodule Regents.Autolaunch.Options.Market do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.Options,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.Options.Service

  @text [trim?: false]

  actions do
    action :markets_answer, :map do
      description "List options series and offers on Base across CoveredCallsV2 and Greek."

      argument :chain_id, :integer, description: "Chain ID. Only Base (8453) is supported."

      argument :token_address, :string,
        constraints: @text,
        description: "Optional 0x underlying token address filter."

      argument :side, :string,
        constraints: @text,
        description: "Optional option side filter: call or put."

      argument :expiry_s, :integer,
        description: "Optional expiry timestamp filter (Unix seconds)."

      argument :venue, :string,
        constraints: @text,
        description: "Optional venue filter: all, greek, or covered_calls_v2."

      argument :include_retired, :boolean,
        description: "Whether to include retired-factory Greek series. Defaults to false."

      argument :cursor, :string,
        constraints: @text,
        description: "Opaque base64url pagination cursor returned by a previous call."

      argument :limit, :integer, description: "Page size from 1 to 200. Defaults to 50."

      run fn input, ctx ->
        Service.markets(input.arguments, __MODULE__.options_opts(ctx))
      end
    end

    action :preview_answer, :map do
      description "Compute a side-effect-free R1 preview for selling a call or put on Base."

      argument :intent, :string,
        allow_nil?: false,
        constraints: @text,
        description: "Strategy intent: sell_covered_call or sell_cash_secured_put."

      argument :underlying, :string,
        allow_nil?: false,
        constraints: @text,
        description: "Underlying symbol (for example cbBTC or AMZNc) or 0x token address."

      argument :amount, :string,
        allow_nil?: false,
        constraints: @text,
        description: "Underlying quantity as a positive base-10 decimal string."

      argument :strike_usdc_per_underlying, :string,
        allow_nil?: false,
        constraints: @text,
        description: "Strike price in USDC per whole underlying as a decimal string."

      argument :chain_id, :integer,
        description: "Optional chain ID. Only Base (8453) is accepted."

      argument :underlying_decimals, :integer,
        description: "Optional underlying token decimals when not resolved from loaded markets."

      argument :expiry_s, :integer, description: "Optional expiry timestamp in Unix seconds."

      argument :exercise_deadline_s, :integer,
        description: "Optional exercise deadline timestamp in Unix seconds."

      argument :redemption_fee_bps, :integer,
        description: "Optional hypothetical or observed Greek redemption fee in basis points."

      argument :venue, :string,
        constraints: @text,
        description: "Optional preferred venue: all, greek, or covered_calls_v2."

      argument :indication_per_collateral_unit, :string,
        constraints: @text,
        description: "Optional indicative rate per collateral unit (puts) or per token (calls)."

      argument :gross_premium_usdc, :string,
        constraints: @text,
        description: "Optional gross premium in USDC as a base-10 decimal string."

      argument :multiplier, :string,
        constraints: @text,
        description: "Optional contract multiplier string."

      run fn input, ctx ->
        Service.preview(input.arguments, __MODULE__.options_opts(ctx))
      end
    end

    action :positions_answer, :map do
      description "Read the signed-in account's options positions on Base."

      argument :wallet, :string,
        constraints: @text,
        description: "Optional 0x wallet address belonging to the signed-in account."

      argument :venue, :string,
        constraints: @text,
        description: "Optional venue filter: all, greek, or covered_calls_v2."

      argument :include_retired, :boolean,
        description: "Whether to retain retired-factory Greek positions. Defaults to true."

      run fn input, ctx ->
        Service.positions(ctx.actor, input.arguments, __MODULE__.options_opts(ctx))
      end
    end
  end

  def options_opts(%{source_context: %{options_opts: opts}}) when is_list(opts), do: opts
  def options_opts(_ctx), do: []

  policies do
    policy action([:markets_answer, :preview_answer, :positions_answer]) do
      forbid_unless {Regents.Autolaunch.Checks.Offered,
                     feature: Regents.Autolaunch.Options.Config}

      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    policy action(:positions_answer) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if actor_attribute_equals(:role, :agent)
    end
  end

  code_interface do
    define :options_markets,
      action: :markets_answer,
      functions: [:subject, :can, :can?, :action, :action!]

    define :options_preview,
      action: :preview_answer,
      functions: [:subject, :can, :can?, :action, :action!]

    define :options_positions,
      action: :positions_answer,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
