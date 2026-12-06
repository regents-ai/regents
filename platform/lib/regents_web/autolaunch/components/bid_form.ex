defmodule RegentsWeb.Autolaunch.Components.BidForm do
  @moduledoc false
  use Phoenix.Component
  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regents.Autolaunch.AuctionBook
  alias Regents.Autolaunch.Stocks.Amounts
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}

  @stops Enum.map(
           ~w(10000 25000 50000 100000 250000 500000 1000000 2500000 5000000 10000000 25000000 50000000 100000000),
           &Decimal.new/1
         )
  @last_stop length(@stops) - 1
  @bases ~w(stop fdv price)
  @dollars ~w(USDC USDG)
  @plain ~r/\A(?:\d+(?:\.\d+)?|\.\d+)\z/
  @price_digits 12
  @one Decimal.new(1)

  def blank,
    do: %{
      amount: "",
      pay_with: nil,
      basis: "stop",
      stop: nil,
      fdv: "",
      price: "",
      slippage_percent: Regents.Autolaunch.BidPrice.default_slippage()
    }

  def at_price(form, price), do: %{form | basis: "price", price: price}

  def values(params, form, max_price) do
    typed = %{
      form
      | amount: trimmed(params, "amount"),
        pay_with: Map.get(params, "pay_with", form.pay_with),
        slippage_percent: Map.get(params, "slippage_percent", form.slippage_percent),
        basis: basis(params),
        stop: stop(params["stop"], form.stop),
        fdv: trimmed(params, "fdv"),
        price: trimmed(params, "price")
    }

    if params["_target"] == ["pay_with"] and typed.basis == "fdv",
      do: %{typed | basis: "price", price: max_price || ""},
      else: typed
  end

  defp basis(p) do
    cond do
      p["stop"] != p["stop_shown"] -> "stop"
      trimmed(p, "fdv") != trimmed(p, "fdv_shown") -> "fdv"
      p["basis"] in @bases -> p["basis"]
      true -> "stop"
    end
  end

  defp stop(v, cur) when is_binary(v) do
    case Integer.parse(v) do
      {s, ""} when s in 0..@last_stop -> s
      _ -> cur
    end
  end

  defp stop(_, cur), do: cur
  defp trimmed(p, k), do: p |> Map.get(k, "") |> String.trim()
  def fdv_currency(u, u, _), do: {u, @one}
  def fdv_currency(_, u, :test_network), do: {u, @one}
  def fdv_currency(paid, _, rate), do: {paid, rate}

  def max_price(
        %{basis: "stop", stop: s},
        %AsyncResult{ok?: true, result: %{price_to_beat: beat}},
        %Decimal{} = sup,
        %Decimal{} = fac
      )
      when is_binary(beat) do
    with idx when is_integer(idx) <- s || first_stop(beat, sup, fac) do
      Decimal.Context.with(%Decimal.Context{precision: @price_digits}, fn ->
        @stops |> Enum.at(idx) |> Decimal.div(Decimal.mult(sup, fac)) |> plain()
      end)
    end
  end

  def max_price(%{basis: "price", price: p}, _, _, _), do: if(positive?(p), do: p)

  def max_price(%{basis: "fdv", fdv: fdv}, _, %Decimal{} = sup, %Decimal{} = fac) do
    fdv = String.replace(fdv, ",", "")

    if positive?(fdv) and Decimal.gt?(sup, 0) and Decimal.gt?(fac, 0) do
      Decimal.Context.with(%Decimal.Context{precision: @price_digits}, fn ->
        fdv |> decimal() |> Decimal.div(Decimal.mult(sup, fac)) |> plain()
      end)
    end
  end

  def max_price(_, _, _, _), do: nil

  def inputs(form, book, supply, rate, price_unit, pay_with) do
    {_, fac} = fdv_currency(form.pay_with, price_unit, rate)
    mp = max_price(form, book, supply, fac)
    fields = %{"amount" => form.amount, "fdv" => shown_fdv(form, mp, supply, fac)}

    fields =
      if converts?(form.pay_with, price_unit),
        do: Map.put(fields, "slippage_percent", form.slippage_percent),
        else: fields

    if match?([_, _ | _], pay_with), do: Map.put(fields, "pay_with", form.pay_with), else: fields
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :help

  def title(assigns) do
    ~H"""
    <header class="bid-title">
      <h2>{@title}</h2>
      <details
        :if={@help != []}
        id={"#{@id}-help"}
        class="bid-help"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary aria-label="How bidding works">?</summary>
        <div class="bid-help__panel" {RegentsWeb.Motion.panel("menu")}>{render_slot(@help)}</div>
      </details>
    </header>
    """
  end

  attr :id, :string, required: true
  attr :target, :any, required: true
  attr :form, :map, required: true
  attr :amount_unit, :string, required: true
  attr :pay_with, :list, default: []
  attr :price_unit, :string, required: true
  attr :token_symbol, :string, required: true
  attr :book, AsyncResult, required: true
  attr :supply, :any, default: nil
  attr :rate, :any, default: nil
  attr :balance, :string, default: nil

  def bid_form(assigns) do
    %{form: form, book: book, supply: supply, rate: rate} = assigns
    {fdv_unit, fac} = fdv_currency(assigns.amount_unit, assigns.price_unit, rate)
    mp = max_price(form, book, supply, fac)
    %{ready: ready} = stops = stops(book, form, mp, supply, fac)
    budget_rate = budget_rate(assigns.amount_unit, rate)

    assigns =
      assigns
      |> assign(stops)
      |> assign(
        dollars?: fdv_unit in @dollars,
        fdv_unit: fdv_unit,
        last_stop: @last_stop,
        labels:
          if(match?(%Decimal{}, supply),
            do: Enum.map(@stops, &(&1 |> Decimal.div(supply) |> price_text(fdv_unit))),
            else: []
          ),
        stop_fdvs: Enum.map(@stops, &figure/1),
        price_label: mp && fac && price_text(times(mp, fac), fdv_unit),
        fdv: shown_fdv(form, mp, supply, fac),
        fdv_in_price_unit: mp && supply && times(mp, supply),
        budget_rate: budget_rate,
        budget_usd?: form.amount != "" and budget_rate != :test_network,
        outlook:
          if(ready && mp, do: AuctionBook.outlook(budget(form.amount, assigns), mp, ready)),
        slippage: slippage(assigns.amount_unit, assigns.pay_with, assigns.price_unit)
      )

    ~H"""
    <form
      id={"#{@id}-form"}
      class="bid-form"
      phx-change="bid_form_changed"
      phx-submit="bid_form_changed"
      phx-target={@target}
      phx-hook=".MaxFdv"
      aria-label="Place a bid"
    >
      <input type="hidden" name="basis" value={@form.basis} />
      <input type="hidden" name="price" value={@form.price} />
      <div class="bid-box">
        <div class="bid-box__row">
          <div class="bid-box__main">
            <label class="bid-box__label" for={"#{@id}-amount"}>Max budget</label>
            <input
              id={"#{@id}-amount"}
              class="bid-box__figure"
              name="amount"
              value={@form.amount}
              data-onchain-input="amount"
              phx-debounce="400"
              inputmode="decimal"
              autocomplete="off"
              placeholder="0"
            />
          </div>
          <div class="bid-box__side">
            <fieldset :if={length(@pay_with) > 1} class="bid-switch">
              <legend class="visually-hidden">Pay with</legend>
              <label :for={c <- @pay_with}>
                <input
                  type="radio"
                  name="pay_with"
                  value={c}
                  data-onchain-input="pay_with"
                  checked={@form.pay_with == c}
                /><span>{c}</span>
              </label>
            </fieldset>
            <span class="bid-chip">{@amount_unit}</span>
          </div>
        </div>
        <div class="bid-box__row bid-box__sub">
          <UsdValue.usd :if={@budget_usd?} amount={@form.amount} rate={@budget_rate} />
          <button
            :if={@balance}
            type="button"
            class="bid-box__balance"
            phx-click={
              JS.dispatch("autolaunch:fill", to: "##{@id}-amount", detail: %{value: @balance})
            }
          >Balance {@balance}</button>
        </div>
      </div>
      <div class="bid-box">
        <label class="bid-box__label" for={"#{@id}-max-fdv"}>Max FDV</label>
        <div class="bid-box__fdv">
          <span :if={@dollars?} class="bid-box__figure bid-box__prefix" aria-hidden="true">$</span>
          <input
            id={"#{@id}-max-fdv"}
            class="bid-box__figure"
            name="fdv"
            value={@fdv}
            data-onchain-input="fdv"
            phx-debounce="400"
            inputmode="decimal"
            autocomplete="off"
            placeholder="0"
            aria-describedby={"#{@id}-fdv-unit"}
          />
          <span id={"#{@id}-fdv-unit"} class={["bid-box__unit", @dollars? && "visually-hidden"]}>{@fdv_unit}</span>
        </div>
        <input type="hidden" name="fdv_shown" value={@fdv} />
        <p class="bid-box__sub">
          <span :if={@fdv_in_price_unit && @fdv_unit != @price_unit}>≈
          <TokenDisplay.amount amount={@fdv_in_price_unit} unit={@price_unit} /></span>
          <UsdValue.usd
            :if={@fdv_in_price_unit && @fdv_unit == @price_unit && @rate != :test_network}
            amount={@fdv_in_price_unit}
            rate={@rate}
          />
        </p>
        <div :if={@first_stop} class="bid-slider" style={"--at: #{@at}"}>
          <output class="bid-slider__tip" for={"#{@id}-stop"}>{@price_label &&
            "Price: #{@price_label}"}</output>
          <span class="bid-slider__dots" aria-hidden="true"><i :for={_ <- @first_stop..@last_stop}></i></span>
          <input
            id={"#{@id}-stop"}
            type="range"
            name="stop"
            min={@first_stop}
            max={@last_stop}
            step="1"
            value={@stop}
            phx-debounce="150"
            aria-label="Max FDV"
            aria-valuetext={@price_label && "#{@price_label} per token"}
            data-labels={Jason.encode!(Enum.map(@labels, &"Price: #{&1}"))}
            data-fdvs={Jason.encode!(@stop_fdvs)}
          />
          <input type="hidden" name="stop_shown" value={@stop} />
        </div>
        <p :if={@book.loading} class="bid-box__note">Reading the current price…</p>
        <p :if={@book.failed} class="bid-box__note">
          The current price could not be read just now. Type a max FDV instead.
        </p>
        <p :if={@ready && !@beat} class="bid-box__note">
          Bids have reached the highest price this auction takes.
        </p>
      </div>
      <div class="bid-box bid-box--receive" role="status">
        <span class="bid-box__label">Receive</span>
        <.expected outlook={@outlook} amount={@form.amount} token={@token_symbol} />
      </div>
      <div
        :if={@slippage}
        class={["bid-box", @slippage == :room && "bid-box--unused"]}
        inert={@slippage == :room}
      >
        <label class="bid-box__label" for={"#{@id}-slippage"}>Stock conversion slippage (%)</label>
        <input
          id={"#{@id}-slippage"}
          class="bid-box__figure"
          name={@slippage == :shown && "slippage_percent"}
          value={@form.slippage_percent}
          data-onchain-input={@slippage == :shown && "slippage_percent"}
          disabled={@slippage == :room}
          inputmode="decimal"
          autocomplete="off"
          phx-debounce="400"
          aria-describedby={"#{@id}-slippage-help"}
        />
        <p id={"#{@id}-slippage-help"} class="bid-box__note">
          5% by default. Enter 0–99.99%. A higher percentage accepts fewer stocks for your budget.
        </p>
      </div>
    </form>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".MaxFdv">
      export default {
        mounted() {
          this.el.addEventListener("input", (event) => {
            const slider = event.target
            if (!(slider instanceof HTMLInputElement) || slider.name !== "stop") return
            const stop = Number(slider.value)
            const labels = JSON.parse(slider.dataset.labels || "[]")
            const fdvs = JSON.parse(slider.dataset.fdvs || "[]")
            const tip = slider.parentElement.querySelector(".bid-slider__tip")
            const fdv = this.el.elements.namedItem("fdv")
            const span = Number(slider.max) - Number(slider.min) || 1
            slider.parentElement.style.setProperty("--at", String((stop - Number(slider.min)) / span))
            if (tip && labels[stop]) tip.textContent = labels[stop]
            if (fdv instanceof HTMLInputElement && fdvs[stop] !== undefined) fdv.value = fdvs[stop]
          })
        }
      }
    </script>
    """
  end

  defp slippage(u, pay_with, pu) do
    cond do
      converts?(u, pu) -> :shown
      Enum.any?(pay_with, &converts?(&1, pu)) -> :room
      true -> nil
    end
  end

  defp converts?(u, pu), do: u in @dollars and u != pu

  defp expected(%{outlook: %{reaches?: true, about: about}} = assigns) when is_binary(about) do
    ~H"""
    <p class="bid-box__figure">
      ≈ {TokenDisplay.short(decimal(@outlook.about))} <span class="ticker">{@token}</span>
    </p>
    <p :if={@outlook.at_least} class="bid-box__sub">
      At least <span class="figure__value">{TokenDisplay.short(decimal(@outlook.at_least))}</span>
      if the price rises to your max
    </p>
    """
  end

  defp expected(%{outlook: %{reaches?: true}} = assigns) do
    ~H"""
    <p class="bid-box__sub">
      {if @amount == "", do: "Enter a budget", else: "Your bid starts buying next block"}
    </p>
    """
  end

  defp expected(%{outlook: %{reaches?: false}} = assigns) do
    ~H"""
    <p class="bid-box__sub">Too low to buy right now. Raise your max FDV.</p>
    """
  end

  defp expected(assigns) do
    ~H"""
    <p class="bid-box__sub">Enter a budget and a max FDV</p>
    """
  end

  defp budget(amt, %{amount_unit: u, price_unit: u}), do: amt

  defp budget(amt, %{rate: %Decimal{} = r}),
    do: if(positive?(amt), do: amt |> decimal() |> Decimal.div(r) |> plain(), else: "")

  defp budget(_, _), do: ""
  defp budget_rate(_, :test_network), do: :test_network
  defp budget_rate(u, _) when u in @dollars, do: @one
  defp budget_rate(_, rate), do: rate

  defp stops(book, form, mp, sup, fac) do
    ready = book.ok? && book.result
    beat = ready && ready.price_to_beat
    first = beat && first_stop(beat, sup, fac)
    stop = first && max(shown_stop(form, mp, sup, fac) || first, first)

    %{
      ready: ready,
      beat: beat,
      first_stop: first,
      stop: stop,
      at: first && (stop - first) / max(@last_stop - first, 1)
    }
  end

  defp shown_stop(%{basis: "stop", stop: s}, _, _, _), do: s

  defp shown_stop(_, mp, %Decimal{} = sup, %Decimal{} = fac) when is_binary(mp),
    do: Enum.count(@stops, &(not Decimal.gt?(&1, mp |> times(sup) |> times(fac)))) - 1

  defp shown_stop(_, _, _, _), do: nil

  defp first_stop(beat, %Decimal{} = sup, %Decimal{} = fac) when is_binary(beat) do
    if Decimal.gt?(sup, 0) and Decimal.gt?(fac, 0),
      do: Enum.find_index(@stops, &(not Decimal.lt?(&1, beat |> times(sup) |> times(fac))))
  end

  defp first_stop(_, _, _), do: nil
  defp shown_fdv(%{basis: "fdv", fdv: fdv}, _, _, _), do: fdv

  defp shown_fdv(_, mp, %Decimal{} = sup, %Decimal{} = fac) when is_binary(mp),
    do: mp |> times(sup) |> times(fac) |> figure()

  defp shown_fdv(_, _, _, _), do: ""

  defp price_text(v, u),
    do: if(u in @dollars, do: "$" <> TokenDisplay.short(v), else: "#{TokenDisplay.short(v)} #{u}")

  defp figure(v) do
    cond do
      Decimal.gte?(v, 1000) -> v |> Decimal.round(0) |> grouped()
      Decimal.gte?(v, 1) -> v |> Decimal.round(2) |> Decimal.normalize() |> grouped()
      true -> plain(v)
    end
  end

  defp grouped(v), do: v |> Decimal.to_string(:normal) |> Amounts.grouped()
  defp times(v, by), do: v |> decimal() |> Decimal.mult(by)
  defp positive?(t), do: String.match?(t, @plain) and Decimal.gt?(decimal(t), 0)
  defp decimal(%Decimal{} = v), do: v
  defp decimal(t), do: Decimal.new(t, max_digits: :infinity)
  defp plain(d), do: Decimal.to_string(d, :normal)
end
