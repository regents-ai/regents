defmodule RegentsWeb.Autolaunch.Components.StockSelect do
  @moduledoc false
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias RegentChain.Address
  alias Regents.Autolaunch.Stocks.Assets
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, CreateForm}
  alias RegentsWeb.Autolaunch.UsdValue

  @logo_dir Application.app_dir(:regents, "priv/static/images/autolaunch/stocks")
  @logo_files @logo_dir |> File.ls!() |> Enum.sort()
  @logos for f <- @logo_files,
             Path.extname(f) in ~w(.svg .png),
             into: %{},
             do: {Path.rootname(f), "/images/autolaunch/stocks/" <> f}
  @sorts [
    {"alphabetical", "Alphabetical"},
    {"volume", "Trading Volume"},
    {"added", "Recently Added"}
  ]

  def __mix_recompile__?, do: @logo_dir |> File.ls!() |> Enum.sort() != @logo_files
  def sorts, do: Enum.map(@sorts, &elem(&1, 0))

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :value, :string, default: ""
  attr :chain, :atom, required: true, values: [:base, :robinhood]
  attr :stocks, :any, required: true
  attr :sort, :string, default: "alphabetical"
  attr :sort_event, :string, required: true
  attr :form, :string, required: true
  attr :retry_event, :string, required: true

  def stock_select(%{stocks: :unread} = assigns) do
    ~H"""
    <div id={"#{@id}-unread"} class="stock-select">
      <div class="stock-select__unread" role="alert">
        <p>The stock list couldn’t be read right now.</p>
        <button type="button" class="rg-button rg-button--secondary" phx-click={@retry_event}>
          <span class="rg-button__label">Try again</span>
        </button>
      </div>
    </div>
    """
  end

  def stock_select(assigns) do
    stocks = assigns.stocks |> Enum.map(&card/1) |> ordered(assigns.sort)

    assigns =
      assign(assigns,
        stocks: stocks,
        sorts: @sorts,
        selected: Enum.find(stocks, &Address.equal?(assigns.value, &1.address))
      )

    ~H"""
    <div
      id={@id}
      class="stock-select"
      phx-hook="MotionPanels"
      phx-click-away={CreateForm.close_menu(@id)}
      phx-window-keydown={CreateForm.close_menu(@id)}
      phx-key="Escape"
    >
      <button
        type="button"
        id={"#{@id}-button"}
        class="stock-select__button"
        aria-haspopup="dialog"
        aria-expanded="false"
        aria-controls={"#{@id}-list"}
        phx-mounted={JS.ignore_attributes(["aria-expanded"])}
        phx-click={CreateForm.toggle_menu(@id)}
      >
        <%= if @selected do %>
          <.stock_logo stock={@selected} />
          <span class="stock-select__symbol">{@selected.symbol}</span>
          <span class="stock-select__name" title={@selected.name}>{@selected.name}</span>
        <% else %>
          <span class="stock-select__placeholder">Choose a stock</span>
        <% end %>
        <Regent.Icons.icon name="chevron-down" class="stock-select__chevron" />
      </button>
      <AutolaunchHelpers.stock_identity
        :if={@selected}
        id={"#{@id}-chosen"}
        class="stock-select__chosen"
        chain={@chain}
        address={@selected.address}
      />
      <div
        id={"#{@id}-list"}
        class="stock-select__list stock-gallery"
        hidden
        {RegentsWeb.Motion.panel("menu", ["hidden"])}
      >
        <div
          id={"#{@id}-gallery"}
          class="stock-gallery__body"
          phx-hook=".StockGallery"
          data-close={CreateForm.close_menu(@id)}
          data-button={"#{@id}-button"}
        >
          <input
            type="search"
            id={"#{@id}-search"}
            class="stock-gallery__search"
            form=""
            placeholder="Search stocks"
            aria-label="Search stocks"
            aria-controls={"#{@id}-cards"}
            autocomplete="off"
            phx-update="ignore"
            data-stock-search
          />
          <div class="stock-gallery__sorts" role="group" aria-label="Sort stocks">
            <button
              :for={{key, label} <- @sorts}
              type="button"
              class="stock-gallery__sort"
              aria-pressed={to_string(@sort == key)}
              phx-click={JS.push(@sort_event, value: %{by: key})}
            >
              {label}
            </button>
          </div>
          <fieldset id={"#{@id}-cards"} class="stock-gallery__cards">
            <legend class="visually-hidden">Paired stock</legend>
            <% total_stocks = length(@stocks) %>
            <% visible_stocks =
              if total_stocks > 60 do
                base = Enum.take(@stocks, 60)

                if @selected && not Enum.any?(base, &Address.equal?(&1.address, @selected.address)) do
                  [@selected | Enum.take(base, 59)]
                else
                  base
                end
              else
                @stocks
              end %>
            <div
              :for={s <- visible_stocks}
              id={"#{@id}-card-#{String.downcase(s.address)}"}
              class="stock-card"
              data-search={s.search}
              phx-mounted={JS.ignore_attributes(["hidden"])}
            >
              <label class="stock-card__choice">
                <input
                  type="radio"
                  name={@name}
                  form={@form}
                  value={s.address}
                  checked={Address.equal?(@value, s.address)}
                />
                <.stock_logo stock={s} />
                <span class="stock-card__names">
                  <span class="stock-select__symbol">{s.symbol}</span>
                  <span class="stock-select__name" title={s.name}>{s.name}</span>
                </span>
                <span :if={s.volume} class="stock-card__volume">{volume_line(s.volume)}</span>
              </label>
              <AutolaunchHelpers.stock_identity
                id={"#{@id}-identity-#{String.downcase(s.address)}"}
                class="stock-card__identity"
                chain={@chain}
                address={s.address}
              />
            </div>
            <p :if={total_stocks > length(visible_stocks)} class="stock-gallery__empty">
              Showing {AutolaunchHelpers.grouped_int(length(visible_stocks))} of {AutolaunchHelpers.grouped_int(
                total_stocks
              )} stocks.
            </p>
          </fieldset>
          <p
            :if={@stocks != []}
            id={"#{@id}-no-match"}
            class="stock-gallery__empty"
            role="status"
            hidden
            data-stock-empty
            phx-mounted={JS.ignore_attributes(["hidden"])}
          >
            No stocks match your search.
          </p>
          <p :if={@stocks == []} id={"#{@id}-none"} class="stock-gallery__empty" role="status">
            No stocks are offered on this chain right now.
          </p>
        </div>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".StockGallery">
      export default {
        mounted() {
          this.search = this.el.querySelector("[data-stock-search]")
          this.search.addEventListener("input", () => this.narrow())
          this.el.addEventListener("click", e => {
            if (e.detail > 0 && e.target.closest(".stock-card__choice")) this.js().exec(this.el.dataset.close)
          })
          this.el.addEventListener("keydown", e => {
            if (e.key === "Enter" && e.target.type === "radio") {
              e.preventDefault()
              this.js().exec(this.el.dataset.close)
              document.getElementById(this.el.dataset.button).focus()
            }
          })
        },
        updated() { this.narrow() },
        narrow() {
          const words = this.search.value.trim().toLowerCase()
          const cards = [...this.el.querySelectorAll("[data-search]")]
          cards.forEach(c => { c.hidden = words !== "" && !c.dataset.search.includes(words) })
          const empty = this.el.querySelector("[data-stock-empty]")
          if (empty) empty.hidden = cards.some(c => !c.hidden)
        }
      }
    </script>
    """
  end

  defp card(s),
    do: %{
      address: s.address,
      symbol: s.symbol,
      name: s.name,
      volume: weekly_volume(s),
      added_at: s.offered_at,
      search: String.downcase("#{s.search_text} #{s.address}")
    }

  defp weekly_volume(%{
         weekly_volume_usd: %Decimal{} = usd,
         weekly_volume_complete: c?,
         weekly_volume_through: t
       }),
       do:
         if(Decimal.gt?(usd, 0) and Date.diff(Date.utc_today(), t) <= 2,
           do: %{usd: usd, complete?: c?, through: t}
         )

  defp weekly_volume(_), do: nil

  defp ordered(ss, "volume"),
    do:
      Enum.sort_by(
        ss,
        &{is_nil(&1.volume), -((&1.volume && Decimal.to_float(&1.volume.usd)) || 0), &1.symbol}
      )

  defp ordered(ss, "added"),
    do:
      Enum.sort_by(
        ss,
        &{is_nil(&1.added_at),
         &1.added_at && -(&1.added_at |> DateTime.to_date() |> Date.to_gregorian_days()),
         &1.symbol}
      )

  defp ordered(ss, "alphabetical"), do: Enum.sort_by(ss, & &1.symbol)

  defp volume_line(%{usd: usd, complete?: c?, through: t}) do
    week =
      if t == Date.add(Date.utc_today(), -1),
        do: "past week",
        else: "week to #{Calendar.strftime(t, "%-d %b")}"

    "#{UsdValue.dollars(usd)}#{if c?, do: "", else: "+"} #{week}"
  end

  attr :stock, :map, required: true

  def stock_logo(assigns) do
    ticker = Assets.ticker(assigns.stock.symbol)
    assigns = assign(assigns, ticker: ticker, logo: Map.get(@logos, ticker))

    ~H"""
    <span class="stock-logo" aria-hidden="true">
      <img
        :if={@logo}
        src={@logo}
        alt=""
        width="20"
        height="20"
        loading="lazy"
        data-img-fallback="monogram"
      />
      <span hidden={not is_nil(@logo)} data-img-fallback-target>{String.slice(@ticker, 0, 2)}</span>
    </span>
    """
  end
end
