defmodule RegentsWeb.Autolaunch.OptionsLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [current_human_id: 1, grouped_decimal_str: 1, present?: 1]

  alias Phoenix.LiveView.JS
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.CoveredCalls.Terms
  alias Regents.Autolaunch.Options
  alias Regents.Autolaunch.Options.{Compare, Config, Math}
  alias RegentsWeb.Autolaunch.CoveredCallsFormat, as: F
  alias RegentsWeb.Autolaunch.PublicDocuments
  alias RegentsWeb.NotFoundError

  @v2_path "/autolaunch/stock/covered-call"
  @options_path "/autolaunch/options"
  @cbbtc_address "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf"
  @usdc_decimals 6
  @valid_intents ~w(sell_covered_call sell_cash_secured_put)
  @valid_venues ~w(all covered_calls_v2 greek)
  @unavailable_statuses ~w(unavailable error offline down partial)
  @public_actor %{role: :public}
  @form_fields ~w(
    intent underlying amount strike_usdc_per_underlying expiry_s
    indication_per_collateral_unit venue redemption_fee_bps underlying_decimals
  )

  @default_form %{
    "intent" => "sell_covered_call",
    "underlying" => "",
    "amount" => "",
    "strike_usdc_per_underlying" => "",
    "expiry_s" => "",
    "indication_per_collateral_unit" => "",
    "venue" => "all",
    "redemption_fee_bps" => "",
    "underlying_decimals" => ""
  }

  @presets %{
    "walkthrough_a" => %{
      "intent" => "sell_covered_call",
      "underlying" => "AMZNc",
      "amount" => "1",
      "strike_usdc_per_underlying" => "260",
      "expiry_s" => "",
      "indication_per_collateral_unit" => "",
      "venue" => "all",
      "redemption_fee_bps" => "",
      "underlying_decimals" => ""
    },
    "walkthrough_b" => %{
      "intent" => "sell_cash_secured_put",
      "underlying" => @cbbtc_address,
      "amount" => "0.01",
      "strike_usdc_per_underlying" => "45000",
      "expiry_s" => "",
      "indication_per_collateral_unit" => "0.04",
      "venue" => "all",
      "redemption_fee_bps" => "",
      "underlying_decimals" => "8"
    }
  }

  @price_kind_by_label %{
    "indicative price" => "indicative",
    "suggested price" => "suggested",
    "funded bid" => "funded_bid",
    "listing" => "listing",
    "firm quote" => "firm_quote",
    "filled" => "filled",
    "no price" => "none"
  }

  @option_kind_labels %{
    "put" => "Put",
    "sell_cash_secured_put" => "Put",
    "call" => "Call",
    "sell_covered_call" => "Call"
  }

  @structural_differences [
    "V2 tracks balances by listing. Greek issues transferable tokens.",
    "Greek pools writer Receipts across each series. Redemption order can change your payout.",
    "V2 charges 1% on premium. Greek can charge a fee on assets redeemed.",
    "Each venue can pause activity independently. Deadlines still apply."
  ]

  @impl true
  def mount(_params, _session, socket) do
    unless Config.enabled?(), do: raise(NotFoundError)

    {:ok,
     socket
     |> assign(PublicDocuments.page(@options_path))
     |> assign(
       tab: :markets,
       greek_enabled?: Config.greek_enabled?(),
       form: with_expiry(@default_form),
       markets_state: :idle,
       markets: [],
       markets_meta: nil,
       markets_error: nil,
       markets_gen: 0,
       markets_loading_more?: false,
       markets_filter_key: nil,
       preview_state: :idle,
       preview: nil,
       preview_error: nil,
       preview_gen: 0,
       positions_state: :idle,
       positions_data: nil,
       positions_error: nil,
       positions_gen: 0,
       positions_loaded_for: nil,
       status_message: ""
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] == "positions", do: :positions, else: :markets
    form = apply_query_params(socket.assigns.form, params)
    socket = socket |> edit_form(form) |> assign(tab: tab)

    if connected?(socket) do
      {:noreply, load_connected_tab(socket, tab)}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) when tab in ~w(markets positions) do
    token = socket.assigns.form["underlying"]

    query =
      []
      |> maybe_put_query("tab", if(tab == "positions", do: "positions"))
      |> maybe_put_query("token", if(present?(token), do: String.trim(token)))

    path =
      if socket.assigns[:live_action] == :home_options,
        do: "/autolaunch/app/options",
        else: @options_path

    target =
      case query do
        [] -> path
        pairs -> path <> "?" <> URI.encode_query(pairs)
      end

    {:noreply, push_patch(socket, to: target)}
  end

  def handle_event("set_intent", %{"intent" => intent}, socket) when intent in @valid_intents do
    form = Map.put(socket.assigns.form, "intent", intent)
    form = Map.put(form, "indication_per_collateral_unit", "")

    {:noreply,
     socket |> edit_form(form) |> assign(status_message: "Selected #{intent_label(intent)}.")}
  end

  def handle_event("apply_preset", %{"preset" => key}, socket) do
    case Map.fetch(@presets, key) do
      {:ok, preset} ->
        socket =
          assign(socket, form: preset_expiry(preset, socket.assigns.markets), tab: :markets)

        {:noreply, fetch_preview(socket, false)}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event("update_form", params, socket) do
    updates = sanitize_form_updates(params)
    form = Map.merge(socket.assigns.form, updates)
    {:noreply, edit_form(socket, form)}
  end

  def handle_event("preview", params, socket) do
    form = Map.merge(socket.assigns.form, sanitize_form_updates(params))
    {:noreply, socket |> edit_form(form) |> fetch_preview(false)}
  end

  def handle_event("check_indicative", _params, socket) do
    form =
      if socket.assigns.form["venue"] == "covered_calls_v2" do
        Map.put(socket.assigns.form, "venue", "all")
      else
        socket.assigns.form
      end

    socket = assign(socket, form: form)
    {:noreply, fetch_preview(socket, true)}
  end

  def handle_event("retry_preview", _params, socket), do: {:noreply, fetch_preview(socket, false)}

  def handle_event("refresh_markets", _params, socket) do
    {:noreply, fetch_markets(socket, nil, false)}
  end

  def handle_event("load_more_markets", _params, socket) do
    case market_next_cursor(socket.assigns.markets_meta) do
      cursor when is_binary(cursor) and cursor != "" ->
        {:noreply, fetch_markets(socket, cursor, true)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("select_market", %{"index" => raw_index}, socket) do
    case parse_non_neg_int(raw_index) do
      {:ok, idx} ->
        {:noreply, prefill_from_market(socket, Enum.at(socket.assigns.markets, idx))}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event("refresh_positions", _params, socket) do
    {:noreply, fetch_positions(socket)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async(
        {:markets, gen},
        {:ok, {append?, {:ok, data}}},
        %{assigns: %{markets_gen: gen}} = socket
      ) do
    rows = List.wrap(Map.get(data, :markets))
    schedule_expiry(rows)
    markets = if append?, do: socket.assigns.markets ++ rows, else: rows
    meta = Map.drop(data, [:markets])
    msg = markets_status_text(markets, meta)

    {:noreply,
     assign(socket,
       markets_state: :ok,
       markets: markets,
       markets_meta: meta,
       markets_error: nil,
       markets_loading_more?: false,
       status_message: msg
     )}
  end

  def handle_async(
        {:markets, gen},
        {:ok, {append?, {:error, err}}},
        %{assigns: %{markets_gen: gen}} = socket
      ) do
    error = format_error(err)
    state = if append? and socket.assigns.markets != [], do: :ok, else: :error

    {:noreply,
     assign(socket,
       markets_state: state,
       markets_error: error,
       markets_loading_more?: false,
       status_message: error.message
     )}
  end

  def handle_async({:markets, gen}, {:exit, _reason}, %{assigns: %{markets_gen: gen}} = socket) do
    error = default_error("Some markets could not be loaded right now.")

    {:noreply,
     assign(socket,
       markets_state: :error,
       markets_error: error,
       markets_loading_more?: false,
       status_message: error.message
     )}
  end

  def handle_async({:markets, _stale}, _result, socket), do: {:noreply, socket}

  def handle_async(
        {:preview, gen},
        {:ok, {:ok, data}},
        %{assigns: %{preview_gen: gen}} = socket
      ) do
    label =
      case Map.get(data, :indication) do
        %{status: :available, gross_usdc_raw: gross} ->
          "Greek indicative price of #{format_usdc(gross)} before fees."

        %{status: :no_bid} ->
          "No buyer at this size."

        %{status: :unavailable} ->
          "Greek’s indicative price is unavailable."

        _ ->
          Map.get(data, :summary_text) || "Preview updated."
      end

    schedule_expiry(data.matching_offers ++ data.different_terms)

    if match?(%{indication: %{status: :available}}, data) do
      expire_at(
        data.indication.observed_at_s + Config.indicative_max_age_s(),
        {:price_expired, gen}
      )
    end

    {:noreply,
     assign(socket,
       preview_state: :ok,
       preview: data,
       preview_error: nil,
       status_message: label
     )}
  end

  def handle_async(
        {:preview, gen},
        {:ok, {:error, err}},
        %{assigns: %{preview_gen: gen}} = socket
      ) do
    error = format_error(err)

    {:noreply,
     assign(socket,
       preview_state: :error,
       preview: nil,
       preview_error: error,
       status_message: error.message
     )}
  end

  def handle_async({:preview, gen}, {:exit, _reason}, %{assigns: %{preview_gen: gen}} = socket) do
    error = default_error("Preview request could not be completed.")

    {:noreply,
     assign(socket,
       preview_state: :error,
       preview: nil,
       preview_error: error,
       status_message: error.message
     )}
  end

  def handle_async({:preview, _stale}, _result, socket), do: {:noreply, socket}

  def handle_async(
        {:positions, gen},
        {:ok, {:ok, data}},
        %{assigns: %{positions_gen: gen}} = socket
      ) do
    data = retain_unavailable_positions(data, socket.assigns.positions_data)
    count = data |> Map.get(:positions) |> List.wrap() |> length()
    warnings = data |> Map.get(:deadline_warnings) |> List.wrap() |> length()
    msg = positions_status_text(count, warnings)

    {:noreply,
     assign(socket,
       positions_state: :ok,
       positions_data: data,
       positions_error: nil,
       status_message: msg
     )}
  end

  def handle_async(
        {:positions, gen},
        {:ok, {:error, err}},
        %{assigns: %{positions_gen: gen}} = socket
      ) do
    error = format_error(err)

    {:noreply,
     assign(socket,
       positions_state: :error,
       positions_data: nil,
       positions_error: error,
       status_message: error.message
     )}
  end

  def handle_async(
        {:positions, gen},
        {:exit, _reason},
        %{assigns: %{positions_gen: gen}} = socket
      ) do
    error = default_error("Positions could not be loaded right now.")

    {:noreply,
     assign(socket,
       positions_state: :error,
       positions_data: nil,
       positions_error: error,
       status_message: error.message
     )}
  end

  def handle_async({:positions, _stale}, _result, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:price_expired, gen}, %{assigns: %{preview_gen: gen}} = socket) do
    preview = Map.put(socket.assigns.preview, :indication, %{status: :expired})

    {:noreply,
     assign(socket,
       preview: preview,
       status_message: "Price expired. Check again for a new indication."
     )}
  end

  def handle_info({:price_expired, _}, socket), do: {:noreply, socket}

  def handle_info(:expire_market_prices, socket) do
    now = System.system_time(:second)
    expire = fn rows -> Enum.map(rows, &expire_price(&1, now)) end

    preview =
      if p = socket.assigns.preview do
        p = %{
          p
          | matching_offers: expire.(p.matching_offers),
            different_terms: expire.(p.different_terms)
        }

        if is_nil(p.gross_premium_usdc_raw) and p.price_kind in ["indicative", "funded_bid"] and
             not Enum.any?(p.matching_offers, &(!&1.stale and &1.price_kind != "none")) do
          %{p | price_label: "Price expired", price_kind: "none", best_price_offer_id: nil}
        else
          p
        end
      end

    {:noreply, assign(socket, markets: expire.(socket.assigns.markets), preview: preview)}
  end

  defp schedule_expiry(rows) do
    rows
    |> Enum.map(&price_deadline/1)
    |> Enum.uniq()
    |> Enum.reject(&is_nil/1)
    |> Enum.each(&expire_at(&1, :expire_market_prices))
  end

  defp expire_at(deadline, message) do
    Process.send_after(
      self(),
      message,
      max(0, deadline * 1_000 - System.system_time(:millisecond))
    )
  end

  defp price_deadline(%{stale: true}), do: nil
  defp price_deadline(%{historical_fixture: true}), do: nil
  defp price_deadline(%{price_kind: "none"}), do: nil

  defp price_deadline(row) do
    age =
      if row.venue == "greek", do: Config.indicative_max_age_s(), else: Config.native_max_age_s()

    if time = to_unix(row.source_time), do: time + age
  end

  defp expire_price(row, now) do
    deadline = price_deadline(row)

    if is_integer(deadline) and deadline <= now do
      Map.merge(row, %{
        stale: true,
        price_kind: "none",
        price_label: "Price expired",
        indicative_bid: nil,
        indicative_ask: nil,
        indicative_gross_usdc_raw: nil
      })
    else
      row
    end
  end

  # Keep dated rows only within this LiveView and only for the same verified wallet.
  defp retain_unavailable_positions(
         %{wallet: wallet, venues: %{greek: %{status: "unavailable"}}} = data,
         %{wallet: wallet, positions: previous}
       )
       when is_binary(wallet) do
    last =
      for %{venue: "greek"} = pos <- previous,
          do: Map.merge(pos, %{last_known: true, exercise_stage: :unknown})

    %{data | positions: data.positions ++ last}
  end

  defp retain_unavailable_positions(data, _previous), do: data

  defp preset_expiry(%{"intent" => "sell_cash_secured_put"} = preset, markets) do
    now = System.system_time(:second)

    match =
      Enum.find(markets, fn row ->
        row.underlying == @cbbtc_address and row.option_type == "put" and
          row.strike_usdc_per_underlying == preset["strike_usdc_per_underlying"] and
          is_integer(row.expiry_s) and row.expiry_s > now and row.exercise_window_s == 3_600
      end)

    if match,
      do: Map.put(preset, "expiry_s", to_string(match.expiry_s)),
      else: with_expiry(preset)
  end

  defp preset_expiry(preset, _markets), do: with_expiry(preset)

  defp with_expiry(form) do
    [expiry] = Terms.expiries(System.system_time(:second), 1)
    Map.put(form, "expiry_s", Integer.to_string(expiry))
  end

  defp edit_form(socket, form) do
    before = socket.assigns.form

    if before == form do
      socket
    else
      form =
        if form["underlying"] != before["underlying"],
          do:
            Map.merge(form, %{"underlying_decimals" => "", "indication_per_collateral_unit" => ""}),
          else: form

      socket
      |> maybe_cancel_async(:preview, socket.assigns.preview_gen)
      |> assign(
        form: form,
        preview: nil,
        preview_gen: socket.assigns.preview_gen + 1,
        preview_error: nil,
        preview_state: :idle,
        status_message: ""
      )
    end
  end

  defp window_seconds(%{"intent" => "sell_cash_secured_put"}), do: 3_600
  defp window_seconds(%{"venue" => "greek"}), do: 3_600
  defp window_seconds(_form), do: Terms.exercise_window()

  defp load_connected_tab(socket, :markets) do
    key = markets_filter_key(socket.assigns.form)

    if socket.assigns.markets_state == :idle or socket.assigns.markets_filter_key != key do
      fetch_markets(socket, nil, false)
    else
      socket
    end
  end

  defp load_connected_tab(socket, :positions) do
    case current_human_id(socket.assigns[:access_context]) do
      nil ->
        assign(socket,
          positions_state: :idle,
          positions_data: nil,
          positions_error: nil,
          positions_loaded_for: nil
        )

      human_id ->
        maybe_fetch_positions(socket, human_id)
    end
  end

  defp maybe_fetch_positions(socket, human_id) do
    if socket.assigns.positions_loaded_for == human_id and
         socket.assigns.positions_state in [:loading, :ok] do
      socket
    else
      fetch_positions(socket)
    end
  end

  defp fetch_markets(socket, cursor, append?) do
    prev = socket.assigns.markets_gen
    gen = prev + 1
    params = build_markets_params(socket.assigns.form, cursor)
    key = markets_filter_key(socket.assigns.form)

    socket
    |> maybe_cancel_async(:markets, prev)
    |> assign(
      markets_gen: gen,
      markets_state: if(append?, do: socket.assigns.markets_state, else: :loading),
      markets_loading_more?: append?,
      markets_error: nil,
      markets_filter_key: key,
      status_message: if(append?, do: "Loading more markets…", else: "Loading options markets…")
    )
    |> start_async({:markets, gen}, fn ->
      {append?, Options.options_markets(params, actor: @public_actor)}
    end)
  end

  defp fetch_preview(socket, include_indicative?) do
    prev = socket.assigns.preview_gen
    gen = prev + 1
    params = build_preview_params(socket.assigns.form)
    label = if include_indicative?, do: "Checking indicative price…", else: "Loading preview…"

    socket
    |> maybe_cancel_async(:preview, prev)
    |> assign(
      preview_gen: gen,
      preview: nil,
      preview_state: :loading,
      preview_error: nil,
      status_message: label
    )
    |> start_async({:preview, gen}, fn ->
      Options.options_preview(params,
        actor: @public_actor,
        context: %{options_opts: [check_indicative: include_indicative?]}
      )
    end)
  end

  defp fetch_positions(socket) do
    case current_human_id(socket.assigns[:access_context]) do
      nil ->
        assign(socket,
          positions_state: :idle,
          positions_data: nil,
          positions_error: nil,
          positions_loaded_for: nil
        )

      human_id ->
        prev = socket.assigns.positions_gen
        gen = prev + 1
        actor = %Human{human_account_id: human_id}

        socket
        |> maybe_cancel_async(:positions, prev)
        |> assign(
          positions_gen: gen,
          positions_state: :loading,
          positions_error: nil,
          positions_loaded_for: human_id,
          positions_data:
            if(socket.assigns.positions_loaded_for == human_id, do: socket.assigns.positions_data),
          status_message: "Loading your options positions…"
        )
        |> start_async({:positions, gen}, fn ->
          Options.options_positions(%{}, actor: actor)
        end)
    end
  end

  defp maybe_cancel_async(socket, _tag, 0), do: socket
  defp maybe_cancel_async(socket, tag, gen), do: cancel_async(socket, {tag, gen})

  defp prefill_from_market(socket, nil), do: socket

  defp prefill_from_market(socket, market) do
    if retired_row?(market) do
      socket
    else
      form =
        socket.assigns.form
        |> Map.put("intent", market_intent(market))
        |> Map.put("indication_per_collateral_unit", "")
        |> Map.put("underlying", market_underlying_value(market))
        |> Map.put("strike_usdc_per_underlying", stringify_value(market_strike(market)))
        |> Map.put("expiry_s", stringify_value(Map.get(market, :expiry_s)))
        |> Map.put("underlying_decimals", stringify_value(Map.get(market, :underlying_decimals)))
        |> Map.put("venue", normalize_venue_filter(Map.get(market, :venue)))

      socket
      |> assign(
        form: form,
        status_message: "Prefilled preview form from #{market_symbol(market)}."
      )
      |> maybe_preview_selected(form)
    end
  end

  defp maybe_preview_selected(socket, form) do
    if present?(form["amount"]) and present?(form["underlying"]) and
         present?(form["strike_usdc_per_underlying"]) do
      fetch_preview(socket, false)
    else
      socket
    end
  end

  defp apply_query_params(form, params) do
    form
    |> maybe_put_param("underlying", params["token"] || params["underlying"])
    |> maybe_put_valid("intent", params["intent"], @valid_intents)
    |> maybe_put_valid("venue", params["venue"], @valid_venues)
    |> maybe_put_param("amount", params["amount"])
    |> maybe_put_param("strike_usdc_per_underlying", params["strike"])
    |> maybe_put_param("expiry_s", params["expiry_s"])
    |> maybe_put_param("indication_per_collateral_unit", params["indication_per_collateral_unit"])
    |> maybe_put_param("redemption_fee_bps", params["redemption_fee_bps"])
    |> maybe_put_param("underlying_decimals", params["underlying_decimals"])
  end

  defp sanitize_form_updates(params) do
    params
    |> Map.take(@form_fields)
    |> Map.new(fn {k, v} -> {k, if(is_binary(v), do: v, else: "")} end)
    |> maybe_clamp_field("intent", @valid_intents, "sell_covered_call")
    |> maybe_clamp_field("venue", @valid_venues, "all")
  end

  defp maybe_clamp_field(map, key, allowed, fallback) do
    case Map.fetch(map, key) do
      {:ok, val} -> if val in allowed, do: map, else: Map.put(map, key, fallback)
      :error -> map
    end
  end

  defp maybe_put_param(form, key, val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: form, else: Map.put(form, key, trimmed)
  end

  defp maybe_put_param(form, _key, _val), do: form

  defp maybe_put_valid(form, key, val, allowed) when is_binary(val) do
    if val in allowed, do: Map.put(form, key, val), else: form
  end

  defp maybe_put_valid(form, _key, _val, _allowed), do: form

  defp maybe_put_query(list, _key, nil), do: list
  defp maybe_put_query(list, key, val), do: list ++ [{key, val}]

  defp markets_filter_key(form) do
    {String.trim(form["underlying"]), form["venue"]}
  end

  defp build_markets_params(form, cursor) do
    %{}
    |> maybe_put_token_address(form["underlying"])
    |> maybe_put_venue(form["venue"])
    |> maybe_put_trimmed("cursor", cursor)
  end

  defp maybe_put_token_address(map, value) when is_binary(value) do
    trimmed = String.trim(value)

    if Regex.match?(~r/\A0x[0-9a-fA-F]{40}\z/, trimmed),
      do: Map.put(map, "token_address", trimmed),
      else: map
  end

  defp maybe_put_token_address(map, _value), do: map

  defp build_preview_params(form) do
    %{"intent" => form["intent"]}
    |> maybe_put_trimmed("underlying", form["underlying"])
    |> maybe_put_trimmed("amount", form["amount"])
    |> maybe_put_trimmed("strike_usdc_per_underlying", form["strike_usdc_per_underlying"])
    |> maybe_put_int_or_text("expiry_s", form["expiry_s"])
    |> maybe_put_trimmed(
      "indication_per_collateral_unit",
      form["indication_per_collateral_unit"]
    )
    |> maybe_put_int_or_text("redemption_fee_bps", form["redemption_fee_bps"])
    |> maybe_put_int_or_text("underlying_decimals", form["underlying_decimals"])
    |> maybe_put_venue(form["venue"])
    |> add_deadline(window_seconds(form))
  end

  defp maybe_put_trimmed(map, _key, nil), do: map

  defp maybe_put_trimmed(map, key, val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: map, else: Map.put(map, key, trimmed)
  end

  defp maybe_put_int_or_text(map, key, val) when is_binary(val) do
    trimmed = String.trim(val)

    if trimmed == "" do
      map
    else
      case Integer.parse(trimmed) do
        {int, ""} -> Map.put(map, key, int)
        _ -> Map.put(map, key, trimmed)
      end
    end
  end

  defp maybe_put_int_or_text(map, _key, _val), do: map

  defp maybe_put_venue(map, venue) when venue in ~w(covered_calls_v2 greek),
    do: Map.put(map, "venue", venue)

  defp maybe_put_venue(map, _venue), do: map

  defp add_deadline(%{"expiry_s" => exp} = params, window) when is_integer(exp),
    do: Map.put(params, "exercise_deadline_s", exp + window)

  defp add_deadline(params, _), do: params

  @impl true
  def render(assigns) do
    human_id = current_human_id(assigns[:access_context])
    assigns = assign(assigns, :human_id, human_id)

    ~H"""
    <article id="autolaunch-options" class="autolaunch-page options">
      <.options_header tab={@tab} in_home?={assigns[:live_action] == :home_options} />
      <p id="options-status" class="visually-hidden" role="status" aria-live="polite">
        {@status_message}
      </p>
      <.markets_view
        :if={@tab == :markets}
        form={@form}
        greek_enabled?={@greek_enabled?}
        markets_state={@markets_state}
        markets={@markets}
        markets_meta={@markets_meta}
        markets_error={@markets_error}
        markets_loading_more?={@markets_loading_more?}
        preview_state={@preview_state}
        preview={@preview}
        preview_error={@preview_error}
      />
      <.positions_view
        :if={@tab == :positions}
        human_id={@human_id}
        positions_state={@positions_state}
        positions_data={@positions_data}
        positions_error={@positions_error}
      />
    </article>
    """
  end

  attr :tab, :atom, required: true

  attr :in_home?, :boolean, required: true

  defp options_header(assigns) do
    ~H"""
    <header class="options__header">
      <div class="options__intro">
        <h2 :if={@in_home?}>Options</h2>
        <h1 :if={!@in_home?}>Options</h1>
        <p class="options__subtitle">
          Compare covered calls and cash-secured puts on Base. See what you’d lock
          and when you’d need to act. You can preview terms without a wallet.
        </p>
      </div>
      <div :if={!@in_home?} class="options__header-actions">
        <.link navigate="/autolaunch/stock/covered-call" class="rg-button rg-button--secondary">
          Open Covered Calls V2
        </.link>
      </div>
    </header>
    <nav id="options-tabs" class="autolaunch-tabs options__tabs" aria-label="Options views">
      <button
        id="options-tab-markets"
        type="button"
        phx-click="switch_tab"
        phx-value-tab="markets"
        aria-pressed={to_string(@tab == :markets)}
      >
        Markets
      </button>
      <button
        id="options-tab-positions"
        type="button"
        phx-click="switch_tab"
        phx-value-tab="positions"
        aria-pressed={to_string(@tab == :positions)}
      >
        My positions
      </button>
    </nav>
    """
  end

  attr :form, :map, required: true
  attr :greek_enabled?, :boolean, required: true
  attr :markets_state, :atom, required: true
  attr :markets, :list, required: true
  attr :markets_meta, :map, default: nil
  attr :markets_error, :map, default: nil
  attr :markets_loading_more?, :boolean, required: true
  attr :preview_state, :atom, required: true
  attr :preview, :map, default: nil
  attr :preview_error, :map, default: nil

  defp markets_view(assigns) do
    assigns =
      assign(assigns,
        unavailable: unavailable_venues(assigns.markets_meta),
        degraded?: degraded_payload?(assigns.markets_meta),
        quotable_assets: quotable_assets(assigns.markets_meta)
      )

    ~H"""
    <div id="options-markets-view" class="options__view">
      <.unavailable_banner
        :if={@degraded?}
        id="options-markets-unavailable"
        venues={@unavailable}
        retry_event="refresh_markets"
      />
      <.error_banner
        :if={@markets_error}
        id="options-markets-error"
        error={@markets_error}
        retry_event="refresh_markets"
      />
      <div class="options__grid">
        <.preview_form
          form={@form}
          greek_enabled?={@greek_enabled?}
          quotable_assets={@quotable_assets}
          markets={@markets}
          loading?={@preview_state == :loading}
        />
        <section
          class="rg-panel rg-panel--surface options__panel"
          aria-labelledby="options-preview-heading"
        >
          <div class="options__panel-head">
            <h2 id="options-preview-heading">Preview</h2>
          </div>
          <.error_banner
            :if={@preview_error}
            id="options-preview-error"
            error={@preview_error}
          />
          <p :if={@preview_state == :loading} class="options__muted">
            Reading venues and calculating collateral requirements…
          </p>
          <p
            :if={@preview_state == :idle and is_nil(@preview) and is_nil(@preview_error)}
            class="options__muted"
          >
            Try an example or enter your own terms. You’ll see the collateral, exercise window
            and possible outcomes here.
          </p>
          <.preview_result :if={@preview} preview={@preview} />
        </section>
      </div>
      <.markets_list
        markets={@markets}
        markets_state={@markets_state}
        markets_meta={@markets_meta}
        degraded?={@degraded?}
        loading_more?={@markets_loading_more?}
      />
    </div>
    """
  end

  attr :form, :map, required: true
  attr :greek_enabled?, :boolean, required: true
  attr :quotable_assets, :list, required: true
  attr :loading?, :boolean, required: true

  attr :markets, :list, required: true

  defp preview_form(assigns) do
    now = System.system_time(:second)
    dates = Terms.expiries(now) ++ Enum.map(assigns.markets, &Map.get(&1, :expiry_s))
    dates = for t <- dates, is_integer(t) and t > now, do: Integer.to_string(t)
    expiries = [assigns.form["expiry_s"] | dates] |> Enum.uniq() |> Enum.sort()
    assigns = assign(assigns, expiries: expiries, window: window_seconds(assigns.form))

    ~H"""
    <section class="rg-panel rg-panel--surface options__panel" aria-labelledby="options-form-heading">
      <div class="options__panel-head">
        <h2 id="options-form-heading">Preview terms</h2>
        <span class="options__network">Base (8453)</span>
      </div>
      <div class="options__intents" role="group" aria-label="Option intent">
        <button
          id="options-intent-call"
          type="button"
          class="options__intent-btn"
          phx-click="set_intent"
          phx-value-intent="sell_covered_call"
          aria-pressed={to_string(@form["intent"] == "sell_covered_call")}
        >
          Sell a covered call
        </button>
        <button
          id="options-intent-put"
          type="button"
          class="options__intent-btn"
          phx-click="set_intent"
          phx-value-intent="sell_cash_secured_put"
          aria-pressed={to_string(@form["intent"] == "sell_cash_secured_put")}
        >
          Sell a cash-secured put
        </button>
      </div>
      <p class="options__muted">Native buying stays on Covered Calls V2.</p>
      <div class="options__presets" aria-label="Example previews">
        <span class="options__preset-label">Example</span>
        <button
          id="options-preset-a"
          type="button"
          class="options__preset-btn"
          phx-click="apply_preset"
          phx-value-preset="walkthrough_a"
        >
          1 AMZNc call
        </button>
        <button
          id="options-preset-b"
          type="button"
          class="options__preset-btn"
          phx-click="apply_preset"
          phx-value-preset="walkthrough_b"
        >
          0.01 cbBTC put
        </button>
      </div>
      <form
        id="options-preview-form"
        class="options__form"
        phx-change="update_form"
        phx-submit="preview"
      >
        <input type="hidden" name="intent" value={@form["intent"]} />
        <input type="hidden" name="underlying_decimals" value={@form["underlying_decimals"]} />
        <div class="options__field">
          <label for="options-underlying">Asset</label>
          <input
            id="options-underlying"
            name="underlying"
            type="text"
            value={@form["underlying"]}
            list={if(@quotable_assets != [], do: "options-quotable-assets")}
            placeholder="AMZNc or 0x..."
            autocomplete="off"
            spellcheck="false"
            required
          />
          <datalist :if={@quotable_assets != []} id="options-quotable-assets">
            <option :for={asset <- @quotable_assets} value={asset.value}>{asset.label}</option>
          </datalist>
        </div>
        <div class="options__form-row">
          <div class="options__field">
            <label for="options-amount">Quantity</label>
            <input
              id="options-amount"
              name="amount"
              type="text"
              inputmode="decimal"
              value={@form["amount"]}
              placeholder="1"
              autocomplete="off"
              required
            />
          </div>
          <div class="options__field">
            <label for="options-strike">Strike (USDC)</label>
            <input
              id="options-strike"
              name="strike_usdc_per_underlying"
              type="text"
              inputmode="decimal"
              value={@form["strike_usdc_per_underlying"]}
              placeholder="260"
              autocomplete="off"
              required
            />
          </div>
        </div>
        <div class="options__form-row">
          <div class="options__field">
            <label for="options-expiry">Expiry · exercise opens</label>
            <select id="options-expiry" name="expiry_s" required aria-describedby="options-window">
              <option :for={exp <- @expiries} value={exp} selected={exp == @form["expiry_s"]}>
                {expiry_label(exp)}
              </option>
            </select>
            <span id="options-window" class="options__hint">
              Base · USDC · {format_duration(@window)} to exercise
            </span>
          </div>
          <div class="options__field">
            <label for="options-venue">Venue</label>
            <select id="options-venue" name="venue">
              <option value="all" selected={@form["venue"] == "all"}>All venues</option>
              <option value="covered_calls_v2" selected={@form["venue"] == "covered_calls_v2"}>
                Covered Calls V2
              </option>
              <option value="greek" selected={@form["venue"] == "greek"}>
                {if @greek_enabled?, do: "Greek", else: "Greek (off)"}
              </option>
            </select>
          </div>
        </div>
        <div class="options__form-row">
          <div class="options__field">
            <label for="options-indication">Example premium per collateral unit (USDC)</label>
            <input
              id="options-indication"
              name="indication_per_collateral_unit"
              type="text"
              inputmode="decimal"
              value={@form["indication_per_collateral_unit"]}
              placeholder="Optional, e.g. 0.04"
              autocomplete="off"
            />
          </div>
          <div class="options__field">
            <label for="options-redemption-fee">Example redemption fee (basis points)</label>
            <input
              id="options-redemption-fee"
              name="redemption_fee_bps"
              type="text"
              inputmode="numeric"
              value={@form["redemption_fee_bps"]}
              placeholder="Optional, e.g. 50"
              autocomplete="off"
            />
          </div>
        </div>
        <div class="options__form-actions">
          <button
            id="options-preview-submit"
            type="submit"
            class="rg-button rg-button--primary"
            disabled={@loading?}
          >
            {if @loading?, do: "Previewing…", else: "Preview terms"}
          </button>
        </div>
      </form>
    </section>
    """
  end

  attr :preview, :map, required: true

  defp preview_result(assigns) do
    p = assigns.preview
    notice = Map.get(p, :empty_book_notice)

    assigns =
      assign(assigns,
        price_kind: Map.get(p, :price_kind),
        price_label: Map.get(p, :price_label),
        summary_text: Map.get(p, :summary_text),
        empty_book?: present_notice?(notice),
        empty_book_text: if(is_binary(notice), do: notice),
        v2_list_url: safe_internal_url(Map.get(p, :v2_list_url), @v2_path),
        indicative_supported?: Map.get(p, :indicative_preview_supported) == true,
        unavailable: unavailable_venues(p),
        degraded?: degraded_payload?(p),
        warnings: text_items(Map.get(p, :warnings)),
        structural: @structural_differences,
        indication: Map.get(p, :indication),
        reasons:
          for(
            reason <- Map.get(p, :reasons, []),
            reason not in ["no_bid", "source_unavailable"],
            do: Compare.reason_info(reason).message
          ),
        matching: List.wrap(Map.get(p, :matching_offers)),
        different: List.wrap(Map.get(p, :different_terms))
      )

    ~H"""
    <div id="options-preview-result" class="options__preview-body">
      <div class="options__preview-meta">
        <.price_badge
          label={
            if @preview.gross_premium_usdc_raw, do: "Indicative price · example", else: @price_label
          }
          kind={@price_kind}
        />
        <span :if={Map.get(@preview, :venue)} class="options__venue-tag">
          {venue_label(Map.get(@preview, :venue))}
        </span>
        <span :if={Map.get(@preview, :style)} class="options__muted">
          {format_style(Map.get(@preview, :style))}
        </span>
      </div>
      <.unavailable_banner
        :if={@degraded?}
        id="options-preview-unavailable"
        venues={@unavailable}
        retry_event="retry_preview"
      />
      <div :if={@empty_book?} id="options-empty-book" class="options__banner options__banner--info">
        <p class="options__banner-title">No funded bids for these terms</p>
        <p :if={is_binary(@empty_book_text) and @empty_book_text != "No funded bids for these terms"}>
          {@empty_book_text}
        </p>
        <div class="options__banner-actions">
          <.link navigate={@v2_list_url} class="rg-button rg-button--secondary">
            Set your own price
          </.link>
        </div>
      </div>
      <div :if={@indicative_supported?} class="options__banner-actions">
        <button
          id="options-check-indicative"
          type="button"
          class="rg-button rg-button--primary"
          phx-click="check_indicative"
        >
          Check indicative price
        </button>
      </div>
      <section :if={@indication} class="options__subsection" id="options-indication-result">
        <%= case @indication.status do %>
          <% :available -> %>
            <h3>
              {if @preview.exercise_window_s != 3_600, do: "Different terms · Greek", else: "Greek"}
            </h3>
            <p class="options__summary">
              Indicative price · {format_usdc(@indication.gross_usdc_raw)} before fees
            </p>
            <p :if={@preview.exercise_window_s == 86_400}>
              You would have 1 hour to exercise instead of 24.
            </p>
            <p>
              Exercise closes
              <.utc_time id="options-indication-close" value={@indication.exercise_deadline_s} />
            </p>
            <p class="options__muted">
              Checked <.utc_time id="options-indication-time" value={@indication.observed_at_s} />.
              This estimate does not confirm a buyer.
            </p>
          <% :expired -> %>
            <p>Price expired. Check again for a new indication.</p>
          <% :no_bid -> %>
            <p>No buyer at this size. You can change the amount or try again later.</p>
          <% :unavailable -> %>
            <p>Greek’s indicative price is unavailable. You can try again.</p>
        <% end %>
      </section>
      <p :if={present?(@summary_text)} id="options-preview-summary" class="options__summary">
        {@summary_text}
      </p>
      <ul :if={@warnings != [] or @reasons != []} class="options__notes">
        <li :for={item <- @warnings ++ @reasons}>{item}</li>
      </ul>
      <p :if={@matching == [] && @indicative_supported? && !@indication} class="options__muted">
        No option matches these terms yet. Greek can check an indicative price.
      </p>
      <p :if={@preview.gross_premium_usdc_raw} class="options__muted">
        This example uses the premium you entered. You receive a premium only after a confirmed sale.
      </p>
      <.preview_figures preview={@preview} />
      <.fee_comparison_panel
        preview={@preview}
        redemption_fee_bps={Map.get(@preview, :redemption_fee_bps)}
      />
      <.outcomes_panel outcomes={Map.get(@preview, :outcomes)} />
      <.matching_offers_panel offers={@matching} />
      <.different_terms_panel offers={@different} />
      <details
        :if={@matching != [] or @different != [] or not is_nil(@indication)}
        id="options-venue-differences"
        class="options__details"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary>How the venues differ</summary>
        <ul class="options__notes">
          <li :for={note <- @structural}>{note}</li>
        </ul>
      </details>
      <.preview_details preview={@preview} />
      <p class="options__footer-note">
        This preview cannot place a trade.
      </p>
    </div>
    """
  end

  attr :preview, :map, required: true

  defp preview_figures(assigns) do
    p = assigns.preview

    assigns =
      assign(assigns,
        collateral_text:
          format_token(
            Map.get(p, :collateral_amount_raw),
            Map.get(p, :collateral_decimals),
            Map.get(p, :collateral_symbol)
          ),
        underlying_text:
          format_token(
            Map.get(p, :underlying_amount_raw),
            Map.get(p, :underlying_decimals),
            Map.get(p, :underlying_symbol)
          ),
        strike_text: format_strike(Map.get(p, :strike_usdc_per_underlying)),
        expiry_s: Map.get(p, :expiry_s),
        window_text: format_duration(Map.get(p, :exercise_window_s)),
        deadline_s: Map.get(p, :exercise_deadline_s),
        gross_text: format_usdc(Map.get(p, :gross_premium_usdc_raw)),
        fee_text: format_usdc(Map.get(p, :trading_fee_usdc_raw)),
        net_text: format_usdc(Map.get(p, :net_premium_usdc_raw)),
        effective_cost_text: format_usdc(Map.get(p, :effective_cost_before_fees_usdc_raw))
      )

    ~H"""
    <dl class="options__figures">
      <div :if={@collateral_text}>
        <dt>Collateral locked</dt>
        <dd>{@collateral_text}</dd>
      </div>
      <div :if={@underlying_text}>
        <dt>Option size</dt>
        <dd>{@underlying_text}</dd>
      </div>
      <div :if={stock = @preview[:stock_exposure]} id="options-stock-exposure">
        <dt>Current stock exposure</dt>
        <dd>{format_raw_amount(stock.shares_raw, @preview.underlying_decimals)} share equivalent</dd>
        <dd :if={stock.multiplier_change_at && stock.multiplier_change_at > 0}>
          Multiplier changes
          <.utc_time id="options-multiplier-change" value={stock.multiplier_change_at} />.
          Recheck the share amount after the change.
        </dd>
      </div>
      <div :if={@strike_text}>
        <dt>Strike</dt>
        <dd>{@strike_text}</dd>
      </div>
      <div>
        <dt>Expiry · exercise opens</dt>
        <dd><.utc_time id="options-preview-expiry" value={@expiry_s} /></dd>
      </div>
      <div :if={@window_text}>
        <dt>Exercise window</dt>
        <dd>{@window_text}</dd>
      </div>
      <div>
        <dt>Exercise closes</dt>
        <dd><.utc_time id="options-preview-deadline" value={@deadline_s} /></dd>
      </div>
      <div>
        <dt>Gross premium</dt>
        <dd>{@gross_text || "Unknown"}</dd>
      </div>
      <div>
        <dt>Trading fee</dt>
        <dd>{@fee_text || "Unknown"}</dd>
      </div>
      <div>
        <dt>Net premium</dt>
        <dd>{@net_text || "Unknown"}</dd>
      </div>
      <div>
        <dt>Network cost</dt>
        <dd>Unknown</dd>
      </div>
      <div :if={@effective_cost_text}>
        <dt>Effective cost before fees &amp; gas</dt>
        <dd>{@effective_cost_text}</dd>
      </div>
    </dl>
    """
  end

  attr :preview, :map, required: true
  attr :redemption_fee_bps, :any, default: nil

  defp fee_comparison_panel(assigns) do
    assigns =
      assign(assigns,
        fees: assigns.preview.fee_comparison,
        call?: assigns.preview.intent == "sell_covered_call"
      )

    ~H"""
    <section class="options__subsection" aria-labelledby="options-fees-heading">
      <h3 id="options-fees-heading">Fees</h3>
      <p :if={@call?} class="options__muted">Covered Calls V2 charges 1% of the premium on a sale.</p>
      <p class="options__muted">Greek charges on redemption. The actual fee may change.</p>
      <p :if={is_nil(@redemption_fee_bps)} class="options__muted">Redemption fee unknown.</p>
      <p :if={@redemption_fee_bps} class="options__muted">
        Example using {@redemption_fee_bps} basis points
      </p>
      <dl class="options__figures">
        <div :if={@call? && @fees.v2_premium_fee_usdc_raw}>
          <dt>V2 premium fee</dt><dd>{format_usdc(@fees.v2_premium_fee_usdc_raw)}</dd>
        </div>
        <div :if={@call? && @fees.v2_net_premium_usdc_raw}>
          <dt>V2 premium after fee</dt><dd>{format_usdc(@fees.v2_net_premium_usdc_raw)}</dd>
        </div>
        <div :if={@redemption_fee_bps}>
          <dt>Greek fee on a full USDC payout</dt><dd>
            {format_usdc(@fees.greek_exercise_fee_usdc_raw)}
          </dd>
        </div>
        <div :if={@redemption_fee_bps}>
          <dt>Greek fee on a full token payout</dt>
          <dd>
            {format_token(
              @fees.greek_return_collateral_fee_raw,
              @preview.underlying_decimals,
              @preview.underlying_symbol
            )}
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :outcomes, :any, default: nil

  defp outcomes_panel(assigns) do
    assigns = assign(assigns, :rows, normalize_outcomes(assigns.outcomes))

    ~H"""
    <section class="options__subsection" aria-labelledby="options-outcomes-heading">
      <h3 id="options-outcomes-heading">Possible outcomes</h3>
      <div :if={@rows != []} class="options__table-wrap options__outcomes">
        <table class="options__table">
          <thead>
            <tr>
              <th scope="col">Outcome</th>
              <th scope="col">What happens</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @rows}>
              <th scope="row">{row.label}</th>
              <td>
                <p class="options__cell-text">{row.summary}</p>
                <p :if={present?(row.note)} class="options__muted">{row.note}</p>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p :if={@rows == []} class="options__muted">
        Covers unexercised expiry, partial exercise, and full exercise depending on holder action
        before the exercise deadline.
      </p>
      <p class="options__muted">
        Pooled Greek Receipts are conditional claims and pay exercise consideration first before
        remaining collateral is distributed.
      </p>
    </section>
    """
  end

  attr :offers, :list, required: true

  defp matching_offers_panel(assigns) do
    ~H"""
    <section :if={@offers != []} id="options-matching-offers" class="options__subsection">
      <h3>Matching terms</h3>
      <ul class="options__offer-list">
        <li :for={{offer, idx} <- Enum.with_index(@offers)} class="options__offer-card">
          <div class="options__preview-meta">
            <span class="options__venue-tag">{venue_label(Map.get(offer, :venue))}</span>
            <.price_badge
              label={Map.get(offer, :price_label)}
              kind={Map.get(offer, :price_kind)}
            />
          </div>
          <.offer_terms offer={offer} id={"options-match-#{idx}"} />
        </li>
      </ul>
    </section>
    """
  end

  attr :offers, :list, required: true

  defp different_terms_panel(assigns) do
    ~H"""
    <section
      :if={@offers != []}
      id="options-different-terms"
      class="options__subsection options__diff"
      aria-labelledby="options-diff-heading"
    >
      <h3 id="options-diff-heading">Different terms</h3>
      <p class="options__muted">
        These offers differ from your requested terms and are not directly comparable on price.
      </p>
      <ul class="options__offer-list">
        <li :for={{offer, idx} <- Enum.with_index(@offers)} class="options__offer-card">
          <div class="options__preview-meta">
            <span class="options__venue-tag">{venue_label(Map.get(offer, :venue))}</span>
            <.price_badge
              label={Map.get(offer, :price_label)}
              kind={Map.get(offer, :price_kind)}
            />
          </div>
          <.offer_terms offer={offer} id={"options-diff-#{idx}"} />
          <p :if={present?(diff_headline(offer))} class="options__diff-headline">
            {diff_headline(offer)}
          </p>
          <ul :if={diff_items(offer) != []} class="options__notes">
            <li :for={line <- diff_items(offer)}>{line}</li>
          </ul>
        </li>
      </ul>
    </section>
    """
  end

  attr :preview, :map, required: true

  defp preview_details(assigns) do
    p = assigns.preview

    assigns =
      assign(assigns,
        version: preview_version(p),
        price_source:
          if(p.gross_premium_usdc_raw,
            do: "Example input",
            else: Map.get(p, :price_source) || "Unknown"
          ),
        source_time: Map.get(p, :source_time)
      )

    ~H"""
    <details
      id="options-preview-details"
      class="options__details"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary>Addresses, raw units, and price source</summary>
      <dl class="options__details-list">
        <div :if={Map.get(@preview, :underlying)}>
          <dt>Underlying</dt>
          <dd class="options__mono">{Map.get(@preview, :underlying)}</dd>
        </div>
        <div :if={Map.get(@preview, :collateral)}>
          <dt>Collateral</dt>
          <dd class="options__mono">{Map.get(@preview, :collateral)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :underlying_amount_raw))}>
          <dt>Underlying raw units</dt>
          <dd class="options__mono">{Map.get(@preview, :underlying_amount_raw)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :collateral_amount_raw))}>
          <dt>Collateral raw units</dt>
          <dd class="options__mono">{Map.get(@preview, :collateral_amount_raw)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :strike_raw))}>
          <dt>Strike raw</dt>
          <dd class="options__mono">{Map.get(@preview, :strike_raw)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :gross_premium_usdc_raw))}>
          <dt>Gross premium raw (USDC)</dt>
          <dd class="options__mono">{Map.get(@preview, :gross_premium_usdc_raw)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :net_premium_usdc_raw))}>
          <dt>Net premium raw (USDC)</dt>
          <dd class="options__mono">{Map.get(@preview, :net_premium_usdc_raw)}</dd>
        </div>
        <div :if={not is_nil(Map.get(@preview, :effective_cost_before_fees_usdc_raw))}>
          <dt>Effective cost raw (USDC)</dt>
          <dd class="options__mono">{Map.get(@preview, :effective_cost_before_fees_usdc_raw)}</dd>
        </div>
        <div :if={stock = @preview[:stock_exposure]}>
          <dt>Covered Calls V2 contract</dt>
          <dd class="options__mono">{stock.contract}</dd>
          <dt>Shares per token</dt>
          <dd>{format_raw_amount(stock.multiplier, 18)}</dd>
          <dt>Multiplier in raw units</dt>
          <dd class="options__mono">{stock.multiplier}</dd>
          <dt>Share equivalent in raw units</dt>
          <dd class="options__mono">{stock.shares_raw}</dd>
          <dt>Stock data observed</dt>
          <dd><.utc_time id="options-stock-observed" value={stock.source_time} /></dd>
        </div>
        <div :if={present?(@version)}>
          <dt>Contract / factory version</dt>
          <dd class="options__mono">{@version}</dd>
        </div>
        <div :if={@price_source}>
          <dt>Price source</dt>
          <dd>{venue_label(@price_source)}</dd>
        </div>
        <div>
          <dt>Source timestamp</dt>
          <dd><.utc_time id="options-preview-source-time" value={@source_time} /></dd>
        </div>
      </dl>
    </details>
    """
  end

  attr :markets, :list, required: true
  attr :markets_state, :atom, required: true
  attr :markets_meta, :map, default: nil
  attr :degraded?, :boolean, required: true
  attr :loading_more?, :boolean, required: true

  defp markets_list(assigns) do
    next_cursor = market_next_cursor(assigns.markets_meta)
    total = assigns.markets_meta && Map.get(assigns.markets_meta, :total)
    assigns = assign(assigns, next_cursor: next_cursor, total: total)

    ~H"""
    <section id="options-markets-list" class="options__list" aria-labelledby="options-list-heading">
      <div class="options__list-head">
        <div>
          <h2 id="options-list-heading">Available markets</h2>
          <p :if={is_integer(@total)} class="options__muted">
            Showing {length(@markets)} of {@total} entries on Base (8453).
          </p>
        </div>
        <button
          type="button"
          class="rg-button rg-button--secondary"
          phx-click="refresh_markets"
          disabled={@markets_state == :loading}
        >
          Refresh
        </button>
      </div>
      <p :if={@markets_state == :loading and @markets == []} class="options__muted">
        Loading markets…
      </p>
      <p
        :if={@markets_state == :ok and @markets == [] and not @degraded?}
        id="options-markets-empty"
        class="options__empty"
      >
        No option matches these terms yet
      </p>
      <div
        :if={@markets != []}
        class="options__table-wrap"
        tabindex="0"
        role="region"
        aria-label="Base markets"
      >
        <table class="options__table options__table--markets">
          <caption :if={Enum.any?(@markets, & &1[:historical_fixture])}>
            Historical snapshot · prices unavailable for trading
          </caption>
          <thead>
            <tr>
              <th scope="col">Venue</th>
              <th scope="col">Asset</th>
              <th scope="col">Type</th>
              <th scope="col">Strike</th>
              <th scope="col">Expiry</th>
              <th scope="col">Exercise window</th>
              <th scope="col">Price</th>
              <th scope="col">Data time</th>
              <th scope="col"><span class="visually-hidden">Action</span></th>
            </tr>
          </thead>
          <tbody>
            <tr
              :for={{market, idx} <- Enum.with_index(@markets)}
              data-time={iso_time(market_data_time(market))}
            >
              <td>{venue_label(Map.get(market, :venue))}</td>
              <td>{market_symbol(market)}</td>
              <td>{option_kind_label(market)}</td>
              <td class="options__num">{format_strike(market_strike(market)) || "—"}</td>
              <td class="options__market-detail">
                <span aria-hidden="true">Expiry</span>
                <.utc_time id={"options-mkt-exp-#{idx}"} value={Map.get(market, :expiry_s)} />
              </td>
              <td class="options__market-detail">
                <span aria-hidden="true">Exercise window</span>{format_duration(
                  Map.get(market, :exercise_window_s)
                ) || "—"}
              </td>
              <td>
                <.price_badge
                  label={if market[:stale], do: "Price expired", else: Map.get(market, :price_label)}
                  kind={Map.get(market, :price_kind)}
                />
                <div
                  :if={market[:indicative_bid] && !market[:stale] && !market[:historical_fixture]}
                  class="options__cell-text"
                >
                  {indicative_rate(market)}
                </div>
              </td>
              <td class="options__market-detail">
                <span aria-hidden="true">Updated</span>
                <.utc_time id={"options-mkt-dt-#{idx}"} value={market_data_time(market)} />
              </td>
              <td class="options__row-action">
                <span :if={retired_row?(market)} class="options__badge" data-kind="retired">
                  Retired · existing holdings only
                </span>
                <button
                  :if={not retired_row?(market)}
                  type="button"
                  class="rg-button rg-button--secondary options__row-btn"
                  aria-label={"Preview #{market_symbol(market)} #{option_kind_label(market)} at #{format_strike(market_strike(market))}"}
                  phx-click={JS.push("select_market") |> JS.focus(to: "#options-amount")}
                  phx-value-index={idx}
                >
                  Preview
                </button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div :if={present?(@next_cursor)} class="options__more">
        <button
          id="options-load-more"
          type="button"
          class="rg-button rg-button--secondary"
          phx-click="load_more_markets"
          disabled={@loading_more?}
        >
          {if @loading_more?, do: "Loading…", else: "Load more"}
        </button>
      </div>
    </section>
    """
  end

  attr :human_id, :any, default: nil
  attr :positions_state, :atom, required: true
  attr :positions_data, :map, default: nil
  attr :positions_error, :map, default: nil

  defp positions_view(assigns) do
    data = assigns.positions_data
    positions = if data, do: List.wrap(Map.get(data, :positions)), else: []
    warnings = if data, do: List.wrap(Map.get(data, :deadline_warnings)), else: []
    v2_url = safe_internal_url(data && Map.get(data, :v2_manage_url), @v2_path)

    assigns =
      assign(assigns,
        positions: positions,
        deadline_warnings: warnings,
        dealer_offline?: (data && Map.get(data, :dealer_offline)) == true,
        unavailable: unavailable_venues(data),
        degraded?: degraded_payload?(data),
        v2_manage_url: v2_url
      )

    ~H"""
    <section id="options-positions-view" class="options__view" aria-labelledby="options-pos-heading">
      <div
        :if={is_nil(@human_id)}
        id="options-positions-signin"
        class="rg-panel rg-panel--surface options__panel"
      >
        <h2 id="options-pos-heading">Sign in to view your positions</h2>
        <p class="options__muted">
          Sign in with your account to view owned options balances, pooled Receipts, and exercise
          deadlines for your linked wallet. Other wallets cannot be queried here.
        </p>
        <div class="options__banner-actions">
          <Regent.Primitives.button
            type="button"
            class="account-control__sign-in"
            data-account-target="sign-in"
          >
            Sign in
          </Regent.Primitives.button>
        </div>
      </div>
      <div :if={not is_nil(@human_id)} class="options__view">
        <div class="options__list-head">
          <div>
            <h2 id="options-pos-heading">My positions</h2>
            <p :if={@positions_data && Map.get(@positions_data, :wallet)} class="options__mono">
              {Map.get(@positions_data, :wallet)}
            </p>
          </div>
          <button
            type="button"
            class="rg-button rg-button--secondary"
            phx-click="refresh_positions"
            disabled={@positions_state == :loading}
          >
            Refresh
          </button>
        </div>
        <div
          :if={@dealer_offline?}
          id="options-dealer-offline"
          class="options__banner options__banner--warning"
        >
          The dealer is offline. Buyback is unavailable. Exercise deadlines still apply.
        </div>
        <.unavailable_banner
          :if={@degraded?}
          id="options-positions-unavailable"
          venues={@unavailable}
          retry_event="refresh_positions"
        />
        <.error_banner
          :if={@positions_error}
          id="options-positions-error"
          error={@positions_error}
          retry_event="refresh_positions"
        />
        <.deadline_summary warnings={@deadline_warnings} />
        <p :if={@positions_state == :loading and @positions == []} class="options__muted">
          Loading your positions…
        </p>
        <p
          :if={@positions_state == :ok and @positions == [] and not @degraded?}
          id="options-positions-empty"
          class="options__empty"
        >
          No open options positions found for your linked wallet.
        </p>
        <div :if={@positions != []} class="options__positions-grid">
          <.position_card
            :for={{pos, idx} <- Enum.with_index(@positions)}
            position={pos}
            wallet={@positions_data.wallet}
            index={idx}
            v2_manage_url={@v2_manage_url}
          />
        </div>
        <p class="options__footer-note">
          Check the latest balance and deadline on the venue before acting.
        </p>
      </div>
    </section>
    """
  end

  attr :warnings, :list, required: true

  def deadline_summary(assigns) do
    ~H"""
    <div
      :if={@warnings != []}
      id="options-deadline-warnings"
      class="options__banner options__banner--warning"
      role="status"
    >
      <p class="options__banner-title">Exercise deadlines</p>
      <ul class="options__notes">
        <li :for={{warn, idx} <- Enum.with_index(@warnings)}>
          {Map.get(warn, :underlying_symbol)} · {venue_label(Map.get(warn, :venue))}
          <.utc_time id={"options-dw-#{idx}"} value={deadline_warning_time(warn)} />
          {deadline_warning_text(warn)}
          <span :if={Map.get(warn, :paused)}>Exercise is paused. The deadline still applies.</span>
          <span :if={warn[:funding_needed_raw] not in [nil, "0"]}>Shortfall of {position_shortfall(
            warn
          )}.</span>
        </li>
      </ul>
    </div>
    """
  end

  attr :position, :map, required: true
  attr :wallet, :string, required: true
  attr :index, :integer, required: true
  attr :v2_manage_url, :string, required: true

  defp position_card(assigns) do
    pos = assigns.position
    stage = exercise_stage(pos)
    v2? = to_string(Map.get(pos, :venue) || "") in ~w(covered_calls_v2 v2)

    role = Map.get(pos, :role, "holder")
    balance = Map.get(pos, :balance_raw)
    receipt = Map.get(pos, :receipt_balance_raw) || if(role in ["writer", "receipt"], do: balance)
    long = Map.get(pos, :long_balance_raw) || if(role == "holder" and balance != "0", do: balance)

    assigns =
      assign(assigns,
        stage: stage,
        role: role,
        retired?: retired_row?(pos),
        v2?: v2?,
        reminder: exercise_reminder(pos, assigns.wallet, long),
        long: position_amount(pos, long, :collateral),
        receipt: position_amount(pos, receipt, :collateral),
        deadline: position_deadline(pos),
        payment: position_amount(pos, pos[:exercise_payment_raw], :payment),
        shortfall: position_shortfall(pos),
        manage: safe_internal_url(pos[:manage_url], assigns.v2_manage_url)
      )

    ~H"""
    <article class="rg-panel rg-panel--surface options__position-card">
      <div class="options__preview-meta">
        <h3>{market_symbol(@position)} · {option_kind_label(@position)}</h3>
        <span class="options__venue-tag">{venue_label(Map.get(@position, :venue))}</span>
        <span class="options__badge" data-stage={@stage}>{stage_label(@stage)}</span>
        <span :if={@position[:last_known]} class="options__badge">Last known balance</span>
        <span :if={@retired?} class="options__badge" data-kind="retired">
          Retired · existing holdings only
        </span>
      </div>
      <dl class="options__figures">
        <div :if={@position[:wallet_balance_raw]}>
          <dt>Available in wallet</dt>
          <dd>{position_amount(@position, @position.wallet_balance_raw, :underlying)}</dd>
        </div>
        <div :if={@position[:strike_usdc_per_underlying]}>
          <dt>Strike</dt><dd>{format_strike(@position.strike_usdc_per_underlying)}</dd>
        </div>
        <div :if={@long}>
          <dt>Long balance</dt><dd>{@long}</dd>
        </div>
        <div :if={@receipt}>
          <dt>Writer Receipt balance</dt><dd>{@receipt}</dd>
        </div>
        <div :if={@role in ["seller", "bidder"]}>
          <dt>{if @role == "seller", do: "Listed quantity", else: "Bid quantity"}</dt>
          <dd>{position_amount(@position, @position.balance_raw, :underlying)}</dd>
        </div>
        <div :if={@position[:expiry_s]}>
          <dt>Exercise opens</dt>
          <dd><.utc_time id={"options-pos-open-#{@index}"} value={@position.expiry_s} /></dd>
        </div>
        <div>
          <dt>Exercise deadline</dt>
          <dd><.utc_time id={"options-pos-dl-#{@index}"} value={@deadline} /></dd>
        </div>
        <div :if={@long && @stage != "closed"}>
          <dt>{if @v2?, do: "Stock to claim after exercise", else: "Receive on full exercise"}</dt><dd>
            {@long}
          </dd>
        </div>
        <div :if={@long && @stage != "closed"}>
          <dt>Exercise payment</dt><dd>{@payment || "Unable to verify"}</dd>
        </div>
        <div :if={@long && @stage != "closed"}>
          <dt>Funding shortfall</dt><dd>{@shortfall || "Unable to verify"}</dd>
        </div>
        <div :if={@position[:claimable_raw]}>
          <dt>Stock to claim</dt><dd>
            {position_amount(@position, @position.claimable_raw, :underlying)}
          </dd>
        </div>
        <div :if={@position[:strike_due_raw]}>
          <dt>Strike proceeds to collect</dt><dd>{format_usdc(@position.strike_due_raw)}</dd>
        </div>
        <div :if={@position[:refundable_raw]}>
          <dt>Bid refund</dt><dd>{format_usdc(@position.refundable_raw)}</dd>
        </div>
        <div :if={@receipt}>
          <dt>Redeemable USDC</dt><dd>
            {format_usdc(@position[:redeemable_usdc_raw]) || "Unable to verify"}
          </dd>
        </div>
        <div :if={@receipt}>
          <dt>Redeemable {market_symbol(@position)}</dt>
          <dd>
            {position_amount(@position, @position[:redeemable_underlying_raw], :underlying) ||
              "Unable to verify"}
          </dd>
        </div>
        <div :if={@receipt && @position[:redemption_fee_usdc_raw]}>
          <dt>Fees deducted from payouts</dt>
          <dd>
            {format_usdc(@position.redemption_fee_usdc_raw)} and {position_amount(
              @position,
              @position.redemption_fee_underlying_raw,
              :underlying
            )}
          </dd>
        </div>
        <div :if={@long && @receipt && @position[:matched_balance_raw]}>
          <dt>Matched balance</dt>
          <dd>{position_amount(@position, @position.matched_balance_raw, :collateral)}</dd>
        </div>
        <div :if={@receipt}>
          <dt>Backing still locked</dt>
          <dd>
            {position_amount(@position, @position[:locked_backing_raw], :collateral) ||
              "Unable to verify"}
          </dd>
        </div>
        <div :if={@position[:source_time]}>
          <dt>Last updated</dt>
          <dd><.utc_time id={"options-pos-updated-#{@index}"} value={@position.source_time} /></dd>
        </div>
      </dl>
      <p :if={@position[:paused]}>Exercise is paused. The deadline still applies.</p>
      <p :if={@stage == "closed" && @long}>
        The exercise window has closed. Unexercised rights have lapsed.
      </p>
      <p :if={@receipt && @position[:redemption_paused]}>
        Redemption is paused. Payouts are estimates.
      </p>
      <p :if={@long && @receipt && @position[:pair_burn_paused]}>
        Unwinding a matched pair is paused.
      </p>
      <p :if={@receipt} class="options__muted">The asset mix can change as other writers redeem.</p>
      <p :if={@position[:block_number]} class="options__muted">
        Verified on Base at block {@position.block_number}.
        <span :if={@receipt}>The market owner can change redemption fees.</span>
      </p>
      <p :if={!@v2? && !@position[:block_number]} class="options__muted">
        Current ownership and payouts could not be verified on Base.
      </p>
      <div :if={@reminder} class="options__subsection">
        <a href={@reminder} download="autolaunch-exercise.ics" class="rg-button rg-button--secondary">
          Add calendar reminders
        </a>
        <p class="options__muted">
          Alerts are set for 15 minutes before opening and 10 minutes before closing.
          Remove them if you transfer or settle. Reminders cannot exercise an option.
        </p>
      </div>
      <div :if={@v2?} class="options__banner-actions">
        <.link navigate={@manage} class="rg-button rg-button--secondary">
          Manage on Covered Calls V2
        </.link>
      </div>
    </article>
    """
  end

  defp exercise_reminder(
         %{exercise_stage: stage, expiry_s: opens, exercise_deadline_s: closes} = pos,
         wallet,
         balance
       )
       when stage in [:before_expiry, :exercise] and is_integer(opens) and is_integer(closes) and
              is_binary(balance) and balance != "0" do
    # Repeated downloads identify the same event without disclosing the wallet.
    identity = Enum.join([wallet, pos.id, "exercise", opens, closes], "|")
    uid = :crypto.hash(:sha256, identity) |> Base.url_encode64(padding: false)
    symbol = market_symbol(pos) |> String.replace(~r/[^A-Za-z0-9.-]/, "") |> String.slice(0, 20)

    calendar = [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:-//Regents//Autolaunch//EN",
      "BEGIN:VEVENT",
      "UID:#{uid}@regents.sh",
      "DTSTAMP:#{calendar_time(System.system_time(:second))}",
      "DTSTART:#{calendar_time(opens)}",
      "DTEND:#{calendar_time(closes)}",
      "SUMMARY:#{symbol} exercise window on #{venue_label(pos.venue)}",
      "URL:https://regents.sh/autolaunch/options?tab=positions",
      "BEGIN:VALARM",
      "ACTION:DISPLAY",
      "TRIGGER:-PT15M",
      "DESCRIPTION:Exercise opens in 15 minutes",
      "END:VALARM",
      "BEGIN:VALARM",
      "ACTION:DISPLAY",
      "TRIGGER;RELATED=END:-PT10M",
      "DESCRIPTION:Exercise closes in 10 minutes",
      "END:VALARM",
      "END:VEVENT",
      "END:VCALENDAR",
      ""
    ]

    "data:text/calendar;charset=utf-8," <>
      URI.encode(Enum.join(calendar, "\r\n"), &URI.char_unreserved?/1)
  end

  defp exercise_reminder(_, _, _), do: nil

  defp calendar_time(unix), do: F.at(unix, "%Y%m%dT%H%M%SZ")

  attr :id, :string, required: true
  attr :venues, :list, required: true
  attr :retry_event, :string, required: true

  defp unavailable_banner(assigns) do
    names = Enum.map_join(assigns.venues, ", ", & &1.label)
    last_time = first_venue_time(assigns.venues)
    assigns = assign(assigns, names: names, last_time: last_time)

    ~H"""
    <div id={@id} class="options__banner options__banner--warning" role="status">
      <div class="options__banner-copy">
        <p class="options__banner-title">Some markets are unavailable</p>
        <p>
          <span :if={@names != ""}>Affected venue · {@names}. </span>
          <span :if={@last_time}>
            Last updated <.utc_time id={"#{@id}-time"} value={@last_time} />.
          </span>
          Other offers may exist. Try again for the latest data.
        </p>
      </div>
      <button type="button" class="rg-button rg-button--secondary" phx-click={@retry_event}>
        Retry
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :error, :map, required: true
  attr :retry_event, :string, default: nil

  defp error_banner(assigns) do
    ~H"""
    <div id={@id} class="options__banner options__banner--error" role="alert">
      <div class="options__banner-copy">
        <p class="options__banner-title">
          {case @error[:field] do
            "amount" ->
              "Enter a quantity greater than zero in the asset’s units."

            "strike_usdc_per_underlying" ->
              "Enter a positive strike price in USDC."

            "underlying_decimals" ->
              "We couldn’t verify this asset. Select a listed market or try its Base address."

            _ ->
              @error.message
          end}
        </p>

        <p :if={@error[:field] != "underlying_decimals" and present?(Map.get(@error, :hint))}>
          {Map.get(@error, :hint)}
        </p>
      </div>
      <button
        :if={@retry_event && Map.get(@error, :retryable) == true}
        type="button"
        class="rg-button rg-button--secondary"
        phx-click={@retry_event}
      >
        Retry
      </button>
    </div>
    """
  end

  attr :label, :any, default: nil
  attr :kind, :any, default: nil

  defp price_badge(assigns) do
    text = price_label_for(assigns.label, assigns.kind)
    data_kind = normalize_price_kind(assigns.kind, text)
    assigns = assign(assigns, text: text, data_kind: data_kind)

    ~H"""
    <span class="options__badge" data-kind={@data_kind}>{@text}</span>
    """
  end

  attr :id, :string, required: true
  attr :value, :any, default: nil

  defp utc_time(assigns) do
    unix = to_unix(assigns.value)
    assigns = assign(assigns, unix: unix, iso: iso_time(unix))

    ~H"""
    <span :if={@unix} class="options__time" data-time={@iso}>
      <time
        id={@id}
        class="options__local"
        datetime={@iso}
        phx-hook="AutolaunchLocalTime"
        phx-mounted={JS.ignore_attributes(["data-local"])}
      >{F.at(@unix, "%-d %b %Y, %H:%M:%S UTC")}</time>
      <small class="options__utc">{F.at(@unix, "%-d %b %Y, %H:%M:%S UTC")}</small>
    </span>
    <span :if={is_nil(@unix)} class="options__muted">
      {if is_binary(@value) and String.contains?(@value, "approximately"),
        do: @value <> " UTC",
        else: "Unknown"}
    </span>
    """
  end

  defp price_label_for(label, _kind) when is_binary(label) and label != "", do: label
  defp price_label_for(_label, kind), do: Compare.price_label(kind)

  defp normalize_price_kind(kind, _label) when not is_nil(kind),
    do: kind |> to_string() |> String.downcase()

  defp normalize_price_kind(nil, label) when is_binary(label),
    do: Map.get(@price_kind_by_label, String.downcase(String.trim(label)), "none")

  defp venue_label(venue) do
    case to_string(venue || "") do
      "covered_calls_v2" -> "Covered Calls V2"
      "v2" -> "Covered Calls V2"
      "all" -> "All venues"
      "greek" -> "Greek"
      "" -> "All venues"
      other -> other
    end
  end

  defp normalize_venue_filter(venue) do
    case to_string(venue || "") do
      "covered_calls_v2" -> "covered_calls_v2"
      "greek" -> "greek"
      _ -> "all"
    end
  end

  defp intent_label("sell_covered_call"), do: "Sell a covered call"
  defp intent_label("sell_cash_secured_put"), do: "Sell a cash-secured put"
  defp intent_label(other), do: other

  defp format_style(style), do: style |> to_string() |> String.capitalize()

  defp format_usdc(nil), do: nil

  defp format_usdc(raw) do
    case format_raw_amount(raw, @usdc_decimals) do
      nil -> nil
      formatted -> "#{formatted} USDC"
    end
  end

  defp format_token(nil, _decimals, _symbol), do: nil

  defp format_token(raw, decimals, symbol) do
    amount = format_raw_amount(raw, decimals)
    if present?(symbol), do: "#{amount} #{symbol}", else: amount
  end

  defp format_raw_amount(raw, decimals)
       when is_integer(raw) and is_integer(decimals) and decimals >= 0 do
    raw |> Math.format_raw(decimals) |> grouped_decimal_str()
  end

  defp format_raw_amount(raw, decimals) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {int, ""} when is_integer(decimals) and decimals >= 0 ->
        format_raw_amount(int, decimals)

      _ ->
        grouped_decimal_str(raw)
    end
  end

  defp format_raw_amount(raw, _decimals), do: to_string(raw)

  defp format_strike(nil), do: nil
  defp format_strike(val) when is_binary(val), do: "#{grouped_decimal_str(val)} USDC"
  defp format_strike(val), do: "#{grouped_decimal_str(to_string(val))} USDC"

  defp expiry_label(text) do
    case parse_non_neg_int(text) do
      {:ok, exp} -> F.at(exp, "%-d %b %Y, %H:%M UTC")
      :error -> "Choose an expiry"
    end
  end

  defp format_duration(s) when is_integer(s) and s <= 0, do: "Closed"

  defp format_duration(s) when is_integer(s) and rem(s, 3_600) == 0 do
    hours = div(s, 3_600)
    if hours == 1, do: "1 hour", else: "#{hours} hours"
  end

  defp format_duration(s) when is_integer(s) and s >= 60 do
    mins = div(s, 60)
    if mins == 1, do: "1 min", else: "#{mins} min"
  end

  defp format_duration(s) when is_integer(s), do: "#{s} s"
  defp format_duration(_), do: nil

  defp to_unix(unix) when is_integer(unix) and unix >= 0, do: unix
  defp to_unix(%DateTime{} = dt), do: DateTime.to_unix(dt)

  defp to_unix(text) when is_binary(text) do
    case DateTime.from_iso8601(String.trim(text)) do
      {:ok, dt, _offset} -> DateTime.to_unix(dt)
      _ -> nil
    end
  end

  defp to_unix(_), do: nil

  defp iso_time(nil), do: nil
  defp iso_time(unix) when is_integer(unix), do: F.iso(unix)
  defp iso_time(other), do: other |> to_unix() |> iso_time()

  defp unavailable_venues(nil), do: []

  defp unavailable_venues(payload) when is_map(payload) do
    for entry <- normalize_venues(Map.get(payload, :venues)),
        venue_unavailable?(entry) do
      entry
    end
  end

  defp degraded_payload?(nil), do: false

  defp degraded_payload?(payload) when is_map(payload) do
    unavailable_venues(payload) != [] or Map.get(payload, :partial) == true or
      Map.get(payload, :incomplete) == true
  end

  defp normalize_venues(venues) when is_list(venues) do
    for v <- venues, is_map(v) do
      %{
        label: venue_label(Map.get(v, :venue) || Map.get(v, :name)),
        status: to_string(Map.get(v, :status) || ""),
        available: Map.get(v, :available),
        source_time: Map.get(v, :source_time) || Map.get(v, :observed_at)
      }
    end
  end

  defp normalize_venues(venues) when is_map(venues) do
    for {name, v} <- venues, is_map(v) do
      %{
        label: venue_label(name),
        status: to_string(Map.get(v, :status) || ""),
        available: Map.get(v, :available),
        source_time: Map.get(v, :source_time) || Map.get(v, :observed_at)
      }
    end
  end

  defp normalize_venues(_), do: []

  defp venue_unavailable?(entry) do
    String.downcase(entry.status) in @unavailable_statuses or entry.available == false
  end

  defp first_venue_time(venues) do
    Enum.find_value(venues, & &1.source_time)
  end

  defp quotable_assets(nil), do: []

  defp quotable_assets(meta) when is_map(meta) do
    for asset <- List.wrap(Map.get(meta, :quotable_assets)),
        entry = normalize_asset(asset),
        not is_nil(entry) do
      entry
    end
  end

  defp normalize_asset(%{symbol: sym, address: addr}) when is_binary(sym) and is_binary(addr),
    do: %{value: sym, label: "#{sym} (#{addr})"}

  defp normalize_asset(%{symbol: sym}) when is_binary(sym), do: %{value: sym, label: sym}
  defp normalize_asset(%{address: addr}) when is_binary(addr), do: %{value: addr, label: addr}
  defp normalize_asset(val) when is_binary(val), do: %{value: val, label: val}
  defp normalize_asset(_), do: nil

  defp market_next_cursor(nil), do: nil
  defp market_next_cursor(meta), do: Map.get(meta, :next_cursor)

  defp market_symbol(row) do
    Map.get(row, :underlying_symbol) || Map.get(row, :symbol) || Map.get(row, :underlying) || "—"
  end

  defp market_underlying_value(row) do
    Map.get(row, :underlying) || Map.get(row, :underlying_symbol) || Map.get(row, :symbol) || ""
  end

  defp market_strike(row) do
    Map.get(row, :strike_usdc_per_underlying) || Map.get(row, :strike)
  end

  defp market_data_time(row) do
    Map.get(row, :source_time) || Map.get(row, :observed_at) || Map.get(row, :data_time)
  end

  defp option_kind_label(row) do
    raw = Map.get(row, :option_type) || Map.get(row, :kind) || Map.get(row, :right)
    key = raw |> to_string() |> String.downcase()

    cond do
      key == "" -> "Option"
      Map.has_key?(@option_kind_labels, key) -> Map.fetch!(@option_kind_labels, key)
      true -> String.capitalize(key)
    end
  end

  defp market_intent(row) do
    case option_kind_label(row) do
      "Put" -> "sell_cash_secured_put"
      _ -> "sell_covered_call"
    end
  end

  defp retired_row?(row) do
    Map.get(row, :retired) == true or Map.get(row, :status) in [:retired, "retired"]
  end

  defp normalize_outcomes(list) when is_list(list) do
    for item <- list, is_map(item) do
      %{
        label: outcome_label(item),
        summary: outcome_summary(item),
        note: Map.get(item, :note)
      }
    end
  end

  defp normalize_outcomes(map) when is_map(map) do
    for {k, v} <- map, not is_nil(v) do
      %{
        label: k |> to_string() |> String.replace("_", " ") |> String.capitalize(),
        summary: describe_value(v),
        note: nil
      }
    end
  end

  defp normalize_outcomes(_), do: []

  defp outcome_label(item) do
    (Map.get(item, :label) || Map.get(item, :scenario) || Map.get(item, :title) ||
       Map.get(item, :name) || "Outcome")
    |> to_string()
  end

  defp outcome_summary(item) do
    (Map.get(item, :summary) || Map.get(item, :description) || Map.get(item, :result) || "—")
    |> to_string()
  end

  defp indicative_rate(offer) do
    unit = if offer.option_type == "put", do: "USDC locked", else: market_symbol(offer)
    rate = offer.indicative_bid |> Decimal.new() |> Decimal.round(6, :down)

    amount =
      if Decimal.equal?(rate, 0),
        do: "<0.000001",
        else: rate |> Decimal.normalize() |> Decimal.to_string(:normal)

    "#{amount} USDC per #{unit}"
  end

  attr :offer, :map, required: true
  attr :id, :string, required: true

  defp offer_terms(assigns) do
    offer = assigns.offer

    price =
      cond do
        offer[:historical_fixture] ->
          "Historical snapshot"

        offer[:stale] ->
          "Price expired"

        offer[:premium_per_token_raw] ->
          format_usdc(offer.premium_per_token_raw) <> " per token"

        offer[:indicative_gross_usdc_raw] ->
          format_usdc(offer.indicative_gross_usdc_raw) <> " estimated before fees for this size"

        offer[:indicative_bid] ->
          indicative_rate(offer)

        true ->
          "Price unavailable"
      end

    size = position_amount(offer, offer[:available_raw], :underlying)
    assigns = assign(assigns, price: price, size: size)

    ~H"""
    <p class="options__cell-text">{format_strike(market_strike(@offer))} strike · {@price}</p>
    <p class="options__muted">
      {if @size, do: @size <> " available", else: "Amount available unknown"}
    </p>
    <p class="options__muted">
      Exercise opens <.utc_time id={@id <> "-open"} value={@offer.expiry_s} /> and closes
      <.utc_time id={@id <> "-close"} value={@offer.exercise_deadline_s} />.
    </p>
    <p class="options__muted">
      Observed <.utc_time id={@id <> "-time"} value={@offer.source_time} />
    </p>
    <details
      id={"#{@id}-details"}
      class="options__details"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary>Contract and price details</summary>
      <dl class="options__details-list">
        <div>
          <dt>Price source</dt><dd>{venue_label(@offer.venue)} · {@price}</dd>
        </div>
        <div>
          <dt>Contract</dt><dd class="options__mono">{@offer[:instrument] || @offer[:contract]}</dd>
        </div>
        <div>
          <dt>Contract version</dt>
          <dd>
            {if @offer.venue == "greek",
              do: Config.greek_factory_version(@offer[:factory]),
              else: venue_label(@offer.venue)}
          </dd>
        </div>
        <div :if={@offer[:receipt]}>
          <dt>Receipt</dt><dd class="options__mono">{@offer.receipt}</dd>
        </div>
        <div :if={@offer[:multiplier]}>
          <dt>Multiplier in raw units</dt><dd class="options__mono">{@offer.multiplier}</dd>
        </div>
        <div :if={@offer[:factory]}>
          <dt>Factory</dt><dd class="options__mono">{@offer.factory}</dd>
        </div>
        <div>
          <dt>Collateral</dt><dd class="options__mono">{@offer.collateral}</dd>
        </div>
        <div>
          <dt>Exercise payment</dt><dd class="options__mono">{@offer.settlement_asset}</dd>
        </div>
        <div>
          <dt>Strike in raw units</dt><dd class="options__mono">{@offer.strike_raw}</dd>
        </div>
      </dl>
    </details>
    """
  end

  defp diff_headline(offer) do
    cmp = Map.get(offer, :comparison)
    cmp_headline = if is_map(cmp), do: Map.get(cmp, :headline)

    cmp_headline || Map.get(offer, :headline) || Map.get(offer, :summary) ||
      if(offer[:reason], do: Compare.reason_info(offer.reason).message, else: "")
  end

  defp diff_items(offer) do
    cmp = Map.get(offer, :comparison)
    cmp_diffs = if is_map(cmp), do: Map.get(cmp, :differences)

    raw =
      cmp_diffs || Map.get(offer, :differences) || Map.get(offer, :diffs) ||
        Map.get(offer, :fields)

    text_items(raw)
  end

  defp preview_version(p) do
    val =
      Map.get(p, :contract_version) || Map.get(p, :factory_version) || Map.get(p, :version)

    if is_nil(val), do: nil, else: to_string(val)
  end

  defp text_items(list) when is_list(list) do
    for item <- list, text = describe_item(item), present?(text), do: text
  end

  defp text_items(_), do: []

  defp describe_item(text) when is_binary(text), do: text

  defp describe_item(%{label: label, left: left, right: right, field: "exercise_window_s"}) do
    "#{label}: requested #{format_diff_val(left, :window)}, offer #{format_diff_val(right, :window)}"
  end

  defp describe_item(%{field: field, label: label, left: left, right: right})
       when field in ["expiry_s", "exercise_deadline_s"] and is_integer(left) and
              is_integer(right) do
    "#{label} · requested #{F.expiry(left)}, offered #{F.expiry(right)}"
  end

  defp describe_item(%{label: label, left: left, right: right}) do
    "#{label}: requested #{display_or_dash(left)}, offer #{display_or_dash(right)}"
  end

  defp describe_item(map) when is_map(map) do
    Map.get(map, :message) || Map.get(map, :headline) || Map.get(map, :summary) ||
      Map.get(map, :description) || Map.get(map, :field) || "See venue details"
  end

  defp describe_item(other), do: to_string(other)

  defp format_diff_val(val, :window), do: format_duration(val) || display_or_dash(val)

  defp describe_value(val) when is_binary(val), do: val
  defp describe_value(val) when is_integer(val) or is_float(val), do: to_string(val)

  defp describe_value(map) when is_map(map) do
    Map.get(map, :summary) || Map.get(map, :description) || Map.get(map, :label) ||
      "See venue details"
  end

  defp describe_value(other), do: to_string(other)

  defp exercise_stage(pos) do
    case to_string(Map.get(pos, :exercise_stage) || Map.get(pos, :stage) || "") do
      stage when stage in ~w(before_expiry exercise closed) -> stage
      _ -> "unknown"
    end
  end

  defp stage_label("before_expiry"), do: "Before expiry"
  defp stage_label("unknown"), do: "Unable to verify"
  defp stage_label("exercise"), do: "Exercise window"
  defp stage_label("closed"), do: "Closed"
  defp stage_label(other), do: other

  defp position_deadline(pos) do
    Map.get(pos, :exercise_deadline_s) || Map.get(pos, :deadline_s)
  end

  defp position_shortfall(pos) do
    val =
      Map.get(pos, :funding_shortfall) || Map.get(pos, :funding_shortfall_raw) ||
        Map.get(pos, :funding_needed_raw)

    position_amount(pos, val, :payment)
  end

  defp position_amount(_, nil, _), do: nil
  defp position_amount(%{option_type: "put"}, raw, :collateral), do: format_usdc(raw)
  defp position_amount(%{option_type: "call"}, raw, :payment), do: format_usdc(raw)

  defp position_amount(%{underlying_decimals: decimals} = pos, raw, _) when is_integer(decimals),
    do: format_token(raw, decimals, market_symbol(pos))

  defp position_amount(_, raw, _), do: "#{raw} raw units"

  defp deadline_warning_text(warn) when is_binary(warn), do: warn

  defp deadline_warning_text(warn) when is_map(warn) do
    Map.get(warn, :message) || Map.get(warn, :summary) || Map.get(warn, :symbol) ||
      "Exercise deadline approaching"
  end

  defp deadline_warning_text(other), do: to_string(other)

  defp deadline_warning_time(warn) when is_map(warn) do
    Map.get(warn, :exercise_deadline_s) || Map.get(warn, :deadline_s) || Map.get(warn, :expiry_s)
  end

  defp deadline_warning_time(_), do: nil

  defp present_notice?(true), do: true
  defp present_notice?(val) when is_binary(val), do: present?(val)
  defp present_notice?(_), do: false

  defp safe_internal_url(url, fallback) when is_binary(url) do
    if String.starts_with?(url, "/autolaunch/") and not String.starts_with?(url, "//") do
      url
    else
      fallback
    end
  end

  defp safe_internal_url(_url, fallback), do: fallback

  defp parse_non_neg_int(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_non_neg_int(_), do: :error

  defp stringify_value(nil), do: ""
  defp stringify_value(val), do: to_string(val)

  defp display_or_dash(nil), do: "—"
  defp display_or_dash(val), do: to_string(val)

  defp markets_status_text(markets, meta) do
    if degraded_payload?(meta) do
      "Some markets are unavailable."
    else
      "Loaded #{length(markets)} options markets."
    end
  end

  defp positions_status_text(count, 0), do: "Loaded #{count} options positions."

  defp positions_status_text(count, warnings) do
    "Loaded #{count} options positions with #{warnings} deadline warning(s)."
  end

  defp format_error(err) do
    case Options.extract_error(err) do
      %{message: msg} = info when is_binary(msg) and msg != "" -> info
      _ -> default_error("Options data could not be loaded right now.")
    end
  end

  defp default_error(message) do
    %{
      code: "unavailable",
      message: message,
      hint: "Wait a moment and retry.",
      field: nil,
      retryable: true,
      source_time: nil
    }
  end
end
