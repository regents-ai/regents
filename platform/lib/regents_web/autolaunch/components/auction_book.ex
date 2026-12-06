defmodule RegentsWeb.Autolaunch.Components.AuctionBook do
  @moduledoc false
  use Phoenix.Component
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}

  def standing_label(:in), do: "Buying"
  def standing_label(:sharing), do: "Sharing at the current price"
  def standing_label(:outbid), do: "Outbid"

  attr :price, :any, required: true
  attr :unit, :string, required: true

  def outbid_status(assigns) do
    ~H"""
    <p class="auction-book__outbid">
      <strong>Outbid: no longer buying.</strong>
      You keep what you've bought so far. Bid again above
      <TokenDisplay.price amount={@price} unit={@unit} /> to keep buying.
    </p>
    """
  end

  attr :id, :string, required: true
  attr :status, :any, required: true
  attr :unit, :string, required: true
  attr :usd_rate, :any, required: true
  attr :ends_at, :any, required: true

  def return_line(%{status: :now} = assigns) do
    ~H"""
    <p id={@id} class="auction-book__back">Your unspent money can come back now.</p>
    """
  end

  def return_line(%{status: {:minimum, missing}} = assigns) do
    assigns = assign(assigns, :missing, missing)

    ~H"""
    <p id={@id} class="auction-book__back">
      Your money can come back once the auction reaches its minimum
      (<TokenDisplay.written value={shortfall(@missing)} unit={@unit} />
      <UsdValue.usd
        amount={@missing}
        rate={@usd_rate}
      /> to go), or after it ends<.ends_at id={@id} at={@ends_at} />.
    </p>
    """
  end

  def return_line(%{status: :record} = assigns) do
    ~H"""
    <p id={@id} class="auction-book__back">
      The price has passed your limit. Withdrawing first records the new price on the auction (one extra wallet confirmation).
    </p>
    """
  end

  def return_line(%{status: :buying} = assigns) do
    ~H"""
    <p id={@id} class="auction-book__back">
      Your limit equals the current price, so your bid is still buying. Your money can come back after the auction ends<.ends_at
        id={@id}
        at={@ends_at}
      />.
    </p>
    """
  end

  defp shortfall(missing) do
    exact = Decimal.new(missing, max_digits: :infinity)
    shown = TokenDisplay.short(missing)
    cut = shown |> String.replace(",", "") |> Decimal.new()

    if Decimal.eq?(cut, exact),
      do: shown,
      else: cut |> Decimal.add(Decimal.new(1, 1, cut.exp)) |> RegentFormat.amount()
  end

  attr :id, :string, required: true
  attr :at, :any, required: true

  defp ends_at(%{at: nil} = assigns), do: ~H""

  defp ends_at(assigns) do
    ~H"""
    <script :type={Phoenix.LiveView.ColocatedHook} name=".LocalTime">
      export default {
        mounted() { this.show() },
        updated() { this.show() },
        show() {
          this.el.textContent = new Date(this.el.dateTime).toLocaleString([], {
            weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit"
          })
        }
      }
    </script>
    {" at "}<time
      id={"#{@id}-end"}
      phx-hook=".LocalTime"
      datetime={DateTime.to_iso8601(@at)}
    >{Calendar.strftime(@at, "%a %b %-d, %H:%M UTC")}</time>
    """
  end

  attr :bid_form, :string, required: true
  attr :return_to, :string, default: nil

  def outbid_banner(assigns) do
    ~H"""
    <section id="auction-outbid" class="auction-outbid-banner" aria-label="You were outbid">
      <p>
        <strong>You were outbid.</strong>
        The price passed the most your bid pays per token, so it has stopped buying. You keep what it bought so far.
      </p>
      <p class="auction-outbid-banner__links">
        <a href={"##{@bid_form}"}>Bid again</a>
        <a :if={@return_to} href={"##{@return_to}"}>See my outbid bid</a>
      </p>
    </section>
    """
  end

  def graduated_bid_status(:in), do: "Won"
  def graduated_bid_status(:outbid), do: "Outbid: return it to get the rest back"
  def graduated_bid_status(standing), do: standing_label(standing)
end
