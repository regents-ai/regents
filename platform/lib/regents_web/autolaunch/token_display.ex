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

  @mark_split ~r/((?<![\w.])\d(?:[\d,]|\.(?=\d))*(?!\w)|\b[\p{L}\p{N}_]+\b)/u
  @mark_number ~r/\A\d(?:[\d,]|\.(?=\d))*\z/u
  defp marks(text, tickers) do
    ticker_set =
      tickers
      |> Enum.reject(&(&1 in [nil, ""]))
      |> MapSet.new()

    @mark_split
    |> Regex.split(text, include_captures: true, trim: true)
    |> Enum.map(&classify_mark(&1, ticker_set))
    |> coalesce_marks()
  end

  defp classify_mark(piece, ticker_set) do
    cond do
      Regex.match?(@mark_number, piece) -> {piece, nil}
      MapSet.member?(ticker_set, piece) -> {nil, piece}
      true -> piece
    end
  end

  defp coalesce_marks([{value, nil}, " ", {nil, ticker} | rest]) do
    [{value, ticker} | coalesce_marks(rest)]
  end

  defp coalesce_marks([left, right | rest]) when is_binary(left) and is_binary(right) do
    coalesce_marks([left <> right | rest])
  end

  defp coalesce_marks([head | rest]), do: [head | coalesce_marks(rest)]
  defp coalesce_marks([]), do: []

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
