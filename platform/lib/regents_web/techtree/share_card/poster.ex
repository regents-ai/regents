defmodule RegentsWeb.Techtree.ShareCard.Poster do
  @moduledoc """
  Draws the 1200×630 PNG social preview poster for any successful Techtree
  output (`RegentsWeb.Techtree.ShareCard.Story`).

  Published Climb Results delegate to `RegentsWeb.Techtree.ResultShareCard.png/1`
  so `/techtree/results/:bundle_digest/share.png` keeps its existing contract.
  Experiments, Skill comparisons, and delivered Uplift projects render in the
  same dark Canopy obsidian-in-emerald visual language as Techtree's animated
  share videos (`RegentsWeb.Techtree.ShareCard.Film`).
  """

  alias RegentsWeb.Techtree.ResultShareCard
  alias RegentsWeb.Techtree.ShareCard.Drawing
  alias Vix.Vips.{Image, Operation}

  @width 1200
  @height 630
  @border 20

  @emerald "#1E6B45"
  @obsidian "#0C1410"
  @surface "#131F18"
  @edge "#243A2D"
  @platinum "#F3F6EE"
  @muted "#94A89B"
  @lime "#C8F25C"
  @signal "#2FA866"
  @powder "#AECACD"
  @slate "#53675C"
  @tangerine "#FF5B19"

  @right_y 66

  @doc "The poster dimensions (`{1200, 630}`)."
  @spec size() :: {pos_integer(), pos_integer()}
  def size, do: {@width, @height}

  @doc "Renders the 1200×630 PNG bytes for a `Story`."
  @spec png(map()) :: binary()
  def png(%{kind: :result, raw_result_entry: %{} = entry}), do: ResultShareCard.png(entry)

  def png(story) do
    base = Drawing.svg!(canvas_svg(story))
    layers = left_layers(story) ++ right_layers(story) ++ footer_layers(story)

    Drawing.flat(base, layers)
    |> Operation.pngsave_buffer!(palette: true, Q: 90, compression: 9, effort: 7)
  end

  defp canvas_svg(story) do
    panel_x = @border
    panel_y = @border
    panel_w = @width - 2 * @border
    panel_h = @height - 2 * @border - 54
    right_x = 636
    right_y = @right_y
    right_w = 508
    right_h = 446

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}">
      <defs>
        <radialGradient id="glow" cx="0.72" cy="0.40" r="0.55">
          <stop offset="0" stop-color="#{@signal}" stop-opacity="0.18"/>
          <stop offset="1" stop-color="#{@signal}" stop-opacity="0"/>
        </radialGradient>
        <linearGradient id="winBar" x1="0" y1="0" x2="1" y2="0">
          <stop offset="0" stop-color="#{@signal}"/>
          <stop offset="1" stop-color="#{@lime}"/>
        </linearGradient>
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{@emerald}"/>
      <rect x="#{panel_x}" y="#{panel_y}" width="#{panel_w}" height="#{panel_h}" rx="28" fill="#{@obsidian}"/>
      <rect x="#{panel_x}" y="#{panel_y}" width="#{panel_w}" height="#{panel_h}" rx="28" fill="url(#glow)"/>
      <rect x="#{panel_x + 1}" y="#{panel_y + 1}" width="#{panel_w - 2}" height="#{panel_h - 2}" rx="27" fill="none" stroke="#{@edge}" stroke-width="1.5"/>
      <rect x="#{right_x}" y="#{right_y}" width="#{right_w}" height="#{right_h}" rx="24" fill="#{@surface}" stroke="#{@edge}" stroke-width="1.5"/>
      #{right_visual_svg(story, right_x, right_y, right_w, right_h)}
      #{Drawing.crown_svg(50, @height - 54, 42, @obsidian)}
      <rect x="#{panel_x + 30}" y="76" width="10" height="10" rx="2" fill="#{@lime}"/>
      <rect x="#{@width - 78}" y="#{panel_y + 24}" width="32" height="4" fill="#{@tangerine}" transform="rotate(-45 #{@width - 62} #{panel_y + 26})"/>
    </svg>
    """
  end

  defp bar_layout([_, _, _ | _]), do: {26, 94, @right_y + 64}
  defp bar_layout(_arms), do: {32, 118, @right_y + 84}

  defp right_visual_svg(
         %{chart_kind: :bars, arms: arms, pass_bar: pass_bar} = story,
         rx,
         ry,
         rw,
         _rh
       ) do
    bar_x = rx + 28
    bar_w = rw - 56
    {bar_h, step, top} = bar_layout(arms)

    bars_svg =
      arms
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {arm, idx} ->
        y = top + idx * step
        fill_w = max(round(bar_w * arm.pct / 100.0), 0)
        fill = bar_fill(arm.role)
        clip_id = "pbar-#{idx}"

        tip =
          if arm.role == :winner and fill_w > 0 do
            ~s|<circle cx="#{min(bar_x + fill_w, bar_x + bar_w - 6)}" cy="#{y + div(bar_h, 2)}" r="7" fill="#{@lime}" stroke="#{@obsidian}" stroke-width="2.5"/>|
          else
            ""
          end

        """
        <clipPath id="#{clip_id}"><rect x="#{bar_x}" y="#{y}" width="#{bar_w}" height="#{bar_h}" rx="#{div(bar_h, 2)}"/></clipPath>
        <rect x="#{bar_x}" y="#{y}" width="#{bar_w}" height="#{bar_h}" rx="#{div(bar_h, 2)}" fill="#0B130E" stroke="#{@edge}" stroke-width="1"/>
        #{if fill_w > 0, do: ~s|<rect x="#{bar_x}" y="#{y}" width="#{fill_w}" height="#{bar_h}" fill="#{fill}" clip-path="url(##{clip_id})"/>|, else: ""}
        #{tip}
        """
      end)

    cases_svg =
      case Map.get(story, :case_counts) do
        %{better: b, same: s, worse: w} when b + s + w > 0 ->
          total = b + s + w
          cy = ry + 320
          ch = 16
          bw = round(bar_w * b / total)
          sw = round(bar_w * s / total)
          ww = max(bar_w - bw - sw, 0)

          """
          <clipPath id="pcases"><rect x="#{bar_x}" y="#{cy}" width="#{bar_w}" height="#{ch}" rx="8"/></clipPath>
          <g clip-path="url(#pcases)">
            <rect x="#{bar_x}" y="#{cy}" width="#{bw}" height="#{ch}" fill="#{@lime}"/>
            <rect x="#{bar_x + bw}" y="#{cy}" width="#{sw}" height="#{ch}" fill="#364D40"/>
            <rect x="#{bar_x + bw + sw}" y="#{cy}" width="#{ww}" height="#{ch}" fill="#{@tangerine}"/>
          </g>
          """

        _ ->
          ""
      end

    pass_svg =
      if is_number(pass_bar) do
        px = bar_x + round(bar_w * pass_bar / 100.0)

        ~s|<line x1="#{px}" y1="#{top - 16}" x2="#{px}" y2="#{top + length(arms) * step - 46}" stroke="#{@tangerine}" stroke-width="2" stroke-dasharray="6 6"/>|
      else
        ""
      end

    bars_svg <> "\n" <> cases_svg <> "\n" <> pass_svg
  end

  defp right_visual_svg(%{receipt_lines: lines}, rx, ry, rw, _rh) do
    lines
    |> Enum.take(4)
    |> Enum.with_index()
    |> Enum.map_join("\n", fn {_line, idx} ->
      y = ry + 54 + idx * 88

      """
      <rect x="#{rx + 28}" y="#{y}" width="#{rw - 56}" height="70" rx="16" fill="#0D1712" stroke="#{@edge}" stroke-width="1.2"/>
      <circle cx="#{rx + 56}" cy="#{y + 35}" r="11" fill="#{@signal}"/>
      """
    end)
  end

  defp left_layers(story) do
    x = 50
    max_w = 550

    eyebrow = Drawing.fit(story.eyebrow, :label, 16, @muted, max_w - 22)
    title_lines = Drawing.wrap(story.title, :words, 46, @platinum, max_w, 3)
    subtitle = Drawing.fit(story.subtitle, :words, 22, @muted, max_w)
    verdict = Drawing.layer(story.verdict_label, :label, 17, @obsidian)
    delta = Drawing.layer(story.delta_pill, :words, 34, @lime)

    title_y = 114

    title_layers =
      Enum.with_index(title_lines, fn img, idx -> {img, x, title_y + idx * 54} end)

    after_title_y = title_y + length(title_lines) * 54 + 18
    verdict_w = Image.width(verdict) + 28
    verdict_h = 34
    verdict_y = min(after_title_y + 50, 412)

    verdict_pill =
      Drawing.svg!(
        ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{verdict_w}" height="#{verdict_h}"><rect width="#{verdict_w}" height="#{verdict_h}" rx="17" fill="#{@lime}"/></svg>|
      )

    [
      {eyebrow, x + 22, 71}
    ] ++
      title_layers ++
      [
        {subtitle, x, after_title_y},
        {verdict_pill, x, verdict_y},
        {verdict, x + 14, verdict_y + div(verdict_h - Image.height(verdict), 2)},
        {delta, x + verdict_w + 18, verdict_y - 4}
      ]
  end

  defp right_layers(%{chart_kind: :bars, arms: arms} = story) do
    rx = 664
    rw = 452
    {_height, step, top} = bar_layout(arms)

    arm_layers =
      arms
      |> Enum.with_index()
      |> Enum.flat_map(fn {arm, idx} ->
        y = top + idx * step
        val_color = if arm.role == :winner, do: @lime, else: @platinum
        val = Drawing.layer(arm.score_text, :words, 23, val_color)
        lbl = Drawing.fit(arm.label, :words, 20, @platinum, rw - Image.width(val) - 18)

        [
          {lbl, rx, y - 34},
          {val, rx + rw - Image.width(val), y - 36}
        ]
      end)

    case_layers =
      case Map.get(story, :case_counts) do
        %{better: b, same: s, worse: w} when b + s + w > 0 ->
          lbl = Drawing.layer("FINAL CASES", :label, 14, @muted)
          summary = Drawing.layer("#{b} better · #{s} same · #{w} worse", :words, 18, @platinum)
          [{lbl, rx, 356}, {summary, rx + rw - Image.width(summary), 354}]

        _ ->
          []
      end

    {kpi_label, kpi_val} = story.kpi_bottom
    proof_lbl = Drawing.layer(String.upcase(kpi_label), :label, 14, @muted)
    proof_val = Drawing.fit(kpi_val, :words, 22, @platinum, rw - Image.width(proof_lbl) - 24)
    bottom_y = 468

    arm_layers ++
      case_layers ++
      [
        {proof_lbl, rx, bottom_y + 4},
        {proof_val, rx + rw - Image.width(proof_val), bottom_y - 2}
      ]
  end

  defp right_layers(%{receipt_lines: lines}) do
    rx = 664
    rw = 452

    lines
    |> Enum.take(4)
    |> Enum.with_index()
    |> Enum.flat_map(fn {{label, value}, idx} ->
      y = 120 + idx * 88
      l = Drawing.layer(String.upcase(label), :label, 14, @muted)
      v = Drawing.fit(value, :words, 22, @platinum, rw - 68)
      [{l, rx + 54, y + 10}, {v, rx + 54, y + 32}]
    end)
  end

  defp footer_layers(story) do
    brand = Drawing.layer("techtree · regents.sh", :words, 28, @obsidian)
    tag = Drawing.layer(story.receipt_tag, :label, 16, @obsidian)
    y_mid = @height - 42

    [
      {brand, 106, y_mid - div(Image.height(brand), 2) - 2},
      {tag, @width - 50 - Image.width(tag), y_mid - div(Image.height(tag), 2)}
    ]
  end

  defp bar_fill(:winner), do: "url(#winBar)"
  defp bar_fill(:winner_secondary), do: @signal
  defp bar_fill(:reference), do: @powder
  defp bar_fill(_baseline), do: @slate
end
