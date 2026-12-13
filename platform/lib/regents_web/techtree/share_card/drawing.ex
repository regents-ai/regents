defmodule RegentsWeb.Techtree.ShareCard.Drawing do
  @moduledoc false
  alias Vix.Vips.{Image, Operation}

  @crown_box {31, 46, 178, 106}
  @crown_squares [{31, 46}, {103, 46}, {175, 46}] ++
                   for(y <- [82, 118], x <- [31, 67, 103, 139, 175], do: {x, y})

  def crown_svg(x, y, width, color) do
    {left, top, box_w, _box_h} = @crown_box

    squares =
      Enum.map_join(@crown_squares, fn {sx, sy} ->
        ~s|<rect x="#{sx}" y="#{sy}" width="34" height="34"/>|
      end)

    ~s|<g fill="#{color}" transform="translate(#{x} #{y}) scale(#{width / box_w}) translate(#{-left} #{-top})">#{squares}</g>|
  end

  def svg!(svg) do
    {:ok, {image, _flags}} = Operation.svgload_buffer(svg)
    image
  end

  def flat(base, layers) do
    {:ok, image} =
      Operation.composite(
        [base | Enum.map(layers, &elem(&1, 0))],
        List.duplicate(:VIPS_BLEND_MODE_OVER, length(layers)),
        x: Enum.map(layers, &elem(&1, 1)),
        y: Enum.map(layers, &elem(&1, 2))
      )

    image
  end

  def wrap(words, kind, size, color, max, max_lines) do
    case String.split(words, " ", trim: true) do
      [] ->
        [layer("Techtree Output", kind, size, color)]

      [first | rest] ->
        lines = wrap_lines(first, rest, kind, size, color, max)
        {kept, overflow} = Enum.split(lines, max_lines)
        visible = if overflow == [], do: kept, else: List.update_at(kept, -1, &(&1 <> "…"))
        Enum.map(visible, &fit(&1, kind, size, color, max))
    end
  end

  defp wrap_lines(first, rest, kind, size, color, max) do
    rest
    |> Enum.reduce([first], fn word, [line | done] ->
      longer = line <> " " <> word

      if Image.width(layer(longer, kind, size, color)) <= max,
        do: [longer | done],
        else: [word, line | done]
    end)
    |> Enum.reverse()
  end

  def fit(words, kind, size, color, max) do
    img = layer(words, kind, size, color)

    if Image.width(img) <= max do
      img
    else
      graphemes = String.graphemes(words)
      keep = min(div(length(graphemes) * max, max(Image.width(img), 1)), length(graphemes) - 1)
      cut(graphemes, max(keep, 1), {kind, size, color, max})
    end
  end

  defp cut(graphemes, keep, {kind, size, color, max} = style) do
    shown = (graphemes |> Enum.take(keep) |> Enum.join() |> String.trim_trailing()) <> "…"
    img = layer(shown, kind, size, color)

    if Image.width(img) <= max or keep <= 1,
      do: img,
      else: cut(graphemes, keep - 1, style)
  end

  def layer(words, kind, size, color) do
    spacing = if kind == :label, do: ~s| letter_spacing="#{round(size * 0.14 * 1024)}"|, else: ""

    {img, _flags} =
      Operation.text!(
        ~s|<span foreground="#{color}"#{spacing}>#{escape(words)}</span>|,
        font: "Geist Serif #{size}",
        fontfile: font_file(),
        rgba: true,
        dpi: 72
      )

    img
  end

  defp font_file,
    do:
      Application.app_dir(:regents, ["priv", "techtree", "share_card", "GeistSerif-Regular.ttf"])

  defp escape(words), do: words |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
