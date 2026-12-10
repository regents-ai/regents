defmodule RegentsWeb.PaperProDaily.ShareCard do
  @moduledoc """
  Dynamic 1200x630 Open Graph / X share cards for Paper Pro Daily, the
  Interactive Research Map (including topic-filtered views like `?topic=swarms`),
  and individual paper analyses, composited over native vgpu-shaders plates.
  """

  alias RegentsWeb.PaperProDaily.Reading
  alias RegentsWeb.PublicDocuments
  alias Vix.Vips.{Image, Operation}

  @width 1200
  @height 630
  @margin 66
  @text_width @width - 2 * @margin
  @map_text_width 690
  @ground 11
  @ink "#F7F5EF"
  @muted "#CBD5E1"
  @subtle "#94A3B8"
  @cyan "#7DD3FC"
  @violet "#C4B5FD"
  @title_sizes [58, 50, 44, 38, 32]
  @map_title_sizes [58, 50, 44, 38]
  @title_height 255
  @map_title_height 170

  @doc "The feed's 1200x630 vGPU share card, optionally including live archive count."
  def page(paper_count \\ nil) do
    subline =
      if is_integer(paper_count) and paper_count > 0 do
        "#{paper_count} curated AI research papers · Interactive Research Map"
      else
        "Curated AI research papers · Interactive Research Map"
      end

    ground(:feed)
    |> place(text("PAPER PRO DAILY", @cyan, 21, @text_width), 146)
    |> place(
      text("Daily Research Papers\nReviewed by ChatGPT Pro", @ink, 54, @text_width),
      192
    )
    |> place(text(subline, @muted, 24, @text_width), 356)
    |> png()
  end

  @doc "The Interactive Research Map's 1200x630 vGPU share card (unfiltered or by topic)."
  def map(exploration \\ nil)

  def map(%{graph: %{clusters: clusters}, results: results, filters: %{topic: topic}})
      when is_binary(topic) and topic != "" do
    label = topic_label(clusters, topic)
    count = length(results)
    noun = if count == 1, do: "paper", else: "papers"
    headline = "#{count} #{label} research #{noun}"

    card =
      ground(:map)
      |> place(text("TOPIC CLUSTER · #{String.upcase(label)}", @violet, 21, @map_text_width), 138)
      |> place(fit_title(headline, @map_title_sizes, @map_text_width, @map_title_height), 182)
      |> place(
        text(
          "Reviewed by ChatGPT Pro · Mapped by position & relationship",
          @muted,
          21,
          @map_text_width
        ),
        326
      )

    results
    |> Enum.take(2)
    |> Enum.with_index()
    |> Enum.reduce(card, fn {paper, idx}, acc ->
      preview = "• " <> truncate(paper.title, 58)
      place(acc, text(preview, @subtle, 19, @map_text_width), 382 + idx * 36)
    end)
    |> png()
  end

  def map(%{graph: %{clusters: clusters}, results: results}) do
    total = length(results)
    cluster_count = max(length(clusters), 8)

    headline =
      if total > 0 do
        "#{total} AI research papers\nacross #{cluster_count} clusters"
      else
        "AI Research Map\nacross 8 clusters"
      end

    ground(:map)
    |> place(text("INTERACTIVE RESEARCH MAP", @violet, 21, @map_text_width), 144)
    |> place(text(headline, @ink, 52, @map_text_width), 188)
    |> place(
      text(
        "Agent Teams · Harnesses · Learning · Science\nMemory · Systems · Security · Economics",
        @muted,
        21,
        @map_text_width
      ),
      358
    )
    |> png()
  end

  def map(_other) do
    ground(:map)
    |> place(text("INTERACTIVE RESEARCH MAP", @violet, 21, @map_text_width), 144)
    |> place(text("AI Research Map\nacross 8 clusters", @ink, 52, @map_text_width), 188)
    |> place(
      text(
        "Agent Teams · Harnesses · Learning · Science\nMemory · Systems · Security · Economics",
        @muted,
        21,
        @map_text_width
      ),
      358
    )
    |> png()
  end

  @doc "An individual paper's 1200x630 vGPU share card: eyebrow, title, and authors."
  def paper(paper) do
    eyebrow =
      case Map.get(paper, :date) do
        %Date{} = date -> "PAPER PRO DAILY · #{Date.to_iso8601(date)}"
        _ -> String.upcase(PublicDocuments.paper_share_heading())
      end

    card =
      ground(:feed)
      |> place(text(eyebrow, @cyan, 21, @text_width), 132)
      |> place(fit_title(paper.title, @title_sizes, @text_width, @title_height), 176)

    case Reading.byline(paper) do
      "" ->
        png(card)

      byline ->
        byline_img = text(truncate(byline, 92), @muted, 23, @text_width)
        top = min(468, 524 - Image.height(byline_img))
        card |> place(byline_img, top) |> png()
    end
  end

  defp ground(kind) do
    file =
      case kind do
        :map -> "priv/share_card/paper_pro_daily_map_vgpu_bg.png"
        :feed -> "priv/share_card/paper_pro_daily_vgpu_bg.png"
      end

    path = Application.app_dir(:regents, file)

    case Image.new_from_file(path) do
      {:ok, image} ->
        if Image.has_alpha?(image) do
          Operation.flatten!(image, background: [@ground * 1.0, @ground * 1.0, @ground * 1.0])
        else
          image
        end

      _error ->
        fallback_ground()
    end
  end

  defp fallback_ground do
    Operation.black!(@width, @height, bands: 3)
    |> Operation.linear!([1.0], [@ground * 1.0])
    |> Operation.cast!(:VIPS_FORMAT_UCHAR)
    |> Operation.copy!(interpretation: :VIPS_INTERPRETATION_sRGB)
  end

  defp fit_title(words, sizes, max_width, max_height) do
    pictures = Enum.map(sizes, &text(words, @ink, &1, max_width))
    Enum.find(pictures, List.last(pictures), &(Image.height(&1) <= max_height))
  end

  defp text(words, colour, size, max_width) do
    escaped =
      words
      |> to_string()
      |> Plug.HTML.html_escape()
      |> IO.iodata_to_binary()

    markup = ~s(<span foreground="#{colour}">#{escaped}</span>)

    {picture, _dpi} =
      Operation.text!(markup,
        font: "Geist Serif #{size}",
        fontfile: Application.app_dir(:regents, "priv/share_card/GeistSerif-Regular.ttf"),
        width: max_width,
        rgba: true,
        dpi: 72
      )

    picture
  end

  defp place(card, picture, top) do
    Operation.composite2!(card, picture, :VIPS_BLEND_MODE_OVER, x: @margin, y: top)
    |> Operation.flatten!()
  end

  defp png(card) do
    Operation.pngsave_buffer!(card, palette: true, Q: 88, compression: 9, effort: 7)
  end

  defp topic_label(clusters, topic) do
    case Enum.find(clusters, &(&1.key == topic)) do
      %{label: label} -> label
      _ -> String.capitalize(topic)
    end
  end

  defp truncate(text, max_len) do
    clean = text |> to_string() |> String.trim()

    if String.length(clean) <= max_len do
      clean
    else
      cut = String.slice(clean, 0, max_len - 1)

      trimmed =
        case Regex.run(~r/\A(.+)\s+\S*\z/u, cut) do
          [_, head] when byte_size(head) > 12 -> head
          _ -> cut
        end

      String.trim_trailing(trimmed) <> "…"
    end
  end
end
