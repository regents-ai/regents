defmodule RegentsWeb.Autolaunch.TokenDisplay do
  @moduledoc false
  use Phoenix.Component

  attr :amount, :string, default: nil
  attr :unit, :string, required: true

  def amount(%{amount: nil} = assigns) do
    ~H"""
    —
    """
  end

  def amount(assigns),
    do: assigns |> assign(exact: assigns.amount, shown: short(assigns.amount)) |> figure()

  attr :amount, :string, default: nil
  attr :unit, :string, default: nil
  attr :fallback, :string, default: "No price yet"

  def price(%{amount: amount} = assigns) when is_nil(amount) or amount == "" do
    ~H"""
    {@fallback}
    """
  end

  def price(assigns) do
    shown = short(assigns.amount)
    assigns |> assign(exact: shown, shown: shown) |> figure()
  end

  attr :amount, :string, required: true
  attr :unit, :string, default: nil

  def tokens(assigns),
    do: assigns |> assign(exact: assigns.amount, shown: short(assigns.amount)) |> figure()

  attr :value, :string, required: true
  attr :unit, :string, default: nil

  def written(assigns),
    do: assigns |> assign(exact: assigns.value, shown: assigns.value) |> figure()

  @plain_decimal ~r/\A-?(?:0|[1-9]\d*)(?:\.\d+)?\z/

  def short(%Decimal{} = amount), do: RegentFormat.amount(amount)

  def short(amount) when is_binary(amount) do
    if Regex.match?(@plain_decimal, amount) do
      {decimal, ""} = Decimal.parse(amount, max_digits: :infinity)
      RegentFormat.amount(decimal)
    else
      amount
    end
  end

  attr :text, :string, required: true
  attr :tickers, :list, default: []

  def marked(assigns) do
    assigns = assign(assigns, :parts, marks(assigns.text, assigns.tickers))

    ~H"""
    <.mark :for={part <- @parts} part={part} />
    """
  end

  @number "(?<![\\w.])\\d(?:[\\d,]|\\.(?=\\d))*(?!\\w)"

  defp marks(text, tickers) do
    pattern = Regex.compile!("(#{@number})(?: (#{names(tickers)}))?|(#{names(tickers)})", "u")

    pattern
    |> Regex.split(text, include_captures: true, trim: true)
    |> Enum.map(fn piece ->
      case Regex.run(pattern, piece) do
        [^piece, value] -> {value, nil}
        [^piece, value, ticker] -> {value, ticker}
        [^piece, "", "", ticker] -> {nil, ticker}
        _text -> piece
      end
    end)
  end

  defp names(tickers) do
    case Enum.reject(tickers, &(&1 in [nil, ""])) do
      [] -> "(?!)"
      named -> "\\b(?:#{Enum.map_join(named, "|", &Regex.escape/1)})\\b"
    end
  end

  defp mark(%{part: {nil, _ticker}} = assigns) do
    ~H"""
    <span class="ticker">{elem(@part, 1)}</span>
    """
  end

  defp mark(%{part: {_value, nil}} = assigns) do
    ~H"""
    <span class="figure__value">{elem(@part, 0)}</span>
    """
  end

  defp mark(%{part: {_value, _ticker}} = assigns) do
    ~H"""
    <span class="figure"><span class="figure__value">{elem(@part, 0)}</span>{" "}<span class="figure__unit">{elem(
      @part,
      1
    )}</span></span>
    """
  end

  defp mark(assigns) do
    ~H"""
    {@part}
    """
  end

  defp figure(%{exact: same, shown: same} = assigns) do
    ~H"""
    <span class="figure"><span class="figure__value" data-count>{@shown}</span><.unit unit={@unit} /></span>
    """
  end

  defp figure(assigns) do
    assigns =
      assign(assigns, :label, Enum.join([plain(assigns.exact), assigns.unit] -- [nil], " "))

    ~H"""
    <span class="figure" aria-hidden="true" title={@label}><span class="figure__value" data-count>{@shown}</span><.unit unit={
      @unit
    } /></span><span class="visually-hidden">{@label}</span>
    """
  end

  defp plain(%Decimal{} = amount), do: Decimal.to_string(amount, :normal)
  defp plain(text), do: text
  defp unit(%{unit: nil} = assigns), do: ~H""

  defp unit(assigns) do
    ~H"""
    {" "}<span class="figure__unit">{@unit}</span>
    """
  end
end
