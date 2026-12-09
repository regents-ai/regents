defmodule RegentsWeb.Techtree.ShareCard.Film do
  @moduledoc """
  Draws Techtree's animated share card video (1080×1350 H.264 MP4, 30 fps,
  6 seconds) and looping animated GIF (480×600, 10 fps, 6 seconds) in a single
  frame pass from a `RegentsWeb.Techtree.ShareCard.Story`.

  Follows the visual grammar of Autolaunch's onchain stock share videos:
  a signature Canopy emerald border widening into a `techtree · regents.sh`
  footer band, a dark obsidian telemetry canvas with subtle grid lines and a
  pulsing live beacon, and a bottom proof strip carrying the output's title,
  context, verdict badge, and right-aligned headline figures.

  Every static layer is drawn once and held in memory across frames; each frame
  draws only the moving telemetry and live counters, piping raw RGB into the
  container's bundled `ffmpeg` for the MP4 and assembling sampled resized frames
  via `Vix` (`libvips`/`cgif`) for the looping GIF.
  """

  alias Vix.Vips.{Image, MutableImage, Operation}

  @width 1080
  @height 1350
  @fps 30
  @frames 180

  # Sample 60 frames (every 3rd video frame = 10 fps over 6 seconds) at 480x600
  # for a sharp, lightweight (~0.6-1.4 MB) GIF that loops smoothly everywhere.
  @gif_stride 3
  @gif_scale 480 / @width
  @gif_height 600
  @gif_delay_ms 100

  @emerald "#1E6B45"
  @obsidian "#0C1410"
  @strip "#131F18"
  @edge "#243A2D"
  @platinum "#F3F6EE"
  @muted "#94A89B"
  @lime "#C8F25C"
  @signal "#2FA866"
  @powder "#AECACD"
  @slate "#53675C"
  @tangerine "#FF5B19"

  @border 28
  @band_y 1222

  # Telemetry chart horizontal bounds inside the dark panel.
  @x0 76
  @x1 1004

  # Bottom proof strip (mirrors Autolaunch's strip geometry).
  @strip_x 56
  @strip_y 846
  @strip_w @width - 2 * @strip_x
  @strip_h 340
  @inset 38
  @emblem 116
  @emblem_x @strip_x + @inset
  @emblem_y @strip_y + 42
  @words_x @emblem_x + @emblem + 30
  @right @strip_x + @strip_w - @inset
  @kpi_max_w 276

  @crown_box {31, 46, 178, 106}
  @crown_squares [{31, 46}, {103, 46}, {175, 46}] ++
                   for(y <- [82, 118], x <- [31, 67, 103, 139, 175], do: {x, y})

  @doc "Dimensions of the rendered MP4 video."
  @spec video_size() :: {pos_integer(), pos_integer()}
  def video_size, do: {@width, @height}

  @doc "Dimensions of the rendered animated GIF."
  @spec gif_size() :: {pos_integer(), pos_integer()}
  def gif_size, do: {480, @gif_height}

  @doc """
  Renders both the 1080×1350 H.264 MP4 and the 480×600 animated GIF in one pass.
  Returns `{:ok, %{mp4: mp4_bytes, gif: gif_bytes, metrics: map()}}` or `{:error, reason}`.
  """
  @spec render_both(map()) ::
          {:ok, %{mp4: binary(), gif: binary(), metrics: map()}} | {:error, term()}
  def render_both(story) do
    started = System.monotonic_time(:millisecond)
    film = prepare(story)

    tmp_path =
      Path.join(System.tmp_dir!(), "techtree-share-#{System.unique_integer([:positive])}.mp4")

    try do
      with {:ok, gif_frames, peak} <- encode_mp4_collecting_gif_frames(film, tmp_path),
           {:ok, mp4} <- :file.read_file(tmp_path),
           {:ok, gif} <- encode_gif(gif_frames) do
        {:ok,
         %{
           mp4: mp4,
           gif: gif,
           metrics: %{
             ms: System.monotonic_time(:millisecond) - started,
             mp4_bytes: byte_size(mp4),
             gif_bytes: byte_size(gif),
             peak_bytes: peak
           }
         }}
      end
    after
      :file.delete(tmp_path)
    end
  end

  @doc "Renders only a single frame as a `Vix.Vips.Image` (useful for QA inspection and tests)."
  @spec frame_image(map(), non_neg_integer()) :: Image.t()
  def frame_image(story, index) when is_integer(index) and index >= 0 and index < @frames do
    story |> prepare() |> render_frame(index)
  end

  # --- Static pre-rendered base ----------------------------------------------

  defp prepare(story) do
    %{
      story: story,
      still: build_still(story),
      verdict_text: layer(story.verdict_label, :label, 22, @obsidian),
      delta_text: layer(story.delta_pill, :words, 30, @obsidian),
      bar_labels: prepare_bar_labels(story),
      result_labels: prepare_result_labels(story),
      receipt_layers: prepare_receipt_layers(story)
    }
  end

  defp build_still(story) do
    brand = layer("techtree · regents.sh", :words, 48, @obsidian)
    receipt = layer(story.receipt_tag, :label, 20, @obsidian)
    eyebrow = fit(story.eyebrow, :label, 20, @muted, 650)
    period = fit(story.period, :words, 24, @muted, 650)

    title_max_w = @right - @kpi_max_w - 28 - @words_x
    title_size = if String.length(story.title) > 36, do: 34, else: 40
    title_step = if title_size == 34, do: 42, else: 48
    title_lines = wrap(story.title, :words, title_size, @platinum, max(title_max_w, 340), 2)
    subtitle = fit(story.subtitle, :words, 23, @muted, max(title_max_w, 340))

    title_y = @strip_y + 42

    title_layers =
      Enum.with_index(title_lines, fn img, idx -> {img, @words_x, title_y + idx * title_step} end)

    sub_y = title_y + length(title_lines) * title_step + 14

    pill_text = layer(story.verdict_label, :label, 19, @lime)
    pill_w = Image.width(pill_text) + 32
    pill_y = @strip_y + @strip_h - 74

    kpi_layers = build_kpi_layers(story)

    layers =
      [
        {eyebrow, @x0 + 34, 62},
        {period, @x0, 96},
        {brand, @border + 84, @band_y + div(@height - @band_y - Image.height(brand), 2) - 2},
        {receipt, @width - @border - 24 - Image.width(receipt),
         @band_y + div(@height - @band_y - Image.height(receipt), 2)},
        {subtitle, @words_x, sub_y},
        {pill_text, @words_x + 16, pill_y + div(40 - Image.height(pill_text), 2)}
      ] ++ title_layers ++ kpi_layers

    {:ok, still} = Image.copy_memory(flat(svg!(still_svg(pill_w, pill_y)), layers))
    still
  end

  defp build_kpi_layers(story) do
    [{top_lbl, top_val}, {bot_lbl, bot_val}] = [story.kpi_top, story.kpi_bottom]
    top_l = layer(String.upcase(top_lbl), :label, 19, @muted)
    top_v = figure(top_val, @lime, @kpi_max_w, [48, 42, 36, 30, 26])
    bot_l = layer(String.upcase(bot_lbl), :label, 19, @muted)
    bot_v = figure(bot_val, @platinum, @kpi_max_w, [38, 32, 28, 24, 21])

    [
      {top_l, @right - Image.width(top_l), @strip_y + 42},
      {top_v, @right - Image.width(top_v), @strip_y + 72},
      {bot_l, @right - Image.width(bot_l), @strip_y + 188},
      {bot_v, @right - Image.width(bot_v), @strip_y + 218}
    ]
  end

  defp still_svg(pill_w, pill_y) do
    panel_w = @width - 2 * @border
    panel_h = @band_y - @border
    grid = for row <- 0..4, do: 220 + row * 136

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}">
      <defs>
        <radialGradient id="canopyGlow" cx="0.72" cy="0.34" r="0.58">
          <stop offset="0" stop-color="#{@signal}" stop-opacity="0.18"/>
          <stop offset="1" stop-color="#{@signal}" stop-opacity="0"/>
        </radialGradient>
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{@emerald}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="#{@obsidian}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="url(#canopyGlow)"/>
      <rect x="#{@border + 1}" y="#{@border + 1}" width="#{panel_w - 2}" height="#{panel_h - 2}" rx="47" fill="none" stroke="#{@edge}" stroke-width="2"/>
      #{Enum.map_join(grid, "\n", &~s|<line x1="#{@x0}" y1="#{&1}" x2="#{@x1}" y2="#{&1}" stroke="#{@edge}" stroke-width="1.5" stroke-dasharray="3 10" stroke-linecap="round"/>|)}
      <line x1="#{@x0}" y1="792" x2="#{@x1}" y2="792" stroke="#{@edge}" stroke-width="2"/>
      <rect x="#{@strip_x}" y="#{@strip_y}" width="#{@strip_w}" height="#{@strip_h}" rx="40" fill="#{@strip}" stroke="#{@edge}" stroke-width="2"/>
      <rect x="#{@emblem_x}" y="#{@emblem_y}" width="#{@emblem}" height="#{@emblem}" rx="26" fill="#{@emerald}"/>
      #{crown_svg(@emblem_x + 20, @emblem_y + 34, 76, @platinum)}
      <rect x="#{@words_x}" y="#{pill_y}" width="#{pill_w}" height="40" rx="20" fill="none" stroke="#{@lime}" stroke-width="2"/>
      <rect x="#{@strip_x + @strip_w - @kpi_max_w - @inset - 22}" y="#{@strip_y + 42}" width="1.5" height="#{@strip_h - 84}" fill="#{@edge}"/>
      #{crown_svg(@border + 20, @band_y + 46, 52, @obsidian)}
    </svg>
    """
  end

  defp prepare_bar_labels(%{chart_kind: :bars, arms: arms}) do
    Enum.map(arms, fn arm ->
      %{
        arm: arm,
        label: fit(arm.label, :words, 28, @platinum, 680),
        count: fit(arm.count, :words, 22, @muted, 360)
      }
    end)
  end

  defp prepare_bar_labels(_), do: []

  defp prepare_result_labels(%{chart_kind: :result_tasks}) do
    %{
      without: layer("Without Skill", :words, 28, @muted),
      with: layer("With Skill", :words, 28, @platinum),
      matrix_title: layer("PER-TASK VERIFIED OUTCOMES", :label, 18, @muted)
    }
  end

  defp prepare_result_labels(_), do: nil

  defp prepare_receipt_layers(%{chart_kind: :receipt, receipt_lines: lines}) do
    lines
    |> Enum.take(5)
    |> Enum.map(fn {label, value} ->
      %{
        label: layer(String.upcase(label), :label, 19, @muted),
        value: fit(value, :words, 32, @platinum, 780)
      }
    end)
  end

  defp prepare_receipt_layers(_), do: []

  # --- Per-frame animation ----------------------------------------------------

  defp render_frame(film, index) do
    {chart_svg, chart_layers} =
      case film.story.chart_kind do
        :bars -> render_bars_frame(film, index)
        :result_tasks -> render_result_frame(film, index)
        :receipt -> render_receipt_frame(film, index)
      end

    {header_svg, header_layers} = render_header_badge(film, index)

    overlay =
      svg!("""
      <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@band_y}">
        <defs>
          <linearGradient id="winGrad" x1="0" y1="0" x2="1" y2="0">
            <stop offset="0" stop-color="#{@signal}"/>
            <stop offset="1" stop-color="#{@lime}"/>
          </linearGradient>
        </defs>
        #{header_svg}
        #{chart_svg}
      </svg>
      """)

    flat(film.still, [{overlay, 0, 0} | header_layers ++ chart_layers])
  end

  defp render_header_badge(film, index) do
    phase = rem(index, @fps) / @fps
    dot_x = @x0 + 8
    dot_y = 74

    beacon = """
    <circle cx="#{dot_x}" cy="#{dot_y}" r="#{n(7 + 12 * phase)}" fill="#{@lime}" opacity="#{n(0.45 * (1 - phase))}"/>
    <circle cx="#{dot_x}" cy="#{dot_y}" r="6.5" fill="#{@lime}"/>
    """

    scale = pop(progress(index, 2, 14))
    vt = film.verdict_text
    pw = Image.width(vt) + 38
    ph = 44
    px = @x1 - pw
    py = 56
    cx = px + pw / 2
    cy = py + ph / 2

    pill = """
    <g transform="translate(#{n(cx)} #{n(cy)}) scale(#{n(scale)})">
      <rect x="#{n(-pw / 2)}" y="#{n(-ph / 2)}" width="#{pw}" height="#{ph}" rx="22" fill="#{@lime}"/>
    </g>
    """

    layers =
      if index >= 6 do
        [{vt, px + 19, py + div(ph - Image.height(vt), 2)}]
      else
        []
      end

    {beacon <> pill, layers}
  end

  defp render_bars_frame(film, index) do
    arms = film.bar_labels
    count = max(length(arms), 1)
    track_w = @x1 - @x0
    bar_h = if count <= 2, do: 54, else: 42
    row_step = if count <= 2, do: 204, else: div(560, count)
    start_y = if count <= 2, do: 274, else: 226

    {bar_svgs, bar_layers, base_tip_x, win_info} =
      arms
      |> Enum.with_index()
      |> Enum.reduce({[], [], nil, nil}, fn {%{arm: arm, label: lbl, count: cnt}, idx},
                                            {svgs, lyrs, b_x, w_info} ->
        from_f = 12 + idx * 14
        to_f = from_f + 56
        p = ease(progress(index, from_f, to_f))
        cur_pct = max(arm.pct * p, 0.0) + 0.0
        fill_w = track_w * cur_pct / 100.0
        y = start_y + idx * row_step
        cy = y + bar_h / 2
        clip_id = "fbar-#{idx}"

        fill =
          case arm.role do
            :winner -> "url(#winGrad)"
            :winner_secondary -> @signal
            :reference -> @powder
            _ -> @slate
          end

        tip_svg =
          if arm.role == :winner and fill_w > 6.0 do
            tip_beacon(min(@x0 + fill_w, @x1 - 8.0), cy, @lime, @obsidian, index)
          else
            ""
          end

        svg = """
        <clipPath id="#{clip_id}"><rect x="#{@x0}" y="#{y}" width="#{track_w}" height="#{bar_h}" rx="#{div(bar_h, 2)}"/></clipPath>
        <rect x="#{@x0}" y="#{y}" width="#{track_w}" height="#{bar_h}" rx="#{div(bar_h, 2)}" fill="#101B15" stroke="#{@edge}" stroke-width="1.5"/>
        #{if fill_w > 0.5, do: ~s|<rect x="#{@x0}" y="#{y}" width="#{n(fill_w)}" height="#{bar_h}" fill="#{fill}" clip-path="url(##{clip_id})"/>|, else: ""}
        #{tip_svg}
        """

        val_text =
          if p >= 0.999,
            do: arm.score_text,
            else: "#{:erlang.float_to_binary(cur_pct, decimals: 1)}%"

        val_color = if arm.role == :winner, do: @lime, else: @platinum
        val_img = layer(val_text, :words, 34, val_color)

        row_layers = [
          {lbl, @x0, y - 44},
          {val_img, @x1 - Image.width(val_img), y - 48},
          {cnt, @x0, y + bar_h + 10}
        ]

        next_bx = if arm.role == :baseline, do: @x0 + track_w * arm.pct / 100.0, else: b_x
        next_win = if arm.role == :winner, do: {@x0 + fill_w, y, bar_h}, else: w_info
        {[svg | svgs], row_layers ++ lyrs, next_bx, next_win}
      end)

    # Dashed baseline or pass-bar marker fading in cleanly.
    ref_pct = film.story.pass_bar
    ref_opacity = progress(index, 66, 86)

    ref_svg =
      cond do
        is_number(ref_pct) and ref_opacity > 0 ->
          rx = @x0 + track_w * ref_pct / 100.0

          ~s|<line x1="#{n(rx)}" y1="#{start_y - 26}" x2="#{n(rx)}" y2="#{start_y + count * row_step - 56}" stroke="#{@tangerine}" stroke-width="3" stroke-dasharray="10 10" opacity="#{n(ref_opacity)}"/>|

        is_number(base_tip_x) and base_tip_x > @x0 + 24 and ref_opacity > 0 ->
          ~s|<line x1="#{n(base_tip_x)}" y1="#{start_y - 14}" x2="#{n(base_tip_x)}" y2="#{start_y + count * row_step - 64}" stroke="#{@muted}" stroke-width="2" stroke-dasharray="8 8" opacity="#{n(ref_opacity * 0.55)}"/>|

        true ->
          ""
      end

    # Optional proportional case-outcome breakdown strip for 2-arm comparisons.
    {case_svg, case_layers} = render_case_strip(film.story, index, track_w)

    # Spring-pop uplift callout pill at the end of the winning bar sweep.
    {callout_svg, callout_layers} =
      render_delta_pill(film.delta_text, index, 86, win_info)

    {Enum.join(Enum.reverse(bar_svgs), "\n") <>
       "\n" <> ref_svg <> "\n" <> case_svg <> "\n" <> callout_svg,
     bar_layers ++ case_layers ++ callout_layers}
  end

  defp render_case_strip(%{case_counts: %{better: b, same: s, worse: w}}, index, track_w)
       when b + s + w > 0 do
    p = ease(progress(index, 62, 98))

    if p <= 0.01 do
      {"", []}
    else
      total = b + s + w
      y = 636
      h = 24
      bw = track_w * (b / total) * p
      sw = track_w * (s / total) * p
      ww = track_w * (w / total) * p

      svg = """
      <clipPath id="fcases"><rect x="#{@x0}" y="#{y}" width="#{track_w}" height="#{h}" rx="12"/></clipPath>
      <rect x="#{@x0}" y="#{y}" width="#{track_w}" height="#{h}" rx="12" fill="#101B15" stroke="#{@edge}" stroke-width="1.2"/>
      <g clip-path="url(#fcases)">
        <rect x="#{@x0}" y="#{y}" width="#{n(bw)}" height="#{h}" fill="#{@lime}"/>
        <rect x="#{n(@x0 + bw)}" y="#{y}" width="#{n(sw)}" height="#{h}" fill="#364D40"/>
        <rect x="#{n(@x0 + bw + sw)}" y="#{y}" width="#{n(ww)}" height="#{h}" fill="#{@tangerine}"/>
      </g>
      """

      lbl = layer("HELD-OUT CASE OUTCOMES", :label, 18, @muted)

      cnt =
        layer(
          "#{round(b * p)} better · #{round(s * p)} same · #{round(w * p)} worse",
          :words,
          26,
          @platinum
        )

      {svg, [{lbl, @x0, y - 34}, {cnt, @x0, y + h + 16}]}
    end
  end

  defp render_case_strip(_story, _index, _track_w), do: {"", []}

  defp render_result_frame(film, index) do
    rc = film.story.result_chart
    labels = film.result_labels
    track_w = @x1 - @x0
    bar_h = 46

    max_score = max(max(abs(rc.baseline_mean), abs(rc.candidate_mean)), 0.001)
    scale_top = if max_score <= 1.0, do: 1.0, else: max_score * 1.12

    p_base = ease(progress(index, 12, 56))
    p_cand = ease(progress(index, 26, 82))

    base_cur = max(rc.baseline_mean * p_base, 0.0) + 0.0
    cand_cur = max(rc.candidate_mean * p_cand, 0.0) + 0.0

    base_w = track_w * base_cur / scale_top
    cand_w = track_w * cand_cur / scale_top

    y1 = 236
    y2 = 368

    bars_svg = """
    <clipPath id="rbar-1"><rect x="#{@x0}" y="#{y1}" width="#{track_w}" height="#{bar_h}" rx="23"/></clipPath>
    <clipPath id="rbar-2"><rect x="#{@x0}" y="#{y2}" width="#{track_w}" height="#{bar_h}" rx="23"/></clipPath>
    <rect x="#{@x0}" y="#{y1}" width="#{track_w}" height="#{bar_h}" rx="23" fill="#101B15" stroke="#{@edge}" stroke-width="1.5"/>
    #{if base_w > 0.5, do: ~s|<rect x="#{@x0}" y="#{y1}" width="#{n(base_w)}" height="#{bar_h}" fill="#{@slate}" clip-path="url(#rbar-1)"/>|, else: ""}
    <rect x="#{@x0}" y="#{y2}" width="#{track_w}" height="#{bar_h}" rx="23" fill="#101B15" stroke="#{@edge}" stroke-width="1.5"/>
    #{if cand_w > 0.5, do: ~s|<rect x="#{@x0}" y="#{y2}" width="#{n(cand_w)}" height="#{bar_h}" fill="url(#winGrad)" clip-path="url(#rbar-2)"/>|, else: ""}
    #{if cand_w > 6.0, do: tip_beacon(min(@x0 + cand_w, @x1 - 8.0), y2 + bar_h / 2, @lime, @obsidian, index), else: ""}
    """

    base_val =
      layer(
        if(p_base >= 0.999, do: rc.baseline_text, else: format_three(base_cur)),
        :words,
        34,
        @platinum
      )

    cand_val =
      layer(
        if(p_cand >= 0.999, do: rc.candidate_text, else: format_three(cand_cur)),
        :words,
        34,
        @lime
      )

    # Animated per-task outcome matrix (lights up left-to-right across frames 32..108).
    tasks = rc.tasks
    total = max(length(tasks), 1)
    cols = min(total, 12)
    cell_gap = 12
    cell_w = min(div(track_w - (cols - 1) * cell_gap, cols), 64)
    cell_h = 44
    matrix_y = 528

    revealed_count =
      if index < 32 do
        0
      else
        min(trunc(progress(index, 32, 108) * total) + 1, total)
      end

    {cells_svg, wins_now, ties_now, losses_now} =
      tasks
      |> Enum.take(36)
      |> Enum.with_index()
      |> Enum.reduce({[], 0, 0, 0}, fn {outcome, idx}, {acc, w, t, l} ->
        col = rem(idx, cols)
        row = div(idx, cols)
        cx = @x0 + col * (cell_w + cell_gap)
        cy = matrix_y + row * (cell_h + cell_gap)
        shown? = idx < revealed_count

        fill =
          if shown? do
            case outcome do
              :better -> @lime
              :worse -> @tangerine
              :same -> "#364D40"
            end
          else
            "#101B15"
          end

        rect =
          ~s|<rect x="#{cx}" y="#{cy}" width="#{cell_w}" height="#{cell_h}" rx="10" fill="#{fill}" stroke="#{@edge}" stroke-width="1.2"/>|

        {w2, t2, l2} =
          if shown? do
            case outcome do
              :better -> {w + 1, t, l}
              :same -> {w, t + 1, l}
              :worse -> {w, t, l + 1}
            end
          else
            {w, t, l}
          end

        {[rect | acc], w2, t2, l2}
      end)

    {wins_display, ties_display, losses_display} =
      if revealed_count >= total,
        do: {rc.wins, rc.ties, rc.losses},
        else: {wins_now, ties_now, losses_now}

    counts_line =
      layer(
        "#{wins_display} better  ·  #{ties_display} same  ·  #{losses_display} worse",
        :words,
        28,
        @platinum
      )

    {callout_svg, callout_layers} =
      render_delta_pill(film.delta_text, index, 86, {@x0 + cand_w, y2, bar_h})

    layers =
      [
        {labels.without, @x0, y1 - 44},
        {base_val, @x1 - Image.width(base_val), y1 - 48},
        {labels.with, @x0, y2 - 44},
        {cand_val, @x1 - Image.width(cand_val), y2 - 48},
        {labels.matrix_title, @x0, matrix_y - 36},
        {counts_line, @x0, 728}
      ] ++ callout_layers

    {bars_svg <> "\n" <> Enum.join(Enum.reverse(cells_svg), "\n") <> "\n" <> callout_svg, layers}
  end

  defp render_receipt_frame(film, index) do
    rows = film.receipt_layers
    track_w = @x1 - @x0
    row_h = 98
    gap = 20
    top = 216

    {svgs, layers} =
      rows
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {%{label: lbl, value: val}, idx}, {s_acc, l_acc} ->
        from_f = 14 + idx * 14
        p = progress(index, from_f, from_f + 16)

        if p > 0.01 do
          y = top + idx * (row_h + gap)
          scale = pop(p)
          cx = @x0 + 42
          cy = y + div(row_h, 2)

          box = """
          <rect x="#{@x0}" y="#{y}" width="#{track_w}" height="#{row_h}" rx="24" fill="#101B15" stroke="#{@edge}" stroke-width="1.5" opacity="#{n(p)}"/>
          <g transform="translate(#{cx} #{cy}) scale(#{n(scale)})">
            <circle cx="0" cy="0" r="18" fill="#{@signal}"/>
            <path d="M-7 1 L-2 6 L8 -5" fill="none" stroke="#{@obsidian}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
          </g>
          """

          {[box | s_acc],
           [faded({lbl, @x0 + 82, y + 18}, p), faded({val, @x0 + 82, y + 46}, p) | l_acc]}
        else
          {s_acc, l_acc}
        end
      end)

    {Enum.join(Enum.reverse(svgs), "\n"), layers}
  end

  defp render_delta_pill(delta_text, index, start_frame, _win_info) do
    if index < start_frame do
      {"", []}
    else
      scale = pop(progress(index, start_frame, start_frame + 12))
      pw = Image.width(delta_text) + 42
      ph = 56
      px = @x1 - pw
      py = 718
      cx = px + pw / 2
      cy = py + ph / 2

      svg = """
      <g transform="translate(#{n(cx)} #{n(cy)}) scale(#{n(scale)})">
        <rect x="#{n(-pw / 2)}" y="#{n(-ph / 2)}" width="#{pw}" height="#{ph}" rx="28" fill="#{@lime}"/>
      </g>
      """

      layers =
        if index >= start_frame + 4 do
          [{delta_text, px + 21, py + div(ph - Image.height(delta_text), 2)}]
        else
          []
        end

      {svg, layers}
    end
  end

  # --- Encoding pipeline (single-pass MP4 + GIF) ------------------------------

  defp encode_mp4_collecting_gif_frames(film, path) do
    with sh when is_binary(sh) <- System.find_executable("sh"),
         ffmpeg_bin when is_binary(ffmpeg_bin) <- find_ffmpeg() do
      port =
        Port.open({:spawn_executable, sh}, [
          :binary,
          :exit_status,
          :stderr_to_stdout,
          args:
            [
              "-c",
              ~s|head -c "$0" \| { nice -n 10 "$@"; status=$?; cat > /dev/null; exit $status; }|,
              "#{@frames * @width * @height * 3}"
            ] ++ ffmpeg_args(ffmpeg_bin, path)
        ])

      {gif_frames_rev, peak} =
        Enum.reduce(0..(@frames - 1), {[], 0}, fn index, {gif_acc, peak} ->
          img = render_frame(film, index)
          Port.command(port, rgb_pixels(img))

          next_gif =
            if rem(index, @gif_stride) == 0 do
              {:ok, small} = Operation.resize(img, @gif_scale)
              {:ok, small_rgb} = Operation.extract_band(small, 0, n: 3)
              {:ok, small_u8} = Operation.cast(small_rgb, :VIPS_FORMAT_UCHAR)
              [small_u8 | gif_acc]
            else
              gif_acc
            end

          {next_gif, max(peak, :erlang.memory(:total))}
        end)

      case await_ffmpeg(port, []) do
        :ok -> {:ok, Enum.reverse(gif_frames_rev), peak}
        error -> error
      end
    else
      nil -> {:error, :ffmpeg_unavailable}
    end
  end

  defp encode_gif(frames) do
    count = length(frames)
    delays = List.duplicate(@gif_delay_ms, count)

    with {:ok, strip} <- Operation.arrayjoin(frames, across: 1),
         {:ok, strip} <- Operation.copy(strip),
         {:ok, animated} <-
           Image.mutate(strip, fn mut ->
             :ok = MutableImage.set(mut, "page-height", :gint, @gif_height)
             :ok = MutableImage.set(mut, "delay", :VipsArrayInt, delays)
             :ok = MutableImage.set(mut, "loop", :gint, 0)
           end) do
      Operation.gifsave_buffer(animated,
        dither: 0.45,
        effort: 4,
        bitdepth: 7,
        interframe_maxerror: 3
      )
    end
  end

  defp find_ffmpeg do
    System.find_executable("ffmpeg") ||
      Enum.find(
        [
          "/usr/local/bin/ffmpeg",
          "/opt/homebrew/bin/ffmpeg",
          "/Users/sean/.darkbloom/bin/ffmpeg"
        ],
        &File.exists?/1
      )
  end

  defp await_ffmpeg(port, said) do
    receive do
      {^port, {:data, words}} ->
        await_ffmpeg(port, [words | said])

      {^port, {:exit_status, 0}} ->
        :ok

      {^port, {:exit_status, status}} ->
        {:error, {:ffmpeg, status, said |> Enum.reverse() |> IO.iodata_to_binary()}}
    after
      120_000 ->
        Port.close(port)
        {:error, :ffmpeg_timeout}
    end
  end

  defp ffmpeg_args(ffmpeg_bin, path) do
    [
      ffmpeg_bin,
      "-hide_banner",
      "-loglevel",
      "error",
      "-f",
      "rawvideo",
      "-pix_fmt",
      "rgb24",
      "-s",
      "#{@width}x#{@height}",
      "-r",
      "#{@fps}",
      "-i",
      "pipe:0",
      "-c:v",
      "libx264",
      "-preset",
      "veryfast",
      "-crf",
      "21",
      "-pix_fmt",
      "yuv420p",
      "-movflags",
      "+faststart",
      "-threads",
      "1",
      "-y",
      path
    ]
  end

  # --- Drawing helpers -------------------------------------------------------

  defp rgb_pixels(image) do
    {:ok, rgb} = Operation.extract_band(image, 0, n: 3)
    {:ok, rgb} = Operation.cast(rgb, :VIPS_FORMAT_UCHAR)
    {:ok, bytes} = Image.write_to_binary(rgb)
    bytes
  end

  defp tip_beacon(x, y, color, field, index) do
    phase = rem(index, @fps) / @fps

    """
    <circle cx="#{n(x)}" cy="#{n(y)}" r="#{n(9 + 16 * phase)}" fill="#{color}" opacity="#{n(0.45 * (1 - phase))}"/>
    <circle cx="#{n(x)}" cy="#{n(y)}" r="9" fill="#{color}" stroke="#{field}" stroke-width="3"/>
    """
  end

  defp crown_svg(x, y, width, color) do
    {left, top, box_w, _box_h} = @crown_box

    squares =
      Enum.map_join(@crown_squares, fn {sx, sy} ->
        ~s|<rect x="#{sx}" y="#{sy}" width="34" height="34"/>|
      end)

    ~s|<g fill="#{color}" transform="translate(#{x} #{y}) scale(#{width / box_w}) translate(#{-left} #{-top})">#{squares}</g>|
  end

  defp faded({img, x, y}, opacity) when opacity >= 0.99, do: {img, x, y}

  defp faded({img, x, y}, opacity) do
    {:ok, alpha} = Operation.linear(img, [1.0, 1.0, 1.0, opacity], [0.0, 0.0, 0.0, 0.0])
    {:ok, alpha} = Operation.cast(alpha, :VIPS_FORMAT_UCHAR)
    {alpha, x, y}
  end

  defp flat(base, layers) do
    {:ok, image} =
      Operation.composite(
        [base | Enum.map(layers, &elem(&1, 0))],
        List.duplicate(:VIPS_BLEND_MODE_OVER, length(layers)),
        x: Enum.map(layers, &elem(&1, 1)),
        y: Enum.map(layers, &elem(&1, 2))
      )

    image
  end

  defp svg!(svg) do
    {:ok, {image, _flags}} = Operation.svgload_buffer(svg)
    image
  end

  defp figure(value, color, max, [size | smaller]) do
    img = layer(value, :words, size, color)

    cond do
      Image.width(img) <= max -> img
      smaller != [] -> figure(value, color, max, smaller)
      true -> fit(value, :words, size, color, max)
    end
  end

  defp wrap(words, kind, size, color, max, max_lines) do
    case String.split(words, " ", trim: true) do
      [] ->
        [layer("Techtree Output", kind, size, color)]

      [first | rest] ->
        lines =
          rest
          |> Enum.reduce([first], fn word, [line | done] ->
            longer = line <> " " <> word

            if Image.width(layer(longer, kind, size, color)) <= max,
              do: [longer | done],
              else: [word, line | done]
          end)
          |> Enum.reverse()

        kept = Enum.take(lines, max_lines)

        if length(lines) > max_lines do
          {head, [last]} = Enum.split(kept, max_lines - 1)

          Enum.map(head, &layer(&1, kind, size, color)) ++
            [fit(last <> "…", kind, size, color, max)]
        else
          Enum.map(kept, &fit(&1, kind, size, color, max))
        end
    end
  end

  defp fit(words, kind, size, color, max) do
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

  defp layer(words, kind, size, color) do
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

  defp progress(index, from, to), do: min(max((index - from) / (to - from), 0.0), 1.0)

  defp ease(p) do
    val = -(:math.cos(:math.pi() * p) - 1) / 2
    if val <= 0.0, do: 0.0, else: val
  end

  defp pop(p) do
    p = min(max(p, 0.0), 1.0)
    1 + 2.70158 * :math.pow(p - 1, 3) + 1.70158 * :math.pow(p - 1, 2)
  end

  defp n(value), do: :erlang.float_to_binary(value * 1.0, decimals: 1)
  defp format_three(value), do: :erlang.float_to_binary(value * 1.0, decimals: 3)
end
