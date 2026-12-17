defmodule RegentsWeb.Autolaunch.OptionsLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [current_human_id: 1, grouped_decimal_str: 1, present?: 1]

  alias Phoenix.LiveView.JS
  alias Regents.Account.Actors.Human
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
  @unavailable_statuses ~w(unavailable error offline down)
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
    "Transfer rights differ: V2 listings track fixed offer balances, while Greek mints ERC-20 claim tokens.",
    "Settlement pool: Greek Receipts are pooled across a series rather than tied to a single V2 listing.",
    "Fee basis: V2 charges 1% on premium; any Greek redemption fee applies to collateral on redemption.",
    "Admin controls: verify each venue's owner pause or shutdown permissions before committing funds."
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
       form: @default_form,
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
    socket = assign(socket, tab: tab, form: form)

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

    target =
      case query do
        [] -> @options_path
        pairs -> @options_path <> "?" <> URI.encode_query(pairs)
      end

    {:noreply, push_patch(socket, to: target)}
  end

  def handle_event("set_intent", %{"intent" => intent}, socket) when intent in @valid_intents do
    form = Map.put(socket.assigns.form, "intent", intent)
    {:noreply, assign(socket, form: form, status_message: "Selected #{intent_label(intent)}.")}
  end

  def handle_event("apply_preset", %{"preset" => key}, socket) do
    case Map.fetch(@presets, key) do
      {:ok, preset} ->
        socket = assign(socket, form: preset, tab: :markets)
        {:noreply, fetch_preview(socket, false)}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event("update_form", params, socket) do
    updates = sanitize_form_updates(params)
    form = Map.merge(socket.assigns.form, updates)
    {:noreply, assign(socket, form: form)}
  end

  def handle_event("preview", params, socket) do
    form = Map.merge(socket.assigns.form, sanitize_form_updates(params))
    socket = assign(socket, form: form)
    {:noreply, fetch_preview(socket, false)}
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
    label = price_label_for(Map.get(data, :price_label), Map.get(data, :price_kind))

    {:noreply,
     assign(socket,
       preview_state: :ok,
       preview: data,
       preview_error: nil,
       status_message: "Preview updated: #{label}."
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
       positions_error: error,
       status_message: error.message
     )}
  end

  def handle_async({:positions, _stale}, _result, socket), do: {:noreply, socket}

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
    params = build_preview_params(socket.assigns.form, include_indicative?)
    label = if include_indicative?, do: "Checking indicative price…", else: "Loading preview…"

    socket
    |> maybe_cancel_async(:preview, prev)
    |> assign(
      preview_gen: gen,
      preview_state: :loading,
      preview_error: nil,
      status_message: label
    )
    |> start_async({:preview, gen}, fn ->
      Options.options_preview(params, actor: @public_actor)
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

  defp build_preview_params(form, include_indicative?) do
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
    |> maybe_put_indicative(include_indicative?)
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

  defp maybe_put_indicative(map, _include?), do: map

  @impl true
  def render(assigns) do
    human_id = current_human_id(assigns[:access_context])
    assigns = assign(assigns, :human_id, human_id)

    ~H"""
    <article id="autolaunch-options" class="autolaunch-page options">
      <.options_header tab={@tab} />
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

  defp options_header(assigns) do
    ~H"""
    <header class="options__header">
      <div class="options__intro">
        <h1>Options</h1>
        <p class="options__subtitle">
          Compare Base covered calls and cash-secured puts across venues, preview what gets locked,
          and track exercise deadlines. Read-only in this release — no signing path.
        </p>
      </div>
      <div class="options__header-actions">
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
        observed_at={@markets_meta && Map.get(@markets_meta, :observed_at)}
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
            Choose an intent, enter an asset, quantity, and strike, or pick an example to inspect
            what gets locked and how terms compare across venues. No wallet is required.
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

  defp preview_form(assigns) do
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
          Example · Walkthrough A: AMZNc call
        </button>
        <button
          id="options-preset-b"
          type="button"
          class="options__preset-btn"
          phx-click="apply_preset"
          phx-value-preset="walkthrough_b"
        >
          Example · Walkthrough B: 0.01 cbBTC put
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
            <label for="options-expiry">Expiry (optional Unix s)</label>
            <input
              id="options-expiry"
              name="expiry_s"
              type="text"
              inputmode="numeric"
              value={@form["expiry_s"]}
              placeholder="Nearest active expiry"
              autocomplete="off"
            />
            <span class="options__hint">Base (8453) · Quote: USDC</span>
          </div>
          <div class="options__field">
            <label for="options-venue">Venue (optional)</label>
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
            <label for="options-indication">Indicative price per collateral unit</label>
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
            <label for="options-redemption-fee">Hypothetical redemption fee (bps)</label>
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
        reasons: text_items(Map.get(p, :reasons)),
        matching: List.wrap(Map.get(p, :matching_offers)),
        different: List.wrap(Map.get(p, :different_terms))
      )

    ~H"""
    <div id="options-preview-result" class="options__preview-body">
      <div class="options__preview-meta">
        <.price_badge label={@price_label} kind={@price_kind} />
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
        observed_at={Map.get(@preview, :source_time)}
        retry_event="refresh_markets"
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
          <button
            :if={@indicative_supported?}
            id="options-check-indicative"
            type="button"
            class="rg-button rg-button--primary"
            phx-click="check_indicative"
          >
            Check indicative price
          </button>
        </div>
      </div>
      <p :if={present?(@summary_text)} id="options-preview-summary" class="options__summary">
        {@summary_text}
      </p>
      <ul :if={@warnings != [] or @reasons != []} class="options__notes">
        <li :for={item <- @warnings ++ @reasons}>{item}</li>
      </ul>
      <.preview_figures preview={@preview} />
      <.fee_comparison_panel
        comparison={Map.get(@preview, :fee_comparison)}
        redemption_fee_bps={Map.get(@preview, :redemption_fee_bps)}
      />
      <.outcomes_panel outcomes={Map.get(@preview, :outcomes)} />
      <.matching_offers_panel offers={@matching} />
      <.different_terms_panel offers={@different} />
      <.preview_details preview={@preview} />
      <p class="options__footer-note">
        Read-only preview — no quote is executed and no transaction is prepared here.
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
      <div :if={@strike_text}>
        <dt>Strike</dt>
        <dd>{@strike_text}</dd>
      </div>
      <div>
        <dt>Expiry</dt>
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
      <div :if={@gross_text}>
        <dt>Gross premium</dt>
        <dd>{@gross_text}</dd>
      </div>
      <div :if={@fee_text}>
        <dt>Trading fee</dt>
        <dd>{@fee_text}</dd>
      </div>
      <div :if={@net_text}>
        <dt>Net premium</dt>
        <dd>{@net_text}</dd>
      </div>
      <div :if={@effective_cost_text}>
        <dt>Effective cost before fees &amp; gas</dt>
        <dd>{@effective_cost_text}</dd>
      </div>
    </dl>
    """
  end

  attr :comparison, :any, default: nil
  attr :redemption_fee_bps, :any, default: nil

  defp fee_comparison_panel(assigns) do
    assigns = assign(assigns, :rows, normalize_fee_rows(assigns.comparison))

    ~H"""
    <section class="options__subsection" aria-labelledby="options-fees-heading">
      <h3 id="options-fees-heading">Fee comparison</h3>
      <p class="options__muted">
        Covered Calls V2 applies a 1% fee on option premium. Greek's hypothetical redemption fee
        applies on a different basis (collateral redeemed), so percentages are not directly
        interchangeable.
      </p>
      <p :if={not is_nil(@redemption_fee_bps)} class="options__muted">
        Hypothetical redemption fee input: {@redemption_fee_bps} bps.
      </p>
      <dl :if={@rows != []} class="options__figures">
        <div :for={row <- @rows}>
          <dt>{row.label}</dt>
          <dd>{row.value}</dd>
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
      <div :if={@rows != []} class="options__table-wrap">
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
      <h3>Matching offers</h3>
      <ul class="options__offer-list">
        <li :for={{offer, idx} <- Enum.with_index(@offers)} class="options__offer-card">
          <div class="options__preview-meta">
            <span class="options__venue-tag">{venue_label(Map.get(offer, :venue))}</span>
            <.price_badge
              label={Map.get(offer, :price_label)}
              kind={Map.get(offer, :price_kind)}
            />
          </div>
          <p :if={present?(offer_summary(offer))} class="options__cell-text">
            {offer_summary(offer)}
          </p>
          <p class="options__muted">
            Observed: <.utc_time id={"options-match-time-#{idx}"} value={offer_time(offer)} />
          </p>
        </li>
      </ul>
    </section>
    """
  end

  attr :offers, :list, required: true

  defp different_terms_panel(assigns) do
    assigns = assign(assigns, :structural, @structural_differences)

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
        <li :for={offer <- @offers} class="options__offer-card">
          <div class="options__preview-meta">
            <span class="options__venue-tag">{venue_label(Map.get(offer, :venue))}</span>
            <.price_badge
              label={Map.get(offer, :price_label)}
              kind={Map.get(offer, :price_kind)}
            />
          </div>
          <p :if={present?(diff_headline(offer))} class="options__diff-headline">
            {diff_headline(offer)}
          </p>
          <ul :if={diff_items(offer) != []} class="options__notes">
            <li :for={line <- diff_items(offer)}>{line}</li>
          </ul>
        </li>
      </ul>
      <div class="options__structural">
        <h4>Structural differences across venues</h4>
        <ul class="options__notes">
          <li :for={note <- @structural}>{note}</li>
        </ul>
      </div>
    </section>
    """
  end

  attr :preview, :map, required: true

  defp preview_details(assigns) do
    p = assigns.preview

    assigns =
      assign(assigns,
        version: preview_version(p),
        price_source: Map.get(p, :price_source) || Map.get(p, :venue),
        source_time: Map.get(p, :source_time)
      )

    ~H"""
    <details class="options__details">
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
      <div :if={@markets != []} class="options__table-wrap">
        <table class="options__table options__table--markets">
          <thead>
            <tr>
              <th scope="col">Venue</th>
              <th scope="col">Asset</th>
              <th scope="col">Type</th>
              <th scope="col">Strike</th>
              <th scope="col">Expiry</th>
              <th scope="col">Exercise window</th>
              <th scope="col">Price kind</th>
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
              <td>
                <.utc_time id={"options-mkt-exp-#{idx}"} value={Map.get(market, :expiry_s)} />
              </td>
              <td>{format_duration(Map.get(market, :exercise_window_s)) || "—"}</td>
              <td>
                <.price_badge
                  label={Map.get(market, :price_label)}
                  kind={Map.get(market, :price_kind)}
                />
              </td>
              <td>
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
                  phx-click="select_market"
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
          Dealer buyback is currently unavailable. On-chain deadlines and existing V2 screens remain
          accessible.
        </div>
        <.unavailable_banner
          :if={@degraded?}
          id="options-positions-unavailable"
          venues={@unavailable}
          observed_at={@positions_data && Map.get(@positions_data, :observed_at)}
          retry_event="refresh_positions"
        />
        <.error_banner
          :if={@positions_error}
          id="options-positions-error"
          error={@positions_error}
          retry_event="refresh_positions"
        />
        <div
          :if={@deadline_warnings != []}
          id="options-deadline-warnings"
          class="options__banner options__banner--warning"
        >
          <p class="options__banner-title">Upcoming exercise deadlines</p>
          <ul class="options__notes">
            <li :for={{warn, idx} <- Enum.with_index(@deadline_warnings)}>
              {deadline_warning_text(warn)}
              <span :if={deadline_warning_time(warn)}>
                — <.utc_time id={"options-dw-#{idx}"} value={deadline_warning_time(warn)} />
              </span>
              <span :if={present?(deadline_warning_funding(warn))}>
                ({deadline_warning_funding(warn)})
              </span>
            </li>
          </ul>
        </div>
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
            index={idx}
            v2_manage_url={@v2_manage_url}
          />
        </div>
        <p class="options__footer-note">
          Read-only summary — exercise, redeem, or cancel directly on the venue screen.
        </p>
      </div>
    </section>
    """
  end

  attr :position, :map, required: true
  attr :index, :integer, required: true
  attr :v2_manage_url, :string, required: true

  defp position_card(assigns) do
    pos = assigns.position
    stage = exercise_stage(pos)
    v2? = to_string(Map.get(pos, :venue) || "") in ~w(covered_calls_v2 v2)

    assigns =
      assign(assigns,
        stage: stage,
        retired?: retired_row?(pos),
        v2?: v2?,
        long_raw: Map.get(pos, :long_balance_raw),
        receipt_raw: Map.get(pos, :receipt_balance_raw),
        deadline: position_deadline(pos),
        next_action: Map.get(pos, :next_action),
        shortfall: position_shortfall(pos)
      )

    ~H"""
    <article class="rg-panel rg-panel--surface options__position-card">
      <div class="options__preview-meta">
        <h3>{market_symbol(@position)} · {option_kind_label(@position)}</h3>
        <span class="options__venue-tag">{venue_label(Map.get(@position, :venue))}</span>
        <span class="options__badge" data-stage={@stage}>{stage_label(@stage)}</span>
        <span :if={@retired?} class="options__badge" data-kind="retired">
          Retired · existing holdings only
        </span>
      </div>
      <dl class="options__figures">
        <div>
          <dt>Long balance (raw)</dt>
          <dd class="options__mono">{display_or_dash(@long_raw)}</dd>
        </div>
        <div>
          <dt>Receipt balance (raw)</dt>
          <dd class="options__mono">{display_or_dash(@receipt_raw)}</dd>
        </div>
        <div>
          <dt>Deadline</dt>
          <dd><.utc_time id={"options-pos-dl-#{@index}"} value={@deadline} /></dd>
        </div>
        <div>
          <dt>Exercise stage</dt>
          <dd>{@stage}</dd>
        </div>
        <div :if={present?(@next_action)}>
          <dt>Next action</dt>
          <dd>{@next_action}</dd>
        </div>
        <div :if={present?(@shortfall)}>
          <dt>Funding shortfall</dt>
          <dd class="options__mono">{@shortfall}</dd>
        </div>
      </dl>
      <div :if={@v2?} class="options__banner-actions">
        <.link navigate={@v2_manage_url} class="rg-button rg-button--secondary">
          Manage on Covered Calls V2
        </.link>
      </div>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :venues, :list, required: true
  attr :observed_at, :any, default: nil
  attr :retry_event, :string, required: true

  defp unavailable_banner(assigns) do
    names = Enum.map_join(assigns.venues, ", ", & &1.label)
    last_time = first_venue_time(assigns.venues) || assigns.observed_at
    assigns = assign(assigns, names: names, last_time: last_time)

    ~H"""
    <div id={@id} class="options__banner options__banner--warning">
      <div class="options__banner-copy">
        <p class="options__banner-title">Some markets are unavailable</p>
        <p>
          <span :if={@names != ""}>Affected venue: {@names}. </span>
          <span :if={@last_time}>
            Last source time: <.utc_time id={"#{@id}-time"} value={@last_time} />.
          </span>
          Missing rows may still exist on the unreachable venue.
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
        <p class="options__banner-title">{@error.message}</p>
        <p :if={present?(Map.get(@error, :field))}>Field: {Map.get(@error, :field)}</p>
        <p :if={present?(Map.get(@error, :hint))}>{Map.get(@error, :hint)}</p>
      </div>
      <button
        :if={@retry_event and Map.get(@error, :retryable) == true}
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
      >{F.expiry(@unix)}</time>
      <small class="options__utc">{F.utc_time(@unix)}</small>
    </span>
    <span :if={is_nil(@unix)} class="options__muted">—</span>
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

  defp normalize_fee_rows(list) when is_list(list) do
    for item <- list, is_map(item) do
      label = Map.get(item, :venue) || Map.get(item, :label) || "Venue"
      value = Map.get(item, :summary) || Map.get(item, :description) || Map.get(item, :fee) || "—"
      %{label: venue_label(label), value: to_string(value)}
    end
  end

  defp normalize_fee_rows(map) when is_map(map) do
    for {k, v} <- map, not is_nil(v) do
      %{
        label: k |> to_string() |> String.replace("_", " ") |> String.capitalize(),
        value: describe_value(v)
      }
    end
  end

  defp normalize_fee_rows(_), do: []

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

  defp offer_summary(offer) do
    Map.get(offer, :summary) || Map.get(offer, :headline) ||
      format_strike(Map.get(offer, :strike_usdc_per_underlying)) || ""
  end

  defp offer_time(offer) do
    Map.get(offer, :source_time) || Map.get(offer, :observed_at)
  end

  defp diff_headline(offer) do
    cmp = Map.get(offer, :comparison)
    cmp_headline = if is_map(cmp), do: Map.get(cmp, :headline)

    cmp_headline || Map.get(offer, :headline) || Map.get(offer, :summary) ||
      Map.get(offer, :reason) || ""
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
      _ -> "before_expiry"
    end
  end

  defp stage_label("before_expiry"), do: "Before expiry"
  defp stage_label("exercise"), do: "Exercise open"
  defp stage_label("closed"), do: "Closed"
  defp stage_label(other), do: other

  defp position_deadline(pos) do
    Map.get(pos, :exercise_deadline_s) || Map.get(pos, :deadline_s) || Map.get(pos, :expiry_s)
  end

  defp position_shortfall(pos) do
    val =
      Map.get(pos, :funding_shortfall) || Map.get(pos, :funding_shortfall_raw) ||
        Map.get(pos, :funding_needed_raw)

    if is_nil(val), do: nil, else: to_string(val)
  end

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

  defp deadline_warning_funding(warn) when is_map(warn) do
    case Map.get(warn, :funding_needed) || Map.get(warn, :funding_needed_raw) do
      nil -> nil
      val -> "Funding needed: #{val}"
    end
  end

  defp deadline_warning_funding(_), do: nil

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
