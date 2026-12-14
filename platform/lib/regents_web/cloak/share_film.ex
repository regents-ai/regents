defmodule RegentsWeb.Cloak.ShareFilm do
  @moduledoc """
  `1080×1350` 30fps H.264 MP4 share films for Cloak and Regents, built directly
  on `RegentsWeb.Autolaunch.ShareVideo.Canvas`.

  Shares the same visual grammar across all three public film formats — matte
  obsidian `#111110` canvas, colored signature frame widening into a bottom URL
  band, pulsing curve/bar motion, and bottom proof strip:

  - `:benchmark` — **Benchmark Speed Film** (prefill & decode tok/s + TTFT bars)
  - `:uplift` — **Techtree Uplift Climb Film** (eval score progression baseline → peak)
  - `:staking` — **Protocol Staking Rewards Film** (public aggregate gold rewards curve)

  Privacy boundary: strictly limited to public benchmark, uplift, and aggregate
  protocol staking stories. Never exposes Private Funds, shielded wallets, or
  private user prompt data.
  """

  import RegentsWeb.Autolaunch.ShareVideo.Canvas, except: [render: 1]

  alias Regents.Cloak.Benchmarks
  alias RegentsWeb.Autolaunch.ShareVideo.Canvas
  alias Vix.Vips.Image

  @width 1080
  @height 1350
  @fps 30
  @frames 300
  @border 28
  @band_y 1222
  @x0 76
  @x1 1004
  @top 164
  @floor 700
  @high @top + 56
  @low @floor - 44
  @chart_y 110

  @strip_x 56
  @strip_y 846
  @strip_w @width - 2 * @strip_x
  @strip_h 300
  @inset 40
  @emblem 112
  @emblem_x @strip_x + @inset
  @emblem_y @strip_y + div(@strip_h - @emblem, 2)
  @words_x @emblem_x + @emblem + 32
  @words_max_w 410

  @field "#111110"
  @strip "#1c1c1a"
  @edge "#2e2d29"
  @platinum "#f4f3ec"
  @muted "#9a988c"

  @teal "#2dd4bf"
  @sky "#38bdf8"
  @emerald "#2fa866"
  @lime "#c8f25c"
  @gold "#f5c84c"

  @anim_from 12
  @anim_to 220

  @mark_box {31, 46, 178, 106}
  @mark_squares [{31, 46}, {103, 46}, {175, 46}] ++
                  for(y <- [82, 118], x <- [31, 67, 103, 139, 175], do: {x, y})

  @default_slugs %{
    "benchmark" => "apple-m5-pro-64gb",
    "uplift" => "cloak-shield-4b",
    "staking" => "public-epochs"
  }

  @uplift_presets %{
    "cloak-shield-4b" => %{
      slug: "cloak-shield-4b",
      title: "Cloak Shield 4B",
      subtitle: "Private Data Mask · Eval Climb",
      eyebrow: "Techtree · Uplift Climb",
      pill: "Verified +29.5 pts",
      unit: "%",
      baseline_label: "Baseline",
      peak_label: "Peak Eval",
      pass_bar: 80.0,
      points: [
        {"Base", 62.0},
        {"R1", 68.4},
        {"R2", 74.1},
        {"R3", 79.8},
        {"R4", 84.6},
        {"R5", 88.9},
        {"Peak", 91.5}
      ]
    },
    "hermes-tool-use" => %{
      slug: "hermes-tool-use",
      title: "Hermes Tool Use",
      subtitle: "Strict JSON Schema · Held-Out Split",
      eyebrow: "Techtree · Uplift Climb",
      pill: "Verified +32.4 pts",
      unit: "%",
      baseline_label: "Baseline",
      peak_label: "Peak Eval",
      pass_bar: 80.0,
      points: [
        {"Base", 54.0},
        {"R1", 61.5},
        {"R2", 69.2},
        {"R3", 76.0},
        {"R4", 81.4},
        {"R5", 84.8},
        {"Peak", 86.4}
      ]
    },
    "sql-eval-climb" => %{
      slug: "sql-eval-climb",
      title: "SQL Agent Eval",
      subtitle: "Frozen Benchmark · SkillOpt + LoRA",
      eyebrow: "Techtree · Uplift Climb",
      pill: "Verified +35.5 pts",
      unit: "%",
      baseline_label: "Baseline",
      peak_label: "Peak Eval",
      pass_bar: 75.0,
      points: [
        {"Base", 48.5},
        {"R1", 57.0},
        {"R2", 65.4},
        {"R3", 72.8},
        {"R4", 78.6},
        {"R5", 82.1},
        {"Peak", 84.0}
      ]
    }
  }

  @staking_presets %{
    "public-epochs" => %{
      slug: "public-epochs",
      title: "Protocol Staking",
      subtitle: "Public Aggregate Epoch Rewards",
      eyebrow: "Regents Protocol · Public Rewards",
      pill: "Public Epochs",
      unit: "k REGENT",
      metric_top_label: "Cumulative",
      metric_bot_label: "Active Epochs",
      epochs_label: "12 Epochs",
      points: [
        {"E1", 12.0},
        {"E2", 25.4},
        {"E3", 41.2},
        {"E4", 58.6},
        {"E5", 79.0},
        {"E6", 102.5},
        {"E7", 128.4},
        {"E8", 156.8},
        {"E9", 187.2},
        {"E10", 219.5},
        {"E11", 253.8},
        {"E12", 290.0}
      ]
    },
    "30d-rewards" => %{
      slug: "30d-rewards",
      title: "30-Day Staking Curve",
      subtitle: "Public Protocol Distribution Schedule",
      eyebrow: "Regents Protocol · Public Rewards",
      pill: "30D Public Curve",
      unit: "k REGENT",
      metric_top_label: "30D Rewards",
      metric_bot_label: "Window",
      epochs_label: "30 Days",
      points: [
        {"D1", 4.0},
        {"D5", 16.8},
        {"D10", 34.5},
        {"D15", 53.2},
        {"D20", 73.6},
        {"D25", 95.1},
        {"D30", 118.4}
      ]
    },
    "90d-rewards" => %{
      slug: "90d-rewards",
      title: "90-Day Staking Curve",
      subtitle: "Public Protocol Distribution Schedule",
      eyebrow: "Regents Protocol · Public Rewards",
      pill: "90D Public Curve",
      unit: "k REGENT",
      metric_top_label: "90D Rewards",
      metric_bot_label: "Window",
      epochs_label: "90 Days",
      points: [
        {"D1", 10.0},
        {"D15", 58.0},
        {"D30", 118.4},
        {"D45", 184.2},
        {"D60", 254.0},
        {"D75", 328.5},
        {"D90", 408.0}
      ]
    }
  }

  @doc "Video dimensions `{1080, 1350}` matching `RegentsWeb.Autolaunch.ShareVideo.Canvas`."
  @spec video_size() :: {pos_integer(), pos_integer()}
  def video_size, do: {@width, @height}

  @doc "Frame count (300 frames @ 30fps = 10s)."
  @spec frame_count() :: pos_integer()
  def frame_count, do: @frames

  @doc "Frames per second (30fps)."
  @spec fps() :: pos_integer()
  def fps, do: @fps

  @doc "Public film catalog for web previews and desktop download links."
  @spec presets() :: [map()]
  def presets do
    [
      %{
        kind: "benchmark",
        slug: @default_slugs["benchmark"],
        title: "Benchmark Speed Film",
        description: "Prefill & decode tok/s + TTFT animated bars for Apple Silicon & GPUs.",
        accent: "teal",
        mp4_path: "/cloak/share-film/benchmark/#{@default_slugs["benchmark"]}.mp4",
        download_path:
          "/cloak/share-film/benchmark/#{@default_slugs["benchmark"]}.mp4?download=1",
        source_path: "/cloak/benchmarks"
      },
      %{
        kind: "uplift",
        slug: @default_slugs["uplift"],
        title: "Techtree Uplift Climb Film",
        description: "Eval score progression curve from baseline to verified peak.",
        accent: "emerald",
        mp4_path: "/cloak/share-film/uplift/#{@default_slugs["uplift"]}.mp4",
        download_path: "/cloak/share-film/uplift/#{@default_slugs["uplift"]}.mp4?download=1",
        source_path: "/techtree"
      },
      %{
        kind: "staking",
        slug: @default_slugs["staking"],
        title: "Protocol Staking Rewards Film",
        description: "Public aggregate gold rewards curve across protocol epochs.",
        accent: "gold",
        mp4_path: "/cloak/share-film/staking/#{@default_slugs["staking"]}.mp4",
        download_path: "/cloak/share-film/staking/#{@default_slugs["staking"]}.mp4?download=1",
        source_path: "/stake"
      }
    ]
  end

  @doc "Returns default allowlisted slug for a valid film kind (`benchmark`, `uplift`, `staking`)."
  @spec default_slug(String.t()) :: {:ok, String.t()} | {:error, :not_found}
  def default_slug(kind) when is_binary(kind) do
    case Map.fetch(@default_slugs, kind) do
      {:ok, slug} -> {:ok, slug}
      :error -> {:error, :not_found}
    end
  end

  def default_slug(_), do: {:error, :not_found}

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

  @doc """
  Builds a validated, strictly public film story for `:benchmark`, `:uplift`,
  or `:staking`. Accepts optional `opts` (`platform: "macOS" | "Windows" | "Linux"`).
  Returns `{:error, :not_found}` for unknown kinds/slugs or any private/disallowed surface.
  """
  @spec story(String.t() | atom(), String.t() | nil, keyword()) ::
          {:ok, map()} | {:error, :not_found}
  def story(kind, slug \\ nil, opts \\ [])

  def story(kind, slug, opts) when kind in [:benchmark, "benchmark"] do
    target_slug = slug || @default_slugs["benchmark"]

    if valid_slug?(target_slug) do
      case Benchmarks.machine_profile(target_slug) do
        {:ok, profile} ->
          platform =
            case Keyword.get(opts, :platform) do
              nil -> normalize_platform(profile.hardware[:os])
              explicit -> normalize_platform(explicit)
            end

          {:ok, build_benchmark_story(profile, platform)}

        {:error, :not_found} ->
          {:error, :not_found}
      end
    else
      {:error, :not_found}
    end
  end

  def story(kind, slug, opts) when kind in [:uplift, "uplift"] do
    target_slug = slug || @default_slugs["uplift"]

    case Map.fetch(@uplift_presets, target_slug) do
      {:ok, preset} ->
        {:ok, build_uplift_story(preset, normalize_platform(Keyword.get(opts, :platform)))}

      :error ->
        {:error, :not_found}
    end
  end

  def story(kind, slug, opts) when kind in [:staking, "staking"] do
    target_slug = slug || @default_slugs["staking"]

    case Map.fetch(@staking_presets, target_slug) do
      {:ok, preset} ->
        {:ok, build_staking_story(preset, normalize_platform(Keyword.get(opts, :platform)))}

      :error ->
        {:error, :not_found}
    end
  end

  def story(_other, _slug, _opts), do: {:error, :not_found}

  @doc "Pre-renders the static obsidian+colored-frame base still for fast per-frame rendering."
  @spec prepare(map()) :: map()
  def prepare(%{kind: :benchmark} = story) do
    still = build_still(story)

    bars =
      story.bars
      |> Enum.with_index()
      |> Enum.map(fn {bar, idx} ->
        Map.merge(bar, %{
          index: idx,
          label_layer: fit!(bar.label, 28, @platinum, 640),
          sub_layer: fit!(bar.sublabel, 21, @muted, 640)
        })
      end)

    %{
      story: story,
      still: still,
      bars: bars,
      stat_labels: [text!("Decode", 26, @muted), text!("TTFT", 26, @muted)]
    }
  end

  def prepare(%{kind: kind} = story) when kind in [:uplift, :staking] do
    still = build_still(story)
    values = Enum.map(story.points, &elem(&1, 1))
    {lo_raw, hi_raw} = Enum.min_max(values)
    lo = if kind == :staking, do: 0.0, else: max(lo_raw - 8.0, 0.0)
    hi = if kind == :uplift, do: min(max(hi_raw + 6.0, 100.0), 100.0), else: hi_raw * 1.12

    point_count = length(story.points)

    coords =
      story.points
      |> Enum.with_index()
      |> Enum.map(fn {{tick, val}, idx} ->
        frac = if point_count > 1, do: idx / (point_count - 1), else: 1.0
        px = @x0 + frac * (@x1 - @x0)
        py = @low - (val - lo) / max(hi - lo, 1.0e-6) * (@low - @high)

        %{
          tick: tick,
          value: val,
          frac: frac,
          x: px,
          y: py,
          tick_layer: text!(tick, 22, @muted)
        }
      end)

    %{
      story: story,
      still: still,
      range: {lo, hi},
      coords: coords,
      stat_labels: [
        text!(story.stat_top_label, 26, @muted),
        text!(story.stat_bot_label, 26, @muted)
      ],
      pass_bar_layer: story[:pass_bar] && text!("Pass bar #{round(story.pass_bar)}%", 22, @field)
    }
  end

  @doc "Renders a single `1080×1350` `Vix.Vips.Image` frame at index `0..299`."
  @spec frame(map(), non_neg_integer()) :: Image.t()
  def frame(%{story: %{kind: :benchmark}} = film, index)
      when is_integer(index) and index >= 0 and index < @frames do
    story = film.story
    bar_x = @x0
    bar_w = @x1 - @x0
    bar_h = 44

    bar_progress = fn bar_idx ->
      ease(progress(index, @anim_from + bar_idx * 16, @anim_to - 24 + bar_idx * 12))
    end

    {bars_svg, value_layers} =
      Enum.map_reduce(film.bars, [], fn bar, acc ->
        local_p = bar_progress.(bar.index)
        y = 250 + bar.index * 158
        track_y = y + 66
        fill_w = max(round(bar_w * bar.ratio * local_p), 0)
        current_val = bar.value * local_p
        val_text = format_bar_value(current_val, bar.unit)
        val_layer = text!(val_text, 26, @field)
        pill_w = Image.width(val_layer) + 28
        pill_x = min(max(bar_x + fill_w - div(pill_w, 2), bar_x), @x1 - pill_w)
        pill_box = %{x: pill_x, y: track_y - 48, w: pill_w, h: 38}
        tip_x = min(max(bar_x + fill_w, bar_x + 9), @x1 - 9)
        tip_y = track_y + div(bar_h, 2)

        svg_chunk = """
        <clipPath id="bclip-#{bar.index}"><rect x="#{bar_x}" y="#{track_y}" width="#{bar_w}" height="#{bar_h}" rx="22"/></clipPath>
        <rect x="#{bar_x}" y="#{track_y}" width="#{bar_w}" height="#{bar_h}" rx="22" fill="#181918" stroke="#{@edge}" stroke-width="2"/>
        #{if fill_w > 0, do: ~s|<rect x="#{bar_x}" y="#{track_y}" width="#{fill_w}" height="#{bar_h}" fill="url(#bar-#{bar.index})" clip-path="url(#bclip-#{bar.index})"/>|, else: ""}
        #{if local_p > 0.04, do: tip_svg(tip_x, tip_y, bar.color, @field, index + bar.index * 7), else: ""}
        #{if local_p > 0.08, do: pill_svg(pill_box, bar.color, min(local_p * 3, 1.0)), else: ""}
        """

        row_layers =
          [
            {bar.label_layer, bar_x, y - 8},
            {bar.sub_layer, bar_x, y + 26}
          ] ++
            if(local_p > 0.08, do: [box_text(pill_box, val_layer)], else: [])

        {svg_chunk, acc ++ row_layers}
      end)

    grads =
      Enum.map(film.bars, fn bar ->
        {"bar-#{bar.index}", bar.color, "0.95", "0.55"}
      end)

    svg = chart_svg(grads, Enum.join(bars_svg, "\n"))
    [decode_l, ttft_l] = film.stat_labels
    decode_p = bar_progress.(0)
    ttft_p = bar_progress.(2)

    stats =
      stat_rows([
        {decode_l, "#{Float.round(story.decode_tok_s * decode_p, 1)} tok/s", @teal},
        {ttft_l, "#{round(story.ttft_ms * ttft_p)} ms", @platinum}
      ])

    flat(film.still, [{svg!(svg), 0, @chart_y}] ++ value_layers ++ stats)
  end

  def frame(%{story: %{kind: kind}} = film, index)
      when kind in [:uplift, :staking] and is_integer(index) and index >= 0 and index < @frames do
    story = film.story
    p = ease(progress(index, @anim_from, @anim_to))
    {tip_x, tip_y, tip_val, visible_points} = interpolate_curve(film.coords, p)

    curve_color = story.curve_color
    grad_id = if kind == :uplift, do: "upliftArea", else: "goldArea"
    tag_words = format_curve_value(tip_val, story.unit, kind)
    tag_layer = text!(tag_words, 26, @field)
    tag_box = floating_tag_box(tip_x, tip_y, tag_layer)

    pass_svg =
      if kind == :uplift and is_number(story.pass_bar) do
        py = y_for(film.range, story.pass_bar)

        ~s|<line x1="#{@x0}" y1="#{n(py)}" x2="#{@x1}" y2="#{n(py)}" stroke="#{@emerald}" stroke-width="2.5" stroke-dasharray="10 8" opacity="0.85"/>|
      else
        ""
      end

    dots_svg =
      for pt <- film.coords, pt.frac <= p + 0.001, into: "" do
        ~s|<circle cx="#{n(pt.x)}" cy="#{n(pt.y)}" r="7" fill="#{curve_color}" stroke="#{@field}" stroke-width="3"/>\n|
      end

    svg =
      chart_svg(
        [{grad_id, curve_color, "0.28", "0.02"}],
        Enum.join(
          [
            pass_svg,
            curve_area_svg(visible_points, grad_id, curve_color),
            dots_svg,
            tip_svg(tip_x, tip_y, curve_color, @field, index),
            pill_svg(tag_box, curve_color)
          ],
          "\n"
        )
      )

    tick_layers =
      for pt <- film.coords, pt.frac <= p + 0.05 do
        w = Image.width(pt.tick_layer)
        tx = round(min(max(pt.x - w / 2, @x0 - 10), @x1 + 10 - w))
        {pt.tick_layer, tx, @floor + 18}
      end

    pass_layers =
      if kind == :uplift and film.pass_bar_layer do
        py = y_for(film.range, story.pass_bar)
        bw = Image.width(film.pass_bar_layer) + 24
        box = %{x: @x1 - bw, y: round(py) - 38, w: bw, h: 32}

        pill_img =
          svg!(
            ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="680" viewBox="0 110 #{@width} 680">#{pill_svg(box, @emerald, 0.92)}</svg>|
          )

        [{pill_img, 0, @chart_y}, box_text(box, film.pass_bar_layer)]
      else
        []
      end

    [top_l, bot_l] = film.stat_labels

    stats =
      case kind do
        :uplift ->
          base_val = story.points |> hd() |> elem(1)
          lift = max(tip_val - base_val, 0.0)

          stat_rows([
            {top_l, "#{Float.round(tip_val, 1)}%", @lime},
            {bot_l, "+#{Float.round(lift, 1)} pts", @emerald}
          ])

        :staking ->
          stat_rows([
            {top_l, format_curve_value(tip_val, story.unit, :staking), @gold},
            {bot_l, story.epochs_label, @platinum}
          ])
      end

    flat(
      film.still,
      [{svg!(svg), 0, @chart_y}] ++
        pass_layers ++
        tick_layers ++
        [box_text(tag_box, tag_layer)] ++
        stats
    )
  end

  @doc """
  Renders a full `1080×1350` 30fps H.264 MP4 binary via `ShareVideo.Canvas.render/1`.
  Returns `{:ok, mp4_bytes, metrics}` or `{:error, reason}`.
  """
  @spec render(map()) :: {:ok, binary(), map()} | {:error, term()}
  def render(story) when is_map(story) do
    film = prepare(story)
    Canvas.render(&frame(film, &1))
  end

  # --- Story builders ---

  defp build_benchmark_story(profile, platform) do
    gen = List.first(profile.generation_speed) || profile.selected_submission
    decode = (gen[:decode_tok_s] || gen[:headline_numeric] || 95.0) * 1.0
    prefill = (gen[:prefill_tok_s] || decode * 7.2) * 1.0
    ttft = (gen[:ttft_ms] || 210) * 1.0
    model_name = gen[:model_display_name] || "Qwen4-35B-A3B"
    setup_label = gen[:setup_label] || gen[:engine] || "Apple MLX 4-bit"

    bars = [
      %{
        label: "Decode speed · #{model_name}",
        sublabel: "#{setup_label} · steady token generation",
        value: decode,
        unit: "tok/s",
        ratio: min(max(decode / 160.0, 0.18), 0.96),
        color: @teal
      },
      %{
        label: "Prefill throughput",
        sublabel: "512-token prompt ingestion · speed-mem-v1",
        value: prefill,
        unit: "tok/s",
        ratio: min(max(prefill / 1400.0, 0.22), 0.96),
        color: @sky
      },
      %{
        label: "Time to first token (TTFT)",
        sublabel: "Lower is snappier · offline local latency",
        value: ttft,
        unit: "ms",
        ratio: min(max(1.0 - ttft / 1000.0, 0.25), 0.92),
        color: @gold
      }
    ]

    %{
      kind: :benchmark,
      slug: profile.machine_slug,
      platform: platform,
      cache_key: "benchmark:#{profile.machine_slug}:#{platform}",
      frame_color: @teal,
      accent_color: @teal,
      eyebrow: "Cloak Benchmarks · Speed Film",
      title: profile.machine_title,
      subtitle: "#{model_name} · #{setup_label}",
      pill: "cloak-bench/1",
      footer_url: "regents.sh/cloak/benchmarks",
      decode_tok_s: decode,
      prefill_tok_s: prefill,
      ttft_ms: ttft,
      bars: bars
    }
  end

  defp build_uplift_story(preset, platform) do
    %{
      kind: :uplift,
      slug: preset.slug,
      platform: platform,
      cache_key: "uplift:#{preset.slug}:#{platform}",
      frame_color: @emerald,
      accent_color: @lime,
      curve_color: @lime,
      eyebrow: preset.eyebrow,
      title: preset.title,
      subtitle: preset.subtitle,
      pill: preset.pill,
      footer_url: "regents.sh/techtree",
      unit: preset.unit,
      pass_bar: preset.pass_bar,
      stat_top_label: preset.peak_label,
      stat_bot_label: "Net Lift",
      points: preset.points
    }
  end

  defp build_staking_story(preset, platform) do
    %{
      kind: :staking,
      slug: preset.slug,
      platform: platform,
      cache_key: "staking:#{preset.slug}:#{platform}",
      frame_color: @gold,
      accent_color: @gold,
      curve_color: @gold,
      eyebrow: preset.eyebrow,
      title: preset.title,
      subtitle: preset.subtitle,
      pill: preset.pill,
      footer_url: "regents.sh/stake",
      unit: preset.unit,
      stat_top_label: preset.metric_top_label,
      stat_bot_label: preset.metric_bot_label,
      epochs_label: preset.epochs_label,
      points: preset.points
    }
  end

  # --- Static 1080×1350 still frame matching ShareVideo.Canvas geometry ---

  defp build_still(story) do
    {panel_w, panel_h} = {@width - 2 * @border, @band_y - @border}
    grid = for row <- 0..3, do: @top + row * div(@floor - @top, 4)
    pill_layer = text!(story.pill, 24, story.accent_color)
    pill_w = Image.width(pill_layer) + 36
    pill_h = 42
    pill_y = @strip_y + 198

    cx = @emblem_x + div(@emblem, 2)
    cy = @emblem_y + div(@emblem, 2)

    svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}">
      <defs>
        <radialGradient id="filmGlow" cx="#{cx / @width}" cy="#{cy / @height}" r="0.58">
          <stop offset="0" stop-color="#{story.frame_color}" stop-opacity="0.14"/>
          <stop offset="1" stop-color="#{story.frame_color}" stop-opacity="0"/>
        </radialGradient>
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{story.frame_color}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="#{@field}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="url(#filmGlow)"/>
      #{Enum.map_join(grid, "\n", &~s|<line x1="#{@x0}" y1="#{&1}" x2="#{@x1}" y2="#{&1}" stroke="#{@edge}" stroke-width="2" stroke-dasharray="2 9" stroke-linecap="round"/>|)}
      <line x1="#{@x0}" y1="#{@floor}" x2="#{@x1}" y2="#{@floor}" stroke="#{@edge}" stroke-width="2"/>
      <rect x="#{@strip_x}" y="#{@strip_y}" width="#{@strip_w}" height="#{@strip_h}" rx="40" fill="#{@strip}" stroke="#{@edge}" stroke-width="2"/>
      <rect x="#{@emblem_x}" y="#{@emblem_y}" width="#{@emblem}" height="#{@emblem}" rx="28" fill="#161614" stroke="#{story.frame_color}" stroke-width="2.5"/>
      #{crown_svg(@emblem_x + 22, @emblem_y + 34, 42, story.frame_color)}
      <rect x="#{@words_x}" y="#{pill_y}" width="#{pill_w}" height="#{pill_h}" rx="21" fill="none" stroke="#{story.accent_color}" stroke-width="2"/>
      #{crown_svg(@border + 28, @band_y + 42, 34, @field)}
    </svg>
    """

    eyebrow_l = fit!(story.eyebrow, 38, story.accent_color, @x1 - @x0)
    title_l = title_layer(story.title, [44, 38, 34, 30])
    sub_l = fit!(story.subtitle, 22, @muted, @words_max_w)
    brand_l = fit!("Cloak app on #{story.platform}", 34, @field, 440)
    site_l = fit!(story.footer_url, 32, @field, 480)
    band_h = @height - @band_y

    layers = [
      {eyebrow_l, @x0, 62},
      {title_l, @words_x, @strip_y + 42},
      {sub_l, @words_x, @strip_y + 114},
      {pill_layer, @words_x + 18, pill_y + div(pill_h - Image.height(pill_layer), 2)},
      {brand_l, @border + 104, @band_y + div(band_h - Image.height(brand_l), 2)},
      {site_l, @width - @border - 28 - Image.width(site_l),
       @band_y + div(band_h - Image.height(site_l), 2)}
    ]

    {:ok, still} = Image.copy_memory(flat(svg!(svg), layers))
    still
  end

  defp crown_svg(x, y, height, color) do
    {left, top, _, box_h} = @mark_box

    squares =
      Enum.map_join(@mark_squares, fn {sx, sy} ->
        ~s|<rect x="#{sx}" y="#{sy}" width="34" height="34"/>|
      end)

    ~s|<g fill="#{color}" transform="translate(#{x} #{y}) scale(#{height / box_h}) translate(#{-left} #{-top})">#{squares}</g>|
  end

  # --- Curve geometry helpers ---

  defp y_for({lo, hi}, value), do: @low - (value - lo) / max(hi - lo, 1.0e-6) * (@low - @high)

  defp interpolate_curve([only], _p), do: {only.x, only.y, only.value, [{only.x, only.y}]}

  defp interpolate_curve(coords, p) do
    p = min(max(p, 0.0), 1.0)
    passed = Enum.filter(coords, &(&1.frac <= p))

    case Enum.find(coords, &(&1.frac > p)) do
      nil ->
        last = List.last(coords)
        {last.x, last.y, last.value, Enum.map(coords, &{&1.x, &1.y})}

      next_pt ->
        prev_pt = List.last(passed) || hd(coords)
        span = max(next_pt.frac - prev_pt.frac, 1.0e-6)
        local = min(max((p - prev_pt.frac) / span, 0.0), 1.0)
        tx = prev_pt.x + (next_pt.x - prev_pt.x) * local
        ty = prev_pt.y + (next_pt.y - prev_pt.y) * local
        tval = prev_pt.value + (next_pt.value - prev_pt.value) * local
        pts = Enum.map(passed, &{&1.x, &1.y}) ++ [{tx, ty}]
        {tx, ty, tval, Enum.dedup(pts)}
    end
  end

  defp curve_area_svg([{px, py}], _grad, stroke) do
    ~s|<circle cx="#{n(px)}" cy="#{n(py)}" r="4" fill="#{stroke}"/>|
  end

  defp curve_area_svg(points, grad, stroke) do
    line = smooth_path(points)
    {first_x, _} = hd(points)
    {last_x, _} = List.last(points)

    """
    <path d="#{line} L#{n(last_x)} #{@floor} L#{n(first_x)} #{@floor} Z" fill="url(##{grad})"/>
    <path d="#{line}" fill="none" stroke="#{stroke}" stroke-width="5" stroke-linejoin="round" stroke-linecap="round"/>
    """
  end

  defp smooth_path(points) do
    padded = List.to_tuple([hd(points)] ++ points ++ [List.last(points), List.last(points)])
    {px, py} = hd(points)

    segs =
      for i <- 1..(length(points) - 1) do
        {{x0, y0}, {x1, y1}, {x2, y2}, {x3, y3}} =
          {elem(padded, i - 1), elem(padded, i), elem(padded, i + 1), elem(padded, i + 2)}

        "C#{n(x1 + (x2 - x0) / 6)} #{n(y1 + (y2 - y0) / 6)} #{n(x2 - (x3 - x1) / 6)} #{n(y2 - (y3 - y1) / 6)} #{n(x2)} #{n(y2)}"
      end

    "M#{n(px)} #{n(py)} " <> Enum.join(segs, " ")
  end

  defp floating_tag_box(px, py, tag) do
    {w, h} = {Image.width(tag) + 28, 40}
    left = if px + 20 + w > @width - 28, do: px - 20 - w, else: px + 20
    top = min(max(py - h - 18, @chart_y + 16), @floor - h - 16)
    %{x: round(left), y: round(top), w: w, h: h}
  end

  defp format_bar_value(val, "ms"), do: "#{round(val)} ms"
  defp format_bar_value(val, unit), do: "#{Float.round(val * 1.0, 1)} #{unit}"

  defp format_curve_value(val, "%", :uplift), do: "#{Float.round(val * 1.0, 1)}%"
  defp format_curve_value(val, unit, :staking), do: "#{Float.round(val * 1.0, 1)}#{unit}"
  defp format_curve_value(val, unit, _), do: "#{Float.round(val * 1.0, 1)} #{unit}"

  defp valid_slug?(slug) when is_binary(slug) do
    Regex.match?(~r/\A[a-z0-9][a-z0-9-]{1,79}\z/, slug)
  end

  defp valid_slug?(_), do: false
end
