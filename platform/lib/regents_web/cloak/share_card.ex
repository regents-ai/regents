defmodule RegentsWeb.Cloak.ShareCard do
  @moduledoc """
  Dynamic `1200×630` Open Graph / X share card renderer for Cloak's viral
  sharing suite:

  - `/cloak/share-card/fit/:profile.png` — hardware fit card (top 3 models + typical range)
  - `/cloak/share-card/for/:slug.png` — surgical use-case card
  - `/cloak/share-card/stack.png` — stateless allowlisted `"My Cloak Stack"` card

  Rendered via `Vix.Vips` SVG compositing paired with `RegentsWeb.Autolaunch.ShareCard.Draw`
  for crisp bundled typography: matte obsidian `#111110` canvas, signature Cloak
  teal `#2dd4bf` outer border and bottom URL band, dark surface tiles, and strict
  bounded ETS caching.
  """

  require Logger

  alias Regents.EtsOwner
  alias RegentsWeb.Autolaunch.ShareCard.Draw
  alias RegentsWeb.Cloak.ShareCatalog
  alias Vix.Vips.{Image, Operation}

  @width 1200
  @height 630
  @border 18
  @band_h 58
  @panel_x @border
  @panel_y @border
  @panel_w @width - 2 * @border
  @panel_h @height - @border - @band_h

  @obsidian "#111110"
  @surface "#191917"
  @surface_hi "#1f2220"
  @edge "#2d2d29"
  @teal "#2dd4bf"
  @teal_deep "#14b8a6"
  @teal_dim "#163532"
  @platinum "#f4f3ec"
  @muted "#a3a196"
  @subtle "#7d7b72"

  @cache_table :cloak_viral_share_card_cache
  @cache_ttl_ms 300_000
  @max_cache_entries 128

  # Pixel crown geometry shared with Cloak / Regents marks.
  @mark_box {31, 46, 178, 106}
  @mark_squares [{31, 46}, {103, 46}, {175, 46}] ++
                  for(y <- [82, 118], x <- [31, 67, 103, 139, 175], do: {x, y})

  @doc "Card dimensions (`{1200, 630}`)."
  @spec size() :: {pos_integer(), pos_integer()}
  def size, do: {@width, @height}

  @doc "Normalizes an optional platform label (`macOS`, `Windows`, or `Linux`, defaulting to `macOS`)."
  @spec normalize_platform(term()) :: String.t()
  def normalize_platform(val) when is_binary(val) do
    case val |> String.trim() |> String.downcase() do
      "windows" -> "Windows"
      "win" -> "Windows"
      "linux" -> "Linux"
      "macos" -> "macOS"
      "mac" -> "macOS"
      _ -> "macOS"
    end
  end

  def normalize_platform(:windows), do: "Windows"
  def normalize_platform(:linux), do: "Linux"
  def normalize_platform(_), do: "macOS"

  @doc "Renders a `1200×630` PNG card for a hardware fit profile."
  @spec fit_png(map(), keyword()) :: {:ok, binary()} | {:error, term()}
  def fit_png(profile, opts \\ []) when is_map(profile) do
    platform = resolve_fit_platform(profile, opts)
    render_cached({:fit, profile.slug, platform}, fn -> render_fit(profile, platform) end)
  end

  @doc "Renders a `1200×630` PNG card for a surgical `/cloak/for/:slug` use case."
  @spec for_png(map(), keyword()) :: {:ok, binary()} | {:error, term()}
  def for_png(use_case, opts \\ []) when is_map(use_case) do
    platform = normalize_platform(Keyword.get(opts, :platform))
    render_cached({:for, use_case.slug, platform}, fn -> render_use_case(use_case, platform) end)
  end

  @doc "Renders a `1200×630` PNG card for a strictly allowlisted `/cloak/stack` selection."
  @spec stack_png(map(), keyword()) :: {:ok, binary()} | {:error, term()}
  def stack_png(selection, opts \\ []) when is_map(selection) do
    platform = normalize_platform(Keyword.get(opts, :platform))
    cache_key = {:stack, ShareCatalog.stack_query(selection), platform}
    render_cached(cache_key, fn -> render_stack(selection, platform) end)
  end

  defp resolve_fit_platform(profile, opts) do
    case Keyword.get(opts, :platform) do
      nil ->
        case profile[:platform] do
          :windows_linux -> "Windows"
          _ -> "macOS"
        end

      explicit ->
        normalize_platform(explicit)
    end
  end

  @doc "Looks up an already cached PNG for a cache key."
  @spec fetch_cached(term()) :: {:ok, binary()} | :miss
  def fetch_cached(key) do
    case :ets.whereis(@cache_table) do
      :undefined ->
        :miss

      tid ->
        now = System.monotonic_time(:millisecond)

        case :ets.lookup(tid, key) do
          [{^key, png, expires_at}] when expires_at > now ->
            {:ok, png}

          [{^key, _png, _expired}] ->
            :ets.delete(tid, key)
            :miss

          _ ->
            :miss
        end
    end
  end

  @doc "Clears the bounded ETS PNG cache (for test isolation)."
  @spec clear_cache() :: :ok
  def clear_cache do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      tid -> :ets.delete_all_objects(tid)
    end

    :ok
  end

  # --- Fit card (Hardware + Top 3 models + regents.sh/cloak/fit/:profile) ---

  defp render_fit(profile, platform) do
    models = Enum.take(profile.models, 3)
    footer_url = "regents.sh/cloak/fit/#{profile.slug}"

    row_boxes =
      models
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {_model, idx} ->
        y = 250 + idx * 96
        fill = if idx == 0, do: @surface_hi, else: @surface
        stroke = if idx == 0, do: @teal_deep, else: @edge

        """
        <rect x="56" y="#{y}" width="1088" height="82" rx="14" fill="#{fill}" stroke="#{stroke}" stroke-width="1.5"/>
        <circle cx="84" cy="#{y + 41}" r="5" fill="#{if idx == 0, do: @teal, else: @subtle}"/>
        """
      end)

    badge_w = 278

    svg =
      frame_svg(
        """
        <rect x="56" y="48" width="236" height="34" rx="17" fill="#{@teal_dim}" stroke="#{@teal_deep}" stroke-width="1.2"/>
        <rect x="#{@width - 56 - badge_w}" y="48" width="#{badge_w}" height="34" rx="17" fill="#{@surface}" stroke="#{@edge}" stroke-width="1.2"/>
        <line x1="56" y1="224" x2="1144" y2="224" stroke="#{@edge}" stroke-width="1.5"/>
        #{row_boxes}
        """,
        "0.84",
        "0.22",
        false
      )

    with {:ok, {canvas, _}} <- Operation.svgload_buffer(svg),
         {:ok, eyebrow} <- Draw.layer("CLOAK · HARDWARE FIT", 17, @teal),
         {:ok, badge} <- Draw.fit(profile.platform_label, 17, @muted, badge_w - 28),
         {:ok, title} <- Draw.sized(profile.name, @platinum, 1080, [52, 46, 40]),
         {:ok, sub} <-
           Draw.fit(
             "#{profile.memory_label} · #{profile.runtime_label} · typical offline fit",
             22,
             @muted,
             1080
           ),
         {:ok, model_layers} <- build_fit_model_layers(models),
         {:ok, footer} <- build_footer_layers(platform, footer_url) do
      layers =
        [
          {eyebrow, 76, 56},
          {badge, @width - 56 - div(badge_w + Image.width(badge), 2), 56},
          {title, 56, 100},
          {sub, 56, 174}
        ] ++ model_layers ++ footer

      composite_and_encode(canvas, layers)
    end
  end

  defp build_fit_model_layers(models) do
    models
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {model, idx}, {:ok, acc} ->
      y = 250 + idx * 96
      accent = if idx == 0, do: @teal, else: @platinum

      with {:ok, name_l} <- Draw.fit(model.name, 28, @platinum, 420),
           {:ok, meta_l} <-
             Draw.fit("#{model.runtime} · #{model.best_for}", 18, @muted, 540),
           {:ok, range_l} <- Draw.fit(model.typical_range, 24, accent, 330),
           {:ok, ram_l} <- Draw.fit("#{model.ram_estimate} · #{model.fit_tier}", 17, @subtle, 330) do
        row_layers = [
          {name_l, 106, y + 13},
          {meta_l, 106, y + 49},
          {range_l, 1120 - Image.width(range_l), y + 14},
          {ram_l, 1120 - Image.width(ram_l), y + 50}
        ]

        {:cont, {:ok, acc ++ row_layers}}
      else
        err -> {:halt, err}
      end
    end)
  end

  # --- Use-Case card (`/cloak/for/:slug`) ---

  defp render_use_case(use_case, platform) do
    footer_url = "regents.sh/cloak/for/#{use_case.slug}"
    highlights = Enum.take(use_case.highlights, 3)

    cards_svg =
      highlights
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {_item, idx} ->
        x = 56 + idx * 368
        fill = if idx == 0, do: @surface_hi, else: @surface
        stroke = if idx == 0, do: @teal_deep, else: @edge

        """
        <rect x="#{x}" y="314" width="352" height="222" rx="16" fill="#{fill}" stroke="#{stroke}" stroke-width="1.5"/>
        <rect x="#{x + 24}" y="338" width="28" height="4" rx="2" fill="#{@teal}"/>
        """
      end)

    svg =
      frame_svg(
        """
        <rect x="56" y="48" width="320" height="34" rx="17" fill="#{@teal_dim}" stroke="#{@teal_deep}" stroke-width="1.2"/>
        <line x1="56" y1="286" x2="1144" y2="286" stroke="#{@edge}" stroke-width="1.5"/>
        #{cards_svg}
        """,
        "0.18",
        "0.26"
      )

    headline_lines = wrap_lines(use_case.headline, 38, 2)

    with {:ok, {canvas, _}} <- Operation.svgload_buffer(svg),
         {:ok, eyebrow} <- Draw.fit(String.upcase(use_case.eyebrow), 16, @teal, 286),
         {:ok, headline_layers} <-
           build_multiline_layers(headline_lines, 56, 102, 54, 48, @platinum, 1080),
         {:ok, subtitle} <- Draw.fit(use_case.card_subtitle, 22, @muted, 1080),
         {:ok, card_layers} <- build_use_case_cards(highlights),
         {:ok, footer} <- build_footer_layers(platform, footer_url) do
      sub_y = if length(headline_lines) > 1, do: 234, else: 184

      layers =
        [{eyebrow, 76, 56} | headline_layers] ++
          [{subtitle, 56, sub_y}] ++
          card_layers ++ footer

      composite_and_encode(canvas, layers)
    end
  end

  defp build_use_case_cards(highlights) do
    highlights
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {item, idx}, {:ok, acc} ->
      x = 56 + idx * 368 + 24
      detail_lines = wrap_lines(item.detail, 31, 4)

      with {:ok, heading_l} <- Draw.sized(item.title, @platinum, 304, [21, 19, 17, 15]),
           {:ok, body_layers} <-
             build_multiline_layers(detail_lines, x, 404, 27, 17, @muted, 304) do
        {:cont, {:ok, acc ++ [{heading_l, x, 358} | body_layers]}}
      else
        err -> {:halt, err}
      end
    end)
  end

  # --- Stack card (`/cloak/stack`) ---

  defp render_stack(selection, platform) do
    resolved = ShareCatalog.resolve_stack(selection)
    count = ShareCatalog.stack_count(selection)
    footer_url = "regents.sh/cloak/stack"

    # 2x2 grid of clean dark category panels
    panels_svg =
      for {cat, idx} <- Enum.with_index(resolved), into: "" do
        col = rem(idx, 2)
        row = div(idx, 2)
        x = 56 + col * 554
        y = 192 + row * 176
        active? = cat.selected != []
        stroke = if active?, do: @teal_deep, else: @edge
        fill = if active?, do: @surface_hi, else: @surface

        """
        <rect x="#{x}" y="#{y}" width="534" height="158" rx="16" fill="#{fill}" stroke="#{stroke}" stroke-width="1.5"/>
        <circle cx="#{x + 26}" cy="#{y + 30}" r="5" fill="#{if active?, do: @teal, else: @subtle}"/>
        """
      end

    svg =
      frame_svg(
        """
        <rect x="56" y="46" width="212" height="34" rx="17" fill="#{@teal_dim}" stroke="#{@teal_deep}" stroke-width="1.2"/>
        <rect x="960" y="46" width="184" height="34" rx="17" fill="#{@surface}" stroke="#{@edge}" stroke-width="1.2"/>
        #{panels_svg}
        """,
        "0.78",
        "0.25",
        false
      )

    count_label = if count == 1, do: "1 module active", else: "#{count} modules active"

    with {:ok, {canvas, _}} <- Operation.svgload_buffer(svg),
         {:ok, eyebrow} <- Draw.layer("MY CLOAK STACK", 17, @teal),
         {:ok, badge} <- Draw.fit(count_label, 17, @muted, 156),
         {:ok, title} <-
           Draw.sized("Local, Private Cloud & Agent Stack", @platinum, 1080, [44, 38]),
         {:ok, sub} <-
           Draw.fit(
             "One open-source desktop app · zero telemetry · switch per thread",
             20,
             @muted,
             1080
           ),
         {:ok, grid_layers} <- build_stack_grid_layers(resolved),
         {:ok, footer} <- build_footer_layers(platform, footer_url) do
      layers =
        [
          {eyebrow, 76, 54},
          {badge, 960 + div(184 - Image.width(badge), 2), 54},
          {title, 56, 94},
          {sub, 56, 150}
        ] ++ grid_layers ++ footer

      composite_and_encode(canvas, layers)
    end
  end

  defp build_stack_grid_layers(resolved) do
    resolved
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {cat, idx}, {:ok, acc} ->
      col = rem(idx, 2)
      row = div(idx, 2)
      x = 56 + col * 554
      y = 192 + row * 176

      with {:ok, header_l} <- Draw.fit(String.upcase(cat.label), 16, @teal, 460),
           {:ok, item_layers} <- build_stack_item_layers(cat.selected, x + 24, y + 58) do
        {:cont, {:ok, acc ++ [{header_l, x + 42, y + 20} | item_layers]}}
      else
        err -> {:halt, err}
      end
    end)
  end

  defp build_stack_item_layers([], x, y) do
    with {:ok, empty_l} <- Draw.fit("None selected", 20, @subtle, 480) do
      {:ok, [{empty_l, x, y + 18}]}
    end
  end

  defp build_stack_item_layers(items, x, y) do
    items
    |> Enum.take(3)
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {item, idx}, {:ok, acc} ->
      row_y = y + idx * 30

      with {:ok, name_l} <- Draw.fit(item.name, 22, @platinum, 240),
           {:ok, detail_l} <- Draw.fit(item.detail, 17, @muted, 230) do
        {:cont,
         {:ok,
          acc ++
            [
              {name_l, x, row_y},
              {detail_l, x + 486 - Image.width(detail_l), row_y + 4}
            ]}}
      else
        err -> {:halt, err}
      end
    end)
  end

  # --- Shared obsidian-in-teal SVG shell + footer ---

  defp frame_svg(inner_svg, glow_cx, glow_cy, watermark? \\ true) do
    watermark = if watermark?, do: mark_svg(1028, 44, 52, 0.14), else: ""

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}" viewBox="0 0 #{@width} #{@height}">
      <defs>
        <radialGradient id="cloakGlow" cx="#{glow_cx}" cy="#{glow_cy}" r="0.58">
          <stop offset="0" stop-color="#{@teal}" stop-opacity="0.16"/>
          <stop offset="1" stop-color="#{@teal}" stop-opacity="0"/>
        </radialGradient>
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{@teal}"/>
      <rect x="#{@panel_x}" y="#{@panel_y}" width="#{@panel_w}" height="#{@panel_h}" rx="28" fill="#{@obsidian}"/>
      <rect x="#{@panel_x}" y="#{@panel_y}" width="#{@panel_w}" height="#{@panel_h}" rx="28" fill="url(#cloakGlow)"/>
      <rect x="#{@panel_x + 1}" y="#{@panel_y + 1}" width="#{@panel_w - 2}" height="#{@panel_h - 2}" rx="27" fill="none" stroke="#{@edge}" stroke-width="1.5"/>
      #{watermark}
      #{inner_svg}
      #{mark_svg(32, @height - 42, 24, 1.0, @obsidian)}
    </svg>
    """
  end

  defp mark_svg(x, y, height, opacity, color \\ @teal) do
    {left, top, _, box_h} = @mark_box

    squares =
      Enum.map_join(@mark_squares, fn {sx, sy} ->
        ~s|<rect x="#{sx}" y="#{sy}" width="34" height="34"/>|
      end)

    ~s|<g fill="#{color}" fill-opacity="#{opacity}" transform="translate(#{x} #{y}) scale(#{height / box_h}) translate(#{-left} #{-top})">#{squares}</g>|
  end

  defp build_footer_layers(platform, url_text) do
    band_top = @height - @band_h
    brand_text = "Cloak app on #{platform}"

    with {:ok, brand_l} <- Draw.fit(brand_text, 24, @obsidian, 460),
         {:ok, url_l} <- Draw.fit(url_text, 23, @obsidian, 620) do
      {:ok,
       [
         {brand_l, 88, band_top + div(@band_h - Image.height(brand_l), 2)},
         {url_l, @width - 32 - Image.width(url_l),
          band_top + div(@band_h - Image.height(url_l), 2)}
       ]}
    end
  end

  defp build_multiline_layers(lines, x, start_y, line_h, font_size, color, max_w) do
    lines
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {line, idx}, {:ok, acc} ->
      case Draw.fit(line, font_size, color, max_w) do
        {:ok, layer} -> {:cont, {:ok, acc ++ [{layer, x, start_y + idx * line_h}]}}
        err -> {:halt, err}
      end
    end)
  end

  defp composite_and_encode(canvas, layers) do
    with {:ok, composed} <-
           Operation.composite(
             [canvas | Enum.map(layers, &elem(&1, 0))],
             List.duplicate(:VIPS_BLEND_MODE_OVER, length(layers)),
             x: Enum.map(layers, &elem(&1, 1)),
             y: Enum.map(layers, &elem(&1, 2))
           ),
         {:ok, png} <- Operation.pngsave_buffer(composed, compression: 9, effort: 7) do
      {:ok, png}
    end
  end

  defp wrap_lines(text, max_chars, max_lines) do
    words = text |> to_string() |> String.split(~r/\s+/u, trim: true)

    {lines, current} =
      Enum.reduce(words, {[], ""}, fn word, {done, cur} ->
        candidate = if cur == "", do: word, else: cur <> " " <> word

        if String.length(candidate) <= max_chars do
          {done, candidate}
        else
          if cur == "" do
            {done ++ [String.slice(word, 0, max_chars)], ""}
          else
            {done ++ [cur], word}
          end
        end
      end)

    all = if current == "", do: lines, else: lines ++ [current]

    if length(all) <= max_lines do
      all
    else
      kept = Enum.take(all, max_lines - 1)
      tail = Enum.at(all, max_lines - 1)
      trimmed = String.slice(tail, 0, max(max_chars - 1, 1)) <> "…"
      kept ++ [trimmed]
    end
  end

  # --- Bounded ETS cache ---

  defp render_cached(key, render_fun) do
    case fetch_cached(key) do
      {:ok, png} ->
        {:ok, png}

      :miss ->
        case safe_render(render_fun) do
          {:ok, png} ->
            put_cached(key, png)
            {:ok, png}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  defp safe_render(fun) do
    fun.()
  rescue
    err ->
      Logger.warning("Cloak share card PNG render raised: #{Exception.message(err)}")
      {:error, err}
  end

  defp put_cached(key, png) when is_binary(png) do
    if Process.whereis(EtsOwner) do
      tid =
        EtsOwner.ensure_table(@cache_table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true
        ])

      now = System.monotonic_time(:millisecond)
      prune_cache(tid, now)
      :ets.insert(tid, {key, png, now + @cache_ttl_ms})
    end

    :ok
  end

  defp prune_cache(tid, now) do
    if :ets.info(tid, :size) >= @max_cache_entries do
      entries = :ets.tab2list(tid)

      Enum.each(entries, fn
        {k, _png, exp} when exp <= now -> :ets.delete(tid, k)
        _ -> :ok
      end)

      if :ets.info(tid, :size) >= @max_cache_entries do
        entries
        |> Enum.sort_by(&elem(&1, 2))
        |> Enum.take(div(@max_cache_entries, 4) + 1)
        |> Enum.each(fn {k, _png, _exp} -> :ets.delete(tid, k) end)
      end
    end
  end
end
