defmodule RegentsWeb.Autolaunch.Components.PriceChart do
  @moduledoc false
  use Phoenix.Component
  alias RegentsWeb.Autolaunch.TokenDisplay

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :history, :map, required: true
  attr :unit, :string, required: true
  attr :color, :string, default: nil
  attr :count_label, :string, default: "Trades"

  def price_chart(%{history: %{points: [_, _ | _]}} = assigns) do
    ~H"""
    <figure
      id={@id}
      class="price-chart"
      phx-hook="PriceChart"
      data-points={Jason.encode!(steps(@history.points))}
      data-times={@history.times && Jason.encode!(@history.times)}
      style={@color && "--image-color: #{@color}"}
    >
      <figcaption class="price-chart__caption">
        <span>{@label}</span>
        <span class="price-chart__change">{change(@history.points)}</span>
        <span
          :if={@history.times}
          id={"#{@id}-scale"}
          class="price-chart__scale"
          role="radiogroup"
          aria-label="Line"
          phx-update="ignore"
        >
          <label><input type="radio" name={"#{@id}-scale"} value="points" checked /><span>Trades</span></label>
          <label><input type="radio" name={"#{@id}-scale"} value="times" /><span>Time</span></label>
        </span>
      </figcaption>
      <canvas id={"#{@id}-line"} class="price-chart__line" phx-update="ignore" aria-hidden="true"></canvas>
      <dl class="price-chart__facts">
        <div>
          <dt>Low</dt><dd><TokenDisplay.price amount={plain(@history.low)} unit={@unit} /></dd>
        </div>
        <div>
          <dt>High</dt><dd><TokenDisplay.price amount={plain(@history.high)} unit={@unit} /></dd>
        </div>
        <div>
          <dt>{@count_label}</dt><dd>
            {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(@history.trades)}
          </dd>
        </div>
      </dl>
    </figure>
    """
  end

  def price_chart(assigns), do: ~H""

  attr :id, :string, required: true
  attr :points, :list, required: true
  attr :follow, :string, default: nil

  slot :level, required: true do
    attr :price, :float, required: true
    attr :name, :string
    attr :dotted, :boolean
  end

  def price_line(assigns) do
    ~H"""
    <figure id={@id} class="price-line">
      <figcaption class="price-chart__caption">
        <span>30 days</span>
        <span :if={@points} class="price-chart__change">{change(@points)}</span>
      </figcaption>
      <div
        :if={@points}
        id={"#{@id}-plot"}
        class="price-line__plot"
        phx-hook="PriceLine"
        data-points={Jason.encode!(@points)}
        data-levels={Jason.encode!(Enum.map(@level, & &1.price))}
        data-follow={@follow}
      >
        <canvas id={"#{@id}-line"} phx-update="ignore" aria-hidden="true"></canvas>
        <div id={"#{@id}-levels"} class="price-line__levels" phx-update="ignore" aria-hidden="true">
          <span
            :for={level <- @level}
            class={["price-line__level", level[:dotted] && "price-line__level--dotted"]}
            data-level=""
            hidden
          >
            <span><small :if={level[:name]} class="price-line__name">{level.name}</small><span data-figure></span></span>
          </span>
        </div>
      </div>
      <div :if={!@points} id={"#{@id}-empty"} class="price-line__plot"></div>
    </figure>
    """
  end

  attr :id, :string, required: true
  attr :pool, Phoenix.LiveView.AsyncResult, required: true
  attr :color, :string, default: nil

  def pool_chart(%{pool: %{ok?: true, result: %{prices: %{points: [_, _ | _]}}}} = assigns) do
    ~H"""
    <Regent.Structure.panel class="token-page__chart">
      <.price_chart
        id={@id}
        label="Since the pool opened"
        history={@pool.result.prices}
        unit={@pool.result.currency.symbol}
        color={@color}
      />
    </Regent.Structure.panel>
    """
  end

  def pool_chart(%{pool: %{ok?: false, loading: loading}} = assigns) when loading != nil do
    ~H"""
    <Regent.Structure.panel class="token-page__chart">
      <div class="price-chart" role="status">
        <span class="visually-hidden">Reading the price</span>
        <span class="loading-block price-chart__caption-reading" aria-hidden="true"></span>
        <span class="loading-block price-chart__line" aria-hidden="true"></span>
        <span class="loading-block price-chart__facts-reading" aria-hidden="true"></span>
      </div>
    </Regent.Structure.panel>
    """
  end

  def pool_chart(assigns) do
    ~H"""
    <Regent.Structure.panel class="token-page__chart">
      <div class="price-chart" role="status">
        <span class="price-chart__caption">Since the pool opened</span>
        <span class="price-chart__line price-chart__empty">
          {if @pool.failed,
            do: "Price history is unavailable.",
            else: "The chart needs two recorded prices."}
        </span>
        <span aria-hidden="true"></span>
      </div>
    </Regent.Structure.panel>
    """
  end

  def change(points) do
    case move(points) do
      {:up, pct} -> "Up #{pct}%"
      {:down, pct} -> "Down #{pct}%"
      :unchanged -> "Unchanged"
    end
  end

  def move([[_, first] | _]) when not is_number(first) or first == 0 or first == 0.0,
    do: :unchanged

  def move([[_, first] | _] = points) do
    [_, last] = List.last(points)
    pct = Float.round((last / first - 1) * 100, 1)

    cond do
      pct > 0 -> {:up, pct}
      pct < 0 -> {:down, abs(pct)}
      true -> :unchanged
    end
  end

  def move(_), do: :unchanged

  defp steps(points), do: Enum.with_index(points, fn [_, price], step -> [step, price] end)

  defp plain(price) do
    d = Decimal.from_float(price)
    %Decimal{coef: coef, exp: exp} = Decimal.normalize(d)

    d
    |> Decimal.round(6 - length(Integer.digits(coef)) - exp)
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
  end
end
