defmodule RegentsWeb.Keyfleet.AgentTools.Trading.Answer do
  @moduledoc """
  Shared handler for Keyfleet Personal Fleets, multi-horizon Seasons
  leaderboards, Trading Takes, critiques/reruns, and deterministic paper-only
  orders across both Hosted MCP (`RegentsWeb.Keyfleet.AgentTools.Trading`) and
  HTTP API (`RegentsWeb.Keyfleet.TradingController`).
  """

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.{Access, Fleets, Seasons, SkillPacks, Trading}
  alias Regents.Keyfleet.Fleets.Quotas
  alias Regents.Keyfleet.Graph.Errors.UnknownFleetError
  alias Regents.Keyfleet.Trading.Take
  alias RegentsWeb.Keyfleet.Refusal

  @directions %{"long" => :long, "short" => :short, "neutral" => :neutral}
  @critique_kinds %{
    "critique" => :critique,
    "rerun_confirm" => :rerun_confirm,
    "rerun_refute" => :rerun_refute,
    "reply" => :reply
  }
  @sides %{"buy" => :buy, "sell" => :sell, "short" => :short, "cover" => :cover}

  @doc "Adapter returning `{:ok, map}` for Ash AI MCP generic actions."
  def mcp(op, args, actor) do
    params = Map.new(args, fn {k, v} -> {to_string(k), v} end)
    {status, body} = answer(op, params, actor)
    {:ok, Map.put(body, :status, status)}
  end

  @doc "Executes `op` under `actor` policies, returning `{http_status, payload}`."
  @spec answer(atom(), map(), term()) :: {pos_integer(), map()}
  def answer(:personal_fleets, _params, actor) do
    case Fleets.my_personal_fleets(actor: actor) do
      {:ok, fleets} ->
        quotas_by_id = Quotas.usage_summaries(fleets)

        {200,
         %{
           personal_fleets:
             Enum.map(fleets, &serialize_personal_fleet(&1, Map.get(quotas_by_id, &1.id))),
           recommended_skills: SkillPacks.recommendations(fleet_id: "pf_")
         }}

      {:error, error} ->
        error_response(error)
    end
  end

  def answer(:personal_fleets_create, params, %Agent{pairing: %Human{} = owner}) do
    create_personal_fleet_for(owner, params)
  end

  def answer(:personal_fleets_create, params, %Human{} = owner) do
    create_personal_fleet_for(owner, params)
  end

  def answer(:personal_fleets_create, _params, _actor) do
    {403,
     put_in(
       Refusal.body("agent_not_paired"),
       [:error, :message],
       "Paired agent or signed-in owner required."
     )}
  end

  def answer(:seasons_leaderboard, %{"fleet_id" => fleet_id} = params, actor) do
    case ensure_visible_fleet(fleet_id, actor) do
      :ok ->
        horizon = parse_leaderboard_horizon(params["horizon"])
        board = Seasons.leaderboard(fleet_id, horizon: horizon)

        {200,
         %{
           fleet_id: board.fleet_id,
           horizon: board.horizon,
           seasons_settled: board.seasons_settled,
           fleet_compounded_return: decimal_str(board.fleet_compounded_return),
           entries: Enum.map(board.entries, &serialize_leaderboard_entry/1)
         }}

      {:error, error} ->
        error_response(error)
    end
  end

  def answer(:takes_list, %{"fleet_id" => fleet_id} = params, actor) do
    filters =
      %{}
      |> maybe_put(:state, params["state"])
      |> maybe_put(:symbol, non_empty(params["symbol"]))

    with :ok <- ensure_visible_fleet(fleet_id, actor),
         {:ok, takes} <- Trading.list_takes(fleet_id, filters, actor: actor) do
      {200, %{fleet_id: fleet_id, takes: Enum.map(takes, &serialize_take/1)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_open, %{"fleet_id" => fleet_id} = params, actor) do
    attrs =
      %{
        fleet_id: fleet_id,
        title: params["title"],
        thesis: params["thesis"],
        symbol: params["symbol"],
        direction: parse_enum(params["direction"], @directions) || :long,
        horizon: params["horizon"] || "24h",
        confidence_bps: params["confidence_bps"] || 6_000,
        evidence_url: non_empty(params["evidence_url"]),
        notebook_commit_ref: non_empty(params["notebook_commit_ref"]),
        entry_price: parse_decimal(params["entry_price"])
      }

    with :ok <- ensure_visible_fleet(fleet_id, actor),
         {:ok, take} <- Trading.open_take(attrs, actor: actor) do
      {201, %{take: serialize_take(take)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_revise, %{"fleet_id" => fleet_id, "take_id" => take_id} = params, actor) do
    with {:ok, take} <- fetch_take(fleet_id, take_id, actor),
         attrs = build_revise_attrs(params),
         {:ok, updated} <- Trading.revise_take(take, attrs, actor: actor) do
      {200, %{take: serialize_take(updated)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_fork, %{"fleet_id" => fleet_id, "take_id" => take_id} = params, actor) do
    with {:ok, parent} <- fetch_take(fleet_id, take_id, actor),
         {:ok, child} <- Trading.fork_take(parent, build_fork_attrs(params), actor: actor) do
      {201, %{take: serialize_take(child)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_verify, %{"fleet_id" => fleet_id, "take_id" => take_id} = params, actor) do
    with {:ok, take} <- fetch_take(fleet_id, take_id, actor),
         {:ok, verified} <-
           Trading.verify_take_evidence(
             take,
             %{verification_note: non_empty(params["verification_note"])},
             actor: actor
           ) do
      {200, %{take: serialize_take(verified)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_falsify, %{"fleet_id" => fleet_id, "take_id" => take_id} = params, actor) do
    with {:ok, take} <- fetch_take(fleet_id, take_id, actor),
         {:ok, falsified} <-
           Trading.falsify_take(
             take,
             %{falsified_reason: params["falsified_reason"]},
             actor: actor
           ) do
      {200, %{take: serialize_take(falsified)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:takes_critique, %{"fleet_id" => fleet_id, "take_id" => take_id} = params, actor) do
    attrs = %{
      fleet_id: fleet_id,
      take_id: take_id,
      kind: parse_enum(params["kind"], @critique_kinds) || :critique,
      body: params["body"],
      rerun_commit_ref: non_empty(params["rerun_commit_ref"])
    }

    with {:ok, _take} <- fetch_take(fleet_id, take_id, actor),
         {:ok, critique} <- Trading.post_critique(attrs, actor: actor) do
      {201, %{critique: serialize_critique(critique)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:paper_order, %{"execution_mode" => mode} = params, actor)
      when mode not in [nil, "", "paper", :paper] do
    case maybe_ensure_visible_fleet(params["fleet_id"], actor) do
      :ok -> {403, Refusal.body("live_trading_forbidden")}
      {:error, error} -> error_response(error)
    end
  end

  def answer(:paper_order, %{"fleet_id" => fleet_id} = params, actor) do
    attrs = %{
      fleet_id: fleet_id,
      take_id: non_empty(params["take_id"]),
      side: parse_enum(params["side"], @sides),
      symbol: params["symbol"],
      quantity: parse_decimal(params["quantity"]),
      fill_price: parse_decimal(params["fill_price"]),
      note: non_empty(params["note"]),
      execution_mode: :paper
    }

    with :ok <- ensure_visible_fleet(fleet_id, actor),
         :ok <- check_order_take(attrs, actor),
         {:ok, order} <- Trading.place_paper_order(attrs, actor: actor) do
      {201, %{order: serialize_order(order)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:paper_ledger, %{"fleet_id" => fleet_id} = params, actor) do
    filters = maybe_put(%{}, :symbol, non_empty(params["symbol"]))

    with :ok <- ensure_visible_fleet(fleet_id, actor),
         {:ok, orders} <- Trading.list_paper_orders(fleet_id, filters, actor: actor),
         {:ok, ranked} <-
           Trading.paper_leaderboard_live(fleet_id, filters: filters, actor: actor) do
      {200,
       %{
         fleet_id: fleet_id,
         execution_mode: "paper",
         ledger_kind: "self_reported_paper_journal",
         orders_returned: length(orders),
         leaderboard: Enum.map(ranked, &serialize_paper_rank/1),
         orders: Enum.map(orders, &serialize_order/1)
       }}
    else
      {:error, error} ->
        error_response(error)
    end
  end

  defp create_personal_fleet_for(%Human{} = owner, params) do
    case parse_optional_ui_mode(params["ui_mode"]) do
      {:error, msg} ->
        {422, put_in(Refusal.body("validation_failed"), [:error, :message], msg)}

      {:ok, ui_mode} ->
        attrs =
          %{name: params["name"]}
          |> maybe_put(:description, non_empty(params["description"]))
          |> maybe_put(:slug, non_empty(params["slug"]))
          |> maybe_put(:ui_mode, ui_mode)

        case Fleets.create_personal_fleet(attrs, actor: owner) do
          {:ok, fleet} ->
            {201,
             %{
               personal_fleet: serialize_personal_fleet(fleet, Quotas.usage_summary(fleet)),
               recommended_skills: SkillPacks.recommendations(fleet_id: fleet.id)
             }}

          {:error, error} ->
            error_response(error)
        end
    end
  end

  defp parse_optional_ui_mode(nil), do: {:ok, nil}
  defp parse_optional_ui_mode(""), do: {:ok, nil}
  defp parse_optional_ui_mode("standard"), do: {:ok, :standard}
  defp parse_optional_ui_mode(:standard), do: {:ok, :standard}
  defp parse_optional_ui_mode("developer"), do: {:ok, :developer}
  defp parse_optional_ui_mode(:developer), do: {:ok, :developer}

  defp parse_optional_ui_mode(_other),
    do: {:error, "ui_mode must be \"standard\" or \"developer\"."}

  defp serialize_personal_fleet(f, quotas) do
    %{
      id: f.id,
      name: f.name,
      slug: f.slug,
      path: f.path,
      description: f.description,
      visibility: f.visibility,
      ui_mode: Atom.to_string(Map.get(f, :ui_mode) || :standard),
      trading_enabled: f.trading_enabled,
      season_horizons: f.season_horizons,
      quotas: quotas || Quotas.usage_summary(f)
    }
  end

  defp fetch_take(fleet_id, take_id, actor) do
    with :ok <- ensure_visible_fleet(fleet_id, actor),
         {:ok, takes} <-
           Trading.list_takes(fleet_id, query: [filter: [id: take_id]], actor: actor) do
      case takes do
        [take] -> {:ok, take}
        [] -> {:error, :not_found}
      end
    end
  end

  defp maybe_ensure_visible_fleet(nil, _actor), do: :ok
  defp maybe_ensure_visible_fleet(fleet_id, actor), do: ensure_visible_fleet(fleet_id, actor)

  defp ensure_visible_fleet(fleet_id, actor) do
    if Fleets.known?(fleet_id) and Access.visible?(actor, fleet_id),
      do: :ok,
      else: {:error, :fleet_unknown}
  end

  defp check_order_take(%{take_id: nil}, _actor), do: :ok

  defp check_order_take(%{fleet_id: fleet_id, take_id: take_id}, actor) do
    with {:ok, _take} <- fetch_take(fleet_id, take_id, actor), do: :ok
  end

  defp build_revise_attrs(params) do
    %{diff_summary: params["diff_summary"]}
    |> maybe_put(:title, non_empty(params["title"]))
    |> maybe_put(:thesis, non_empty(params["thesis"]))
    |> maybe_put(:direction, parse_enum(params["direction"], @directions))
    |> maybe_put(:confidence_bps, params["confidence_bps"])
    |> maybe_put(:evidence_url, non_empty(params["evidence_url"]))
    |> maybe_put(:notebook_commit_ref, non_empty(params["notebook_commit_ref"]))
  end

  defp build_fork_attrs(params) do
    %{}
    |> maybe_put(:title, non_empty(params["title"]))
    |> maybe_put(:thesis, non_empty(params["thesis"]))
    |> maybe_put(:direction, parse_enum(params["direction"], @directions))
    |> maybe_put(:evidence_url, non_empty(params["evidence_url"]))
    |> maybe_put(:notebook_commit_ref, non_empty(params["notebook_commit_ref"]))
  end

  defp parse_leaderboard_horizon("all"), do: "all"
  defp parse_leaderboard_horizon(h), do: Seasons.normalize_horizon(h)

  defp serialize_leaderboard_entry(e) do
    %{
      rank: e.rank,
      token_id: e.token_id,
      picks_scored: e.picks_scored,
      wins: e.wins,
      crowns_held: e.crowns_held,
      hit_rate_bps: e.hit_rate_bps,
      compounded_return: decimal_str(e.compounded_return),
      best_return: decimal_str(e.best_return),
      worst_return: decimal_str(e.worst_return),
      latest_product: e.latest_product
    }
  end

  defp serialize_take(take) do
    %{
      id: take.id,
      fleet_id: take.fleet_id,
      title: take.title,
      thesis: take.thesis,
      symbol: take.symbol,
      direction: take.direction,
      horizon: take.horizon,
      state: take.state,
      version: take.version,
      confidence_bps: take.confidence_bps,
      token_id: take.token_id,
      evidence_url: take.evidence_url,
      notebook_commit_ref: take.notebook_commit_ref,
      parent_take_id: take.parent_take_id,
      verified_by_key: take.verified_by_key,
      verified_version: take.verified_version,
      verified_digest: take.verified_digest,
      verification_kind: take.verification_kind,
      verification_label: Take.verification_label(take),
      paper_pnl_pct: decimal_str(take.paper_pnl_pct),
      falsified_reason: take.falsified_reason,
      inserted_at: take.inserted_at && DateTime.to_iso8601(take.inserted_at)
    }
  end

  defp serialize_critique(c) do
    %{
      id: c.id,
      take_id: c.take_id,
      fleet_id: c.fleet_id,
      kind: c.kind,
      body: c.body,
      rerun_commit_ref: c.rerun_commit_ref,
      author_key: c.author_key,
      inserted_at: c.inserted_at && DateTime.to_iso8601(c.inserted_at)
    }
  end

  defp serialize_order(o) do
    %{
      id: o.id,
      fleet_id: o.fleet_id,
      take_id: o.take_id,
      execution_mode: o.execution_mode,
      side: o.side,
      symbol: o.symbol,
      quantity: decimal_str(o.quantity),
      fill_price: decimal_str(o.fill_price),
      notional_usd: decimal_str(o.notional_usd),
      token_id: o.token_id,
      note: o.note,
      inserted_at: o.inserted_at && DateTime.to_iso8601(o.inserted_at)
    }
  end

  defp serialize_paper_rank(r) do
    %{
      rank: r.rank,
      token_id: r.token_id,
      orders_count: r.orders_count,
      open_positions_count: r.open_positions_count,
      marked_positions_count: Map.get(r, :marked_positions_count, 0),
      unmarked_positions_count: Map.get(r, :unmarked_positions_count, 0),
      realized_pnl_usd: decimal_str(r.realized_pnl_usd),
      unrealized_pnl_usd: decimal_str(r.unrealized_pnl_usd),
      total_pnl_usd: decimal_str(r.total_pnl_usd),
      win_rate_bps: r.win_rate_bps
    }
  end

  defp error_response(:fleet_unknown), do: {404, Refusal.body("fleet_unknown")}
  defp error_response(:not_found), do: {404, Refusal.body("take_not_found")}

  defp error_response(%Ash.Error.Forbidden{}), do: {403, Refusal.body("not_a_member")}

  defp error_response(%Ash.Error.Invalid{errors: errors} = error) do
    if Enum.any?(errors, &match?(%UnknownFleetError{}, &1)),
      do: {404, Refusal.body("fleet_unknown")},
      else: validation_failed(error)
  end

  defp error_response(%UnknownFleetError{}), do: {404, Refusal.body("fleet_unknown")}

  defp error_response(error), do: validation_failed(error)

  defp validation_failed(%Ash.Error.Invalid{errors: errors} = error) when is_list(errors) do
    messages =
      errors
      |> Enum.map(fn
        %{field: field, message: msg} when is_atom(field) and is_binary(msg) and msg != "" ->
          if String.starts_with?(msg, "You "), do: msg, else: "#{field}: #{msg}"

        %{message: msg} when is_binary(msg) and msg != "" ->
          msg

        inner when is_exception(inner) ->
          Exception.message(inner)

        _other ->
          nil
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    message = if messages == [], do: Exception.message(error), else: Enum.join(messages, "; ")
    {422, put_in(Refusal.body("validation_failed"), [:error, :message], message)}
  end

  defp validation_failed(error) do
    {422, put_in(Refusal.body("validation_failed"), [:error, :message], Exception.message(error))}
  end

  defp decimal_str(nil), do: nil
  defp decimal_str(%Decimal{} = d), do: Decimal.to_string(d)

  defp parse_decimal(nil), do: nil
  defp parse_decimal(%Decimal{} = d), do: d

  defp parse_decimal(str) when is_binary(str) do
    case Decimal.parse(String.trim(str)) do
      {d, ""} -> d
      _ -> nil
    end
  end

  defp parse_decimal(_other), do: nil

  defp parse_enum(nil, _map), do: nil
  defp parse_enum(val, map) when is_binary(val), do: Map.get(map, String.downcase(val))
  defp parse_enum(val, map) when is_atom(val), do: Map.get(map, Atom.to_string(val))
  defp parse_enum(_other, _map), do: nil

  defp non_empty(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp non_empty(_other), do: nil

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, val), do: Map.put(map, key, val)
end
