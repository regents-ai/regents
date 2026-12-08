defmodule RegentsWeb.Keyfleet.AgentTools.Influencer.Answer do
  @moduledoc """
  Shared handler for Base (`8453`) Keyfleet v2 Influencer Fleets across HTTP API
  (`/api/v1/keyfleet/influencer*`), Hosted MCP (`/mcp` & `/mcp/keyfleet`), and
  WebMCP (`Capabilities.tools/0`).

  Provides equal-access discovery, live bonding-curve reads, exact integer
  micro-USDC buy/sell quotes, anti-spoofing + anti-slug-squatting on-chain
  registration, and deterministic unsigned Base (`8453`) transaction calldata
  preparation (zero custody, never signs or broadcasts).
  """

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Chain.NameResolver
  alias Regents.Keyfleet.{Fleets, Influencer, InfluencerCurve}
  alias Regents.Keyfleet.Fleets.Fleet

  @default_slippage_bps 200
  @max_slippage_bps 5_000
  @max_trade_amount 1_000
  @default_deadline_seconds 1_200

  @tx_actions %{
    "deploy" => :deploy,
    "buy" => :buy,
    "sell" => :sell,
    "claim" => :claim,
    "flush" => :flush
  }

  @doc "Adapter returning `{:ok, map}` for Ash AI MCP generic actions."
  @spec mcp(atom(), map(), term()) :: {:ok, map()}
  def mcp(op, args, actor) do
    params = Map.new(args, fn {k, v} -> {to_string(k), v} end)
    {status, body} = answer(op, params, actor)
    {:ok, Map.put(body, :status, status)}
  end

  @doc "Executes an Influencer Fleet operation, returning `{http_status, payload}`."
  @spec answer(atom(), map(), term()) :: {pos_integer(), map()}
  def answer(:fleets_list, _params, _actor) do
    config = Influencer.deployment_config()
    fleets = load_influencer_fleets()

    {200,
     %{
       chain_id: config.chain_id,
       factory: factory_metadata(config),
       fleets: Enum.map(fleets, &serialize_fleet/1)
     }}
  end

  def answer(:fleet_show, %{"slug" => slug} = params, actor) when is_binary(slug) do
    with {:ok, fleet} <- fetch_influencer_fleet(slug),
         {:ok, wallet} <- resolve_optional_wallet(params["wallet"], actor) do
      base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
      quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
      live_state = Influencer.live_state(fleet, wallet)

      {200,
       %{
         chain_id: Influencer.base_chain_id(),
         fleet: serialize_fleet(fleet),
         live_state: serialize_live_state(live_state, wallet),
         checkpoints: InfluencerCurve.sample_checkpoints(base_price, quad_slope)
       }}
    else
      {:error, :not_found} ->
        not_found_response(slug)

      {:error, :invalid_wallet} ->
        bad_input(
          "invalid_wallet",
          "wallet must be a 0x-prefixed EVM address, .base.eth Basename, or .eth ENS name"
        )
    end
  end

  def answer(:fleet_show, _params, _actor),
    do: bad_input("missing_slug", "slug is required")

  def answer(:quote, %{"slug" => slug} = params, _actor) when is_binary(slug) do
    with {:ok, fleet} <- fetch_influencer_fleet(slug),
         {:ok, side} <- parse_side(params["side"]),
         {:ok, amount} <- parse_trade_amount(params["amount"]) do
      base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
      quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
      live_state = Influencer.live_state(fleet, nil)

      run_curve_quote(
        fleet,
        side,
        amount,
        live_state.paid_supply,
        base_price,
        quad_slope,
        live_state.live?
      )
    else
      {:error, :not_found} ->
        not_found_response(slug)

      {:error, :invalid_side} ->
        bad_input("invalid_side", "side must be buy or sell")

      {:error, :invalid_amount} ->
        bad_input(
          "invalid_amount",
          "amount must be an integer between 1 and #{@max_trade_amount}"
        )
    end
  end

  def answer(:quote, _params, _actor),
    do: bad_input("missing_slug", "slug is required")

  def answer(:register, params, actor) when is_map(params) do
    case non_empty(params["fleet_address"]) do
      nil ->
        bad_input("missing_fleet_address", "fleet_address is required")

      fleet_address ->
        opts =
          [claimant_wallets: claimant_wallets(actor)]
          |> maybe_put_opt(:slug, non_empty(params["slug"]))
          |> maybe_put_opt(
            :forked_from_fleet_id,
            non_empty(params["forked_from_fleet_id"]) || non_empty(params["personal_fleet_slug"])
          )

        case Influencer.register_verified_fleet(fleet_address, opts) do
          {:ok, %Fleet{} = fleet} ->
            {201, %{fleet: serialize_fleet(fleet)}}

          {:error, reason} ->
            {422, %{error: format_error_code(reason), message: register_error_message(reason)}}
        end
    end
  end

  def answer(:prepare_tx, params, actor) when is_map(params) do
    case parse_tx_action(params["action"]) do
      {:ok, :deploy} -> prepare_deploy(params)
      {:ok, :buy} -> prepare_buy(params, actor)
      {:ok, :sell} -> prepare_sell(params, actor)
      {:ok, :claim} -> prepare_claim(params, actor)
      {:ok, :flush} -> prepare_flush(params)
      :error -> bad_input("invalid_action", "action must be deploy, buy, sell, claim, or flush")
    end
  end

  def answer(:prepare_tx, _params, _actor),
    do: bad_input("invalid_action", "action must be deploy, buy, sell, claim, or flush")

  defp prepare_deploy(params) do
    config = Influencer.deployment_config()
    factory_deployed? = Influencer.factory_deployed?()
    default_include_factory = factory_deployed? != true
    include_factory = parse_boolean(params["include_factory_deploy"], default_include_factory)

    with {:ok, base_price} <-
           parse_optional_int(params["base_price"], InfluencerCurve.default_base_price()),
         {:ok, quad_slope} <-
           parse_optional_int(params["quad_slope"], InfluencerCurve.default_quad_slope()),
         deploy_params = %{
           name: params["name"],
           description: params["description"] || "",
           image_link: params["image_link"] || "",
           personal_fleet_slug: params["personal_fleet_slug"] || "",
           base_price: base_price,
           quad_slope: quad_slope
         },
         {:ok, steps} <-
           Influencer.encode_deploy_steps(deploy_params, include_factory_deploy: include_factory) do
      {200,
       %{
         chain_id: config.chain_id,
         action: "deploy",
         factory_address: config.factory_address,
         factory_deployed: factory_deployed?,
         create2_deployer: config.create2_deployer,
         include_factory_deploy: include_factory,
         steps: steps
       }}
    else
      {:error, reason} ->
        bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp prepare_buy(params, actor) do
    config = Influencer.deployment_config()

    with {:ok, fleet, fleet_address} <- resolve_target_fleet(params),
         {:ok, recipient} <- resolve_required_recipient(params["recipient"], actor),
         {:ok, amount} <- parse_trade_amount(params["amount"]),
         {:ok, slippage_bps} <- parse_slippage_bps(params["slippage_bps"]),
         {:ok, deadline} <- parse_deadline(params["deadline"]),
         {:ok, max_total_cost, quote_payload} <-
           resolve_buy_bound(fleet, amount, slippage_bps, params["max_total_cost"]),
         {:ok, steps} <-
           Influencer.encode_buy_steps(fleet_address, amount, max_total_cost, recipient, deadline) do
      {200,
       %{
         chain_id: config.chain_id,
         action: "buy",
         fleet_address: fleet_address,
         usdc_address: config.usdc_address,
         amount: amount,
         recipient: recipient,
         max_total_cost: max_total_cost,
         max_total_cost_formatted: InfluencerCurve.format_usdc(max_total_cost),
         deadline: deadline,
         steps: steps,
         quote: quote_payload
       }}
    else
      {:error, :not_found} -> not_found_response(params["slug"])
      {:error, reason} -> bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp prepare_sell(params, actor) do
    config = Influencer.deployment_config()

    with {:ok, fleet, fleet_address} <- resolve_target_fleet(params),
         {:ok, recipient} <- resolve_required_recipient(params["recipient"], actor),
         {:ok, amount} <- parse_trade_amount(params["amount"]),
         {:ok, slippage_bps} <- parse_slippage_bps(params["slippage_bps"]),
         {:ok, deadline} <- parse_deadline(params["deadline"]),
         {:ok, min_net_payout, quote_payload} <-
           resolve_sell_bound(fleet, amount, slippage_bps, params["min_net_payout"]),
         {:ok, step} <-
           Influencer.encode_sell_step(fleet_address, amount, min_net_payout, recipient, deadline) do
      {200,
       %{
         chain_id: config.chain_id,
         action: "sell",
         fleet_address: fleet_address,
         amount: amount,
         recipient: recipient,
         min_net_payout: min_net_payout,
         min_net_payout_formatted: InfluencerCurve.format_usdc(min_net_payout),
         deadline: deadline,
         steps: [step],
         quote: quote_payload
       }}
    else
      {:error, :not_found} -> not_found_response(params["slug"])
      {:error, reason} -> bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp prepare_claim(params, actor) do
    with {:ok, _fleet, fleet_address} <- resolve_target_fleet(params),
         {:ok, recipient} <- resolve_required_recipient(params["recipient"], actor),
         {:ok, step} <- Influencer.encode_claim_step(fleet_address, recipient) do
      {200,
       %{
         chain_id: Influencer.base_chain_id(),
         action: "claim",
         fleet_address: fleet_address,
         recipient: recipient,
         steps: [step]
       }}
    else
      {:error, :not_found} -> not_found_response(params["slug"])
      {:error, reason} -> bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp prepare_flush(params) do
    config = Influencer.deployment_config()

    with {:ok, _fleet, fleet_address} <- resolve_target_fleet(params),
         {:ok, step} <- Influencer.encode_flush_step(fleet_address) do
      {200,
       %{
         chain_id: config.chain_id,
         action: "flush",
         fleet_address: fleet_address,
         regent_staking_address: config.regent_staking_address,
         steps: [step]
       }}
    else
      {:error, :not_found} -> not_found_response(params["slug"])
      {:error, reason} -> bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp resolve_target_fleet(params) do
    case {non_empty(params["slug"]), non_empty(params["fleet_address"])} do
      {slug, _addr} when is_binary(slug) ->
        with {:ok, fleet} <- fetch_influencer_fleet(slug) do
          {:ok, fleet, fleet.influencer_address}
        end

      {nil, addr} when is_binary(addr) ->
        case Influencer.normalize_address(addr) do
          {:ok, normalized} -> {:ok, nil, normalized}
          :error -> {:error, :invalid_address}
        end

      {nil, nil} ->
        {:error, :missing_fleet_target}
    end
  end

  defp resolve_buy_bound(_fleet, _amount, _slippage_bps, raw_max) when not is_nil(raw_max) do
    case parse_positive_int(raw_max) do
      {:ok, value} -> {:ok, value, nil}
      :error -> {:error, :invalid_max_total_cost}
    end
  end

  defp resolve_buy_bound(%Fleet{} = fleet, amount, slippage_bps, nil) do
    base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
    live_state = Influencer.live_state(fleet, nil)

    with {:ok, q} <-
           InfluencerCurve.quote_buy(live_state.paid_supply, amount, base_price, quad_slope) do
      max_total_cost =
        q.total_cost + div(q.total_cost * slippage_bps, InfluencerCurve.bps_denominator())

      {:ok, max_total_cost,
       serialize_buy_quote(
         fleet,
         amount,
         live_state.paid_supply,
         base_price,
         quad_slope,
         q,
         live_state.live?
       )}
    end
  end

  defp resolve_buy_bound(nil, _amount, _slippage_bps, nil),
    do: {:error, :missing_max_total_cost}

  defp resolve_sell_bound(_fleet, _amount, _slippage_bps, raw_min) when not is_nil(raw_min) do
    case parse_non_neg_int(raw_min) do
      {:ok, value} -> {:ok, value, nil}
      :error -> {:error, :invalid_min_net_payout}
    end
  end

  defp resolve_sell_bound(%Fleet{} = fleet, amount, slippage_bps, nil) do
    base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
    live_state = Influencer.live_state(fleet, nil)

    with {:ok, q} <-
           InfluencerCurve.quote_sell(live_state.paid_supply, amount, base_price, quad_slope) do
      min_net_payout =
        max(q.net_payout - div(q.net_payout * slippage_bps, InfluencerCurve.bps_denominator()), 0)

      {:ok, min_net_payout,
       serialize_sell_quote(
         fleet,
         amount,
         live_state.paid_supply,
         base_price,
         quad_slope,
         q,
         live_state.live?
       )}
    end
  end

  defp resolve_sell_bound(nil, _amount, _slippage_bps, nil),
    do: {:error, :missing_min_net_payout}

  defp run_curve_quote(fleet, :buy, amount, paid_supply, base_price, quad_slope, live?) do
    case InfluencerCurve.quote_buy(paid_supply, amount, base_price, quad_slope) do
      {:ok, q} ->
        {200, serialize_buy_quote(fleet, amount, paid_supply, base_price, quad_slope, q, live?)}

      {:error, reason} ->
        bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp run_curve_quote(fleet, :sell, amount, paid_supply, base_price, quad_slope, live?) do
    case InfluencerCurve.quote_sell(paid_supply, amount, base_price, quad_slope) do
      {:ok, q} ->
        {200, serialize_sell_quote(fleet, amount, paid_supply, base_price, quad_slope, q, live?)}

      {:error, reason} ->
        bad_input(format_error_code(reason), prepare_error_message(reason))
    end
  end

  defp load_influencer_fleets do
    if Regents.Runtime.repo_started?() do
      case Fleets.list_influencer_fleets(actor: %SystemActor{}) do
        {:ok, fleets} -> fleets
        _ -> []
      end
    else
      []
    end
  end

  defp fetch_influencer_fleet(slug) do
    case Fleets.get_influencer_by_slug(String.trim(slug)) do
      %Fleet{} = fleet -> {:ok, fleet}
      nil -> {:error, :not_found}
    end
  end

  defp factory_metadata(config) do
    default_base = InfluencerCurve.default_base_price()
    default_slope = InfluencerCurve.default_quad_slope()

    %{
      chain_id: config.chain_id,
      factory_address: config.factory_address,
      factory_deployed: Influencer.factory_deployed?(),
      usdc_address: config.usdc_address,
      regent_staking_address: config.regent_staking_address,
      create2_deployer: config.create2_deployer,
      factory_salt: config.factory_salt,
      init_code_hash: config.init_code_hash,
      default_base_price: default_base,
      default_base_price_formatted: InfluencerCurve.format_usdc(default_base),
      default_quad_slope: default_slope,
      default_quad_slope_formatted: InfluencerCurve.format_usdc(default_slope),
      min_base_price: InfluencerCurve.min_base_price(),
      max_base_price: InfluencerCurve.max_base_price(),
      min_quad_slope: InfluencerCurve.min_quad_slope(),
      max_quad_slope: InfluencerCurve.max_quad_slope(),
      fees_bps: %{
        creator: InfluencerCurve.creator_fee_bps(),
        holders: InfluencerCurve.holders_fee_bps(),
        stakers: InfluencerCurve.stakers_fee_bps(),
        denominator: InfluencerCurve.bps_denominator()
      }
    }
  end

  defp serialize_fleet(%Fleet{} = fleet) do
    base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()

    %{
      id: fleet.id,
      slug: fleet.slug,
      name: fleet.name,
      description: fleet.description,
      path: fleet.path,
      curve_path: "/keyfleet/influencer/#{fleet.slug}/curve",
      workspace_path: "/keyfleet/influencer/#{fleet.slug}/workspace",
      chain_id: Influencer.base_chain_id(),
      influencer_id: fleet.influencer_id,
      influencer_address: fleet.influencer_address,
      influencer_factory_address: fleet.influencer_factory_address,
      creator_address: fleet.creator_address,
      base_price: base_price,
      base_price_formatted: InfluencerCurve.format_usdc(base_price),
      quad_slope: quad_slope,
      quad_slope_formatted: InfluencerCurve.format_usdc(quad_slope),
      forked_from_fleet_id: fleet.forked_from_fleet_id
    }
  end

  defp serialize_live_state(state, wallet) do
    %{
      live: state.live?,
      paid_supply: state.paid_supply,
      total_keys: state.total_keys,
      spot_price: state.spot_price,
      spot_price_formatted: InfluencerCurve.format_usdc(state.spot_price),
      curve_reserve: state.curve_reserve,
      curve_reserve_formatted: InfluencerCurve.format_usdc(state.curve_reserve),
      stakers_fee_owed: state.stakers_fee_owed,
      stakers_fee_owed_formatted: InfluencerCurve.format_usdc(state.stakers_fee_owed),
      caller_wallet: wallet,
      caller_keys: state.keys_held,
      caller_paid_keys: state.paid_keys_held,
      caller_pending_rewards: state.pending_rewards,
      caller_pending_rewards_formatted: InfluencerCurve.format_usdc(state.pending_rewards)
    }
  end

  defp serialize_buy_quote(fleet, amount, paid_supply, base_price, quad_slope, q, live?) do
    %{
      slug: fleet.slug,
      fleet_id: fleet.id,
      influencer_address: fleet.influencer_address,
      chain_id: Influencer.base_chain_id(),
      live: live?,
      side: "buy",
      amount: amount,
      paid_supply: paid_supply,
      base_price: base_price,
      quad_slope: quad_slope,
      principal: q.principal,
      principal_formatted: InfluencerCurve.format_usdc(q.principal),
      creator_fee: q.creator_fee,
      creator_fee_formatted: InfluencerCurve.format_usdc(q.creator_fee),
      holders_fee: q.holders_fee,
      holders_fee_formatted: InfluencerCurve.format_usdc(q.holders_fee),
      stakers_fee: q.stakers_fee,
      stakers_fee_formatted: InfluencerCurve.format_usdc(q.stakers_fee),
      total_cost: q.total_cost,
      total_cost_formatted: InfluencerCurve.format_usdc(q.total_cost),
      new_spot_price: q.new_spot_price,
      new_spot_price_formatted: InfluencerCurve.format_usdc(q.new_spot_price)
    }
  end

  defp serialize_sell_quote(fleet, amount, paid_supply, base_price, quad_slope, q, live?) do
    %{
      slug: fleet.slug,
      fleet_id: fleet.id,
      influencer_address: fleet.influencer_address,
      chain_id: Influencer.base_chain_id(),
      live: live?,
      side: "sell",
      amount: amount,
      paid_supply: paid_supply,
      base_price: base_price,
      quad_slope: quad_slope,
      principal: q.principal,
      principal_formatted: InfluencerCurve.format_usdc(q.principal),
      creator_fee: q.creator_fee,
      creator_fee_formatted: InfluencerCurve.format_usdc(q.creator_fee),
      holders_fee: q.holders_fee,
      holders_fee_formatted: InfluencerCurve.format_usdc(q.holders_fee),
      stakers_fee: q.stakers_fee,
      stakers_fee_formatted: InfluencerCurve.format_usdc(q.stakers_fee),
      net_payout: q.net_payout,
      net_payout_formatted: InfluencerCurve.format_usdc(q.net_payout),
      remaining_reserve: q.remaining_reserve,
      remaining_reserve_formatted: InfluencerCurve.format_usdc(q.remaining_reserve)
    }
  end

  defp claimant_wallets(%Human{wallet_addresses: wallets}),
    do: normalize_wallets(List.wrap(wallets))

  defp claimant_wallets(%Agent{
         wallet_address: agent_wallet,
         pairing: %Human{wallet_addresses: human_wallets},
         wallet_addresses: actor_wallets
       }) do
    normalize_wallets([agent_wallet | List.wrap(human_wallets) ++ List.wrap(actor_wallets)])
  end

  defp claimant_wallets(%Agent{wallet_address: agent_wallet}),
    do: normalize_wallets([agent_wallet])

  defp claimant_wallets(_actor), do: []

  defp normalize_wallets(wallets) do
    wallets
    |> Enum.flat_map(fn wallet ->
      case Influencer.normalize_address(wallet) do
        {:ok, addr} -> [addr]
        :error -> []
      end
    end)
    |> Enum.uniq()
  end

  defp actor_primary_wallet(%Agent{wallet_address: addr}) when is_binary(addr) do
    case Influencer.normalize_address(addr) do
      {:ok, normalized} -> normalized
      :error -> nil
    end
  end

  defp actor_primary_wallet(%Human{wallet_addresses: [addr | _]}) do
    case Influencer.normalize_address(addr) do
      {:ok, normalized} -> normalized
      :error -> nil
    end
  end

  defp actor_primary_wallet(_actor), do: nil

  defp resolve_optional_wallet(raw, actor) do
    case non_empty(raw) do
      nil -> {:ok, actor_primary_wallet(actor)}
      explicit -> resolve_address_or_name(explicit, :invalid_wallet)
    end
  end

  defp resolve_required_recipient(raw, actor) do
    candidate = non_empty(raw) || actor_primary_wallet(actor)

    case resolve_address_or_name(candidate, :invalid_recipient) do
      {:ok, "0x0000000000000000000000000000000000000000"} -> {:error, :invalid_recipient}
      other -> other
    end
  end

  defp resolve_address_or_name(value, error_reason) when is_binary(value) do
    case Influencer.normalize_address(value) do
      {:ok, addr} -> {:ok, addr}
      :error -> resolve_named_address(value, error_reason)
    end
  end

  defp resolve_address_or_name(_value, error_reason), do: {:error, error_reason}

  defp resolve_named_address(value, error_reason) do
    if NameResolver.name?(value) do
      case NameResolver.resolve_address(value) do
        {:ok, addr} -> {:ok, addr}
        {:error, _} -> {:error, error_reason}
      end
    else
      {:error, error_reason}
    end
  end

  defp parse_side(nil), do: {:ok, :buy}
  defp parse_side(""), do: {:ok, :buy}

  defp parse_side(raw) when is_binary(raw) do
    case String.downcase(String.trim(raw)) do
      "buy" -> {:ok, :buy}
      "sell" -> {:ok, :sell}
      _ -> {:error, :invalid_side}
    end
  end

  defp parse_side(:buy), do: {:ok, :buy}
  defp parse_side(:sell), do: {:ok, :sell}
  defp parse_side(_other), do: {:error, :invalid_side}

  defp parse_tx_action(raw) when is_binary(raw) do
    Map.fetch(@tx_actions, String.downcase(String.trim(raw)))
  end

  defp parse_tx_action(_other), do: :error

  defp parse_trade_amount(nil), do: {:ok, 1}
  defp parse_trade_amount(""), do: {:ok, 1}

  defp parse_trade_amount(raw) do
    case parse_positive_int(raw) do
      {:ok, n} when n in 1..@max_trade_amount -> {:ok, n}
      _ -> {:error, :invalid_amount}
    end
  end

  defp parse_slippage_bps(nil), do: {:ok, @default_slippage_bps}
  defp parse_slippage_bps(""), do: {:ok, @default_slippage_bps}

  defp parse_slippage_bps(raw) do
    case parse_non_neg_int(raw) do
      {:ok, bps} when bps in 0..@max_slippage_bps -> {:ok, bps}
      _ -> {:error, :invalid_slippage_bps}
    end
  end

  defp parse_deadline(nil), do: {:ok, System.os_time(:second) + @default_deadline_seconds}
  defp parse_deadline(""), do: {:ok, System.os_time(:second) + @default_deadline_seconds}

  defp parse_deadline(raw) do
    case parse_positive_int(raw) do
      {:ok, ts} -> {:ok, ts}
      :error -> {:error, :invalid_deadline}
    end
  end

  defp parse_optional_int(nil, default), do: {:ok, default}
  defp parse_optional_int("", default), do: {:ok, default}

  defp parse_optional_int(raw, _default) do
    case parse_positive_int(raw) do
      {:ok, n} -> {:ok, n}
      :error -> {:error, :curve_out_of_bounds}
    end
  end

  defp parse_positive_int(n) when is_integer(n) and n > 0, do: {:ok, n}

  defp parse_positive_int(raw) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {n, ""} when n > 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_positive_int(_other), do: :error

  defp parse_non_neg_int(n) when is_integer(n) and n >= 0, do: {:ok, n}

  defp parse_non_neg_int(raw) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {n, ""} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_non_neg_int(_other), do: :error

  defp parse_boolean(nil, default), do: default
  defp parse_boolean(value, _default) when is_boolean(value), do: value
  defp parse_boolean("false", _default), do: false
  defp parse_boolean("true", _default), do: true
  defp parse_boolean(_other, default), do: default

  defp non_empty(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp non_empty(_other), do: nil

  defp maybe_put_opt(opts, _key, nil), do: opts
  defp maybe_put_opt(opts, key, val), do: Keyword.put(opts, key, val)

  defp not_found_response(slug),
    do: {404, %{error: "influencer_fleet_not_found", slug: slug}}

  defp bad_input(code, message), do: {422, %{error: code, message: message}}

  defp format_error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_error_code(_other), do: "verification_failed"

  defp register_error_message(:invalid_address),
    do: "fleet_address must be a valid 20-byte 0x-prefixed Base address."

  defp register_error_message(:factory_not_deployed),
    do: Influencer.error_message(:factory_not_deployed)

  defp register_error_message(:not_factory_fleet),
    do: "Contract is not registered by the pinned Base KeyfleetInfluencerFactory."

  defp register_error_message(:factory_mismatch),
    do: "Contract FACTORY() does not match the pinned Base KeyfleetInfluencerFactory."

  defp register_error_message(:rpc_unconfigured),
    do: "Base read RPC is not configured on this server."

  defp register_error_message(reason) when is_atom(reason),
    do: "Influencer Fleet verification failed (#{reason})."

  defp register_error_message(error) when is_exception(error), do: Exception.message(error)
  defp register_error_message(_other), do: "Influencer Fleet verification failed."

  defp prepare_error_message(:invalid_name), do: "name must be 1 to 100 characters."

  defp prepare_error_message(:invalid_description),
    do: "description must be at most 240 characters."

  defp prepare_error_message(:invalid_image_link),
    do: "image_link must be at most 512 characters."

  defp prepare_error_message(:invalid_personal_fleet_slug),
    do: "personal_fleet_slug must be at most 100 characters."

  defp prepare_error_message(:curve_out_of_bounds),
    do:
      "base_price must be 100,000..1,000,000,000 and quad_slope must be 100..1,000,000 micro-USDC."

  defp prepare_error_message(:missing_fleet_target),
    do: "Provide slug or fleet_address to target an Influencer Fleet."

  defp prepare_error_message(:invalid_address),
    do: "fleet_address must be a valid non-zero 0x-prefixed Base address."

  defp prepare_error_message(:invalid_recipient),
    do:
      "recipient must be a valid non-zero 0x-prefixed EVM address, .base.eth Basename, or .eth ENS name (or call with a paired wallet)."

  defp prepare_error_message(:invalid_amount),
    do: "amount must be an integer between 1 and #{@max_trade_amount}."

  defp prepare_error_message(:invalid_slippage_bps),
    do: "slippage_bps must be an integer between 0 and #{@max_slippage_bps}."

  defp prepare_error_message(:invalid_deadline),
    do: "deadline must be a positive Unix timestamp in seconds."

  defp prepare_error_message(:missing_max_total_cost),
    do: "Provide slug (for auto-quoting) or explicit max_total_cost in micro-USDC."

  defp prepare_error_message(:invalid_max_total_cost),
    do: "max_total_cost must be a positive integer in micro-USDC."

  defp prepare_error_message(:missing_min_net_payout),
    do: "Provide slug (for auto-quoting) or explicit min_net_payout in micro-USDC."

  defp prepare_error_message(:invalid_min_net_payout),
    do: "min_net_payout must be a non-negative integer in micro-USDC."

  defp prepare_error_message(:insufficient_supply),
    do: "Cannot sell more Keys than current paid_supply on the bonding curve."

  defp prepare_error_message(:max_supply_exceeded),
    do: "Purchase exceeds maximum bonding curve supply."

  defp prepare_error_message(reason), do: "Cannot prepare transaction (#{inspect(reason)})."
end
