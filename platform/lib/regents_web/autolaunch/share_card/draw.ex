defmodule RegentsWeb.Autolaunch.ShareCard.Draw do
  @moduledoc false

  alias Regents.Autolaunch.{Lab, StoredImage}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.MarketData
  alias RegentsWeb.Autolaunch.Components.MarketCard
  alias RegentsWeb.Autolaunch.{TokenDisplay, UsdValue}
  alias Vix.Vips.{Image, Operation}

  @tangerine "#ff5b19"
  @platinum "#e5e3d2"
  @chains %{
    base: %{name: "Base", width: 1280, height: 323.84},
    robinhood: %{name: "Robinhood Chain", width: 1576, height: 207}
  }

  def chain(auction),
    do: if(RobinhoodLab.chain?(auction.chain_id), do: :robinhood, else: :base)

  def chain_name(chain), do: @chains[chain].name
  def mark_width(chain, height), do: round(height * @chains[chain].width / @chains[chain].height)
  def bucket(now), do: now |> DateTime.to_unix() |> div(900) |> Integer.to_string()

  # The chain is :base or :robinhood, never a request's input.
  # sobelow_skip ["Traversal.FileModule"]
  def chain_mark(chain), do: File.read!(share_file("#{chain}.svg"))

  def ticker(%{kind: :stocks} = a),
    do: "$" <> plain(a.token_symbol) <> " / " <> plain(a.quote_token_symbol)

  def ticker(a), do: "$" <> plain(a.token_symbol)

  def rate(auction) do
    case chain(auction) do
      :robinhood ->
        if !RobinhoodLab.test_chain?(),
          do: UsdValue.stock_rate(MarketData.prices(:robinhood), auction.quote_token_symbol)

      :base ->
        if !Lab.test_chain?(), do: UsdValue.rate(auction)
    end
  end

  def money(nil, _, _), do: nil
  def money(amount, %Decimal{} = rate, _), do: UsdValue.dollars(Decimal.mult(amount, rate))
  def money(amount, _, a), do: TokenDisplay.short(amount) <> " " <> a.quote_token_symbol

  def standing(%{state: :active, estimated_end_at: %DateTime{} = ends} = a, now) do
    case DateTime.diff(ends, now) do
      left when left > 0 -> {"Time left", duration(left), @tangerine}
      _ -> {"Status", MarketCard.state_label(a.state), @platinum}
    end
  end

  def standing(a, _), do: {"Status", MarketCard.state_label(a.state), @platinum}

  defp duration(s) when s >= 86_400, do: "#{div(s, 86_400)}d #{div(rem(s, 86_400), 3_600)}h"
  defp duration(s) when s >= 3_600, do: "#{div(s, 3_600)}h #{div(rem(s, 3_600), 60)}m"
  defp duration(s), do: "#{max(div(s, 60), 1)}m"

  def color(c) when is_binary(c),
    do: if(Regex.match?(~r/\A#[0-9a-fA-F]{6}\z/, c), do: c, else: @tangerine)

  def color(_), do: @tangerine

  def logo(auction, size) do
    case StoredImage.bytes(auction.image) do
      {:ok, bytes} ->
        with {:ok, img} <-
               Operation.thumbnail_buffer(bytes, size,
                 height: size,
                 crop: :VIPS_INTERESTING_CENTRE
               ),
             do: Image.write_to_buffer(img, ".png")

      :error ->
        {:ok, nil}
    end
  end

  # The ticker names a file the site ships, never a request's input.
  # sobelow_skip ["Traversal.FileModule"]
  def stock_logo(ticker, size) do
    folder = Application.app_dir(:regents, "priv/static/images/autolaunch/stocks")

    found =
      Enum.find_value([{".svg", "image/svg+xml"}, {".png", "image/png"}], fn {ext, type} ->
        case File.read(Path.join(folder, ticker <> ext)) do
          {:ok, bytes} -> {type, bytes}
          _ -> nil
        end
      end)

    if found, do: disc(elem(found, 0), elem(found, 1), size), else: {:ok, nil}
  end

  defp disc(type, bytes, size) do
    inner = round(size * 0.62)
    edge = div(size - inner, 2)

    svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{size}" height="#{size}">
      <circle cx="#{size / 2}" cy="#{size / 2}" r="#{size / 2}" fill="#{@platinum}"/>
      <image x="#{edge}" y="#{edge}" width="#{inner}" height="#{inner}" href="data:#{type};base64,#{Base.encode64(bytes)}"/>
    </svg>
    """

    with {:ok, {image, _}} <- Operation.svgload_buffer(svg),
         do: Image.write_to_buffer(image, ".png")
  end

  def plain(words) do
    words
    |> String.replace(
      ~r/[\p{Cc}\p{Cf}\p{Co}\p{Cs}\p{So}\x{FE00}-\x{FE0F}\x{1F3FB}-\x{1F3FF}]/u,
      ""
    )
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  def fit(words, size, color, max) do
    with {:ok, layer} <- layer(words, size, color) do
      if Image.width(layer) <= max or String.length(words) <= 1 do
        {:ok, layer}
      else
        g = String.graphemes(words)
        cut(g, min(floor(length(g) * max / Image.width(layer)), length(g) - 1), size, color, max)
      end
    end
  end

  defp cut(graphemes, keep, size, color, max) do
    words = (graphemes |> Enum.take(max(keep, 1)) |> Enum.join() |> String.trim_trailing()) <> "…"

    with {:ok, layer} <- layer(words, size, color) do
      if Image.width(layer) <= max or keep <= 1,
        do: {:ok, layer},
        else: cut(graphemes, keep - 1, size, color, max)
    end
  end

  def figure_ok(value, color, max, [size | smaller]) do
    with {:ok, layer} <- layer(value, size, color) do
      cond do
        Image.width(layer) <= max -> {:ok, layer}
        smaller != [] -> figure_ok(value, color, max, smaller)
        true -> figure_ok(value, color, max, [div(size * max, Image.width(layer))])
      end
    end
  end

  def sized(words, color, max, [size]), do: fit(words, size, color, max)

  def sized(words, color, max, [size | smaller]) do
    with {:ok, layer} <- layer(words, size, color) do
      if Image.width(layer) <= max, do: {:ok, layer}, else: sized(words, color, max, smaller)
    end
  end

  def layer(words, size, color) do
    with {:ok, {layer, _}} <-
           Operation.text(~s|<span foreground="#{color}">#{escape(words)}</span>|,
             font: "Geist Serif #{size}",
             fontfile: share_file("GeistSerif-Regular.ttf"),
             rgba: true,
             dpi: 72
           ),
         do: {:ok, layer}
  end

  defp share_file(name),
    do: Application.app_dir(:regents, ["priv", "autolaunch", "share_card", name])

  defp escape(words), do: words |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
