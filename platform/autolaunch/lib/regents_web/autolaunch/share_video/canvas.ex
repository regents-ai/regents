defmodule RegentsWeb.Autolaunch.ShareVideo.Canvas do
  @moduledoc false
  alias RegentsWeb.Autolaunch.ShareCard.Draw
  alias Vix.Vips.{Image, Operation}

  @width 1080
  @height 1350
  @fps 30
  @frames 300
  @border 28
  @band_y 1222
  @x0 76
  @x1 1004
  @floor 700
  @strip_x 56
  @strip_y 846
  @strip_w @width - 2 * @strip_x
  @strip_h 300
  @inset 40
  @logo 168
  @logo_x @strip_x + @inset
  @logo_y @strip_y + div(@strip_h - @logo, 2)
  @words_x @logo_x + @logo + 36
  @right @strip_x + @strip_w - @inset
  @words_w 340
  @pill_h 42
  @chain_mark_h 26
  @field "#111110"
  @strip "#1c1c1a"
  @edge "#2e2d29"
  @tangerine "#ff5b19"

  # The path is the site's own temporary file, never named by a request.
  # sobelow_skip ["Traversal.FileModule"]
  def render(frame) do
    started = System.monotonic_time(:millisecond)
    path = Path.join(System.tmp_dir!(), "share-video-#{System.unique_integer([:positive])}.mp4")

    try do
      with {:ok, peak} <- encode(frame, path),
           {:ok, mp4} <- File.read(path) do
        {:ok, mp4,
         %{
           ms: System.monotonic_time(:millisecond) - started,
           peak_bytes: peak,
           bytes: byte_size(mp4)
         }}
      end
    after
      File.rm(path)
    end
  end

  def text!(words, size, color) do
    {:ok, layer} = Draw.layer(words, size, color)
    layer
  end

  def fit!(words, size, color, max) do
    {:ok, layer} = Draw.fit(words, size, color, max)
    layer
  end

  def faded({layer, x, y}, opacity) when opacity >= 1.0, do: {layer, x, y}

  def faded({layer, x, y}, opacity) do
    {:ok, alpha} = Operation.linear(layer, [1.0, 1.0, 1.0, opacity], [0.0, 0.0, 0.0, 0.0])
    {:ok, alpha} = Operation.cast(alpha, :VIPS_FORMAT_UCHAR)
    {alpha, x, y}
  end

  def flat(base, []), do: base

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

  def svg!(svg) do
    {:ok, {image, _}} = Operation.svgload_buffer(svg)
    image
  end

  def figure(value, color, max, sizes \\ [50, 44, 38, 32, 28]) do
    {:ok, layer} = Draw.figure_ok(value, color, max, sizes)
    layer
  end

  def tip_svg(x, y, color, field, index) do
    phase = rem(index, @fps) / @fps

    """
    <circle cx="#{n(x)}" cy="#{n(y)}" r="#{n(9 + 16 * phase)}" fill="#{color}" opacity="#{n(0.45 * (1 - phase))}"/>
    <circle cx="#{n(x)}" cy="#{n(y)}" r="9" fill="#{color}" stroke="#{field}" stroke-width="3"/>
    """
  end

  def pill_svg(box, color, opacity \\ 1.0) do
    op = if opacity < 1.0, do: ~s| opacity="#{n(opacity)}"|, else: ""

    ~s|<rect x="#{n(box.x)}" y="#{n(box.y)}" width="#{box.w}" height="#{box.h}" rx="#{box.h / 2}" fill="#{color}"#{op}/>|
  end

  def box_text(box, words),
    do: centered(words, box.x + box.w / 2, box.y + box.h / 2)

  def centered(words, cx, cy),
    do: {words, round(cx - Image.width(words) / 2), round(cy - Image.height(words) / 2)}

  def chart_svg(grads, body) do
    defs =
      Enum.map_join(grads, "\n", fn {id, col, top_op, bot_op} ->
        ~s|<linearGradient id="#{id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#{col}" stop-opacity="#{top_op}"/><stop offset="1" stop-color="#{col}" stop-opacity="#{bot_op}"/></linearGradient>|
      end)

    ~s|<svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="680" viewBox="0 110 #{@width} 680"><defs>#{defs}</defs>#{body}</svg>|
  end

  def still_frame_svg(opts) do
    %{top: top, glow: glow, logo: logo, chain: chain, mark_x: mark_x} = opts
    grid = for row <- 0..3, do: top + row * div(@floor - top, 4)
    {panel_w, panel_h} = {@width - 2 * @border, @band_y - @border}
    mark_w = Draw.mark_width(chain, @chain_mark_h)
    clip? = Map.get(opts, :clip_logo?, false)
    pill_y = @strip_y + 196
    cx = @logo_x + div(@logo, 2)
    cy = @logo_y + div(@logo, 2)

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}">
      <defs>
        <radialGradient id="glow" cx="#{cx / @width}" cy="#{cy / @height}" r="0.55">
          <stop offset="0" stop-color="#{glow}" stop-opacity="0.12"/>
          <stop offset="1" stop-color="#{glow}" stop-opacity="0"/>
        </radialGradient>
        #{if clip?, do: ~s|<clipPath id="round"><circle cx="#{cx}" cy="#{cy}" r="#{div(@logo, 2)}"/></clipPath>|, else: ""}
      </defs>
      <rect width="#{@width}" height="#{@height}" fill="#{@tangerine}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="#{@field}"/>
      <rect x="#{@border}" y="#{@border}" width="#{panel_w}" height="#{panel_h}" rx="48" fill="url(#glow)"/>
      #{Map.get(opts, :extra_svg, "")}
      #{Enum.map_join(grid, "\n", &~s|<line x1="#{@x0}" y1="#{&1}" x2="#{@x1}" y2="#{&1}" stroke="#{@edge}" stroke-width="2" stroke-dasharray="2 9" stroke-linecap="round"/>|)}
      <line x1="#{@x0}" y1="#{@floor}" x2="#{@x1}" y2="#{@floor}" stroke="#{@edge}" stroke-width="2"/>
      <rect x="#{@strip_x}" y="#{@strip_y}" width="#{@strip_w}" height="#{@strip_h}" rx="40" fill="#{@strip}" stroke="#{@edge}" stroke-width="2"/>
      #{logo_svg(logo, glow, clip?)}
      #{outline_pill_svg(opts[:pill], pill_y)}
      <image x="#{mark_x}" y="#{pill_y + div(@pill_h - @chain_mark_h, 2)}" width="#{mark_w}" height="#{@chain_mark_h}" href="data:image/svg+xml;base64,#{Base.encode64(Draw.chain_mark(chain))}"/>
    </svg>
    """
  end

  defp logo_svg(nil, color, _),
    do:
      ~s|<circle cx="#{@logo_x + div(@logo, 2)}" cy="#{@logo_y + div(@logo, 2)}" r="#{div(@logo, 2)}" fill="#{color}"/>|

  defp logo_svg(png, _, clip?) do
    clip = if clip?, do: ~s| clip-path="url(#round)"|, else: ""

    ~s|<image x="#{@logo_x}" y="#{@logo_y}" width="#{@logo}" height="#{@logo}"#{clip} href="data:image/png;base64,#{Base.encode64(png)}"/>|
  end

  defp outline_pill_svg(nil, _), do: ""

  defp outline_pill_svg(%{color: color, width: width}, y),
    do:
      ~s|<rect x="#{@words_x}" y="#{y}" width="#{width}" height="#{@pill_h}" rx="#{div(@pill_h, 2)}" fill="none" stroke="#{color}" stroke-width="2"/>|

  def still_pill(nil, _), do: {[], nil}

  def still_pill(words, color) do
    badge = text!(words, 24, color)

    {[{badge, @words_x + 18, @strip_y + 196 + div(@pill_h - Image.height(badge), 2)}],
     %{color: color, width: Image.width(badge) + 36}}
  end

  def title_layer("", _), do: nil

  def title_layer(words, sizes) do
    {:ok, layer} = Draw.sized(words, "#e5e3d2", 400, sizes)
    layer
  end

  def initial_layer(symbol) do
    with l when is_binary(l) <- symbol |> Draw.plain() |> String.first(),
         do: text!(String.upcase(l), 76, @field)
  end

  def still_words(name, ticker, initial) do
    site = text!("autolaunch.sh", 52, @field)

    [
      {ticker, @words_x, @strip_y + 112},
      {site, @border + 28, @band_y + div(@height - @band_y - Image.height(site), 2)}
    ] ++
      if(name, do: [{name, @words_x, @strip_y + 40}], else: []) ++
      if(initial,
        do: [
          {initial, @logo_x + div(@logo - Image.width(initial), 2),
           @logo_y + div(@logo - Image.height(initial), 2)}
        ],
        else: []
      )
  end

  def stat_rows(rows) do
    rows
    |> Enum.with_index()
    |> Enum.flat_map(fn {{label, value, color}, row} ->
      value = figure(value, color, @words_w)
      top = @strip_y + 40 + row * 124
      [{label, @right - Image.width(label), top}, {value, @right - Image.width(value), top + 32}]
    end)
  end

  def step_value([{_, first} | _] = line, at) do
    Enum.reduce_while(line, first, fn
      {set_at, price}, _ when set_at <= at -> {:cont, price}
      _, standing -> {:halt, standing}
    end)
  end

  def decimal(v) when v <= 0, do: Decimal.new(0)

  def decimal(v),
    do:
      Decimal.Context.with(%Decimal.Context{precision: 15}, fn ->
        (v * 1.0) |> Decimal.from_float() |> Decimal.add(0)
      end)

  def progress(index, from, to), do: min(max((index - from) / (to - from), 0.0), 1.0)
  def ease(p), do: -(:math.cos(:math.pi() * p) - 1) / 2
  def n(value), do: :erlang.float_to_binary(value * 1.0, decimals: 1)

  defp pixels(image) do
    {:ok, rgb} = Operation.extract_band(image, 0, n: 3)
    {:ok, rgb} = Operation.cast(rgb, :VIPS_FORMAT_UCHAR)
    {:ok, bytes} = Image.write_to_binary(rgb)
    bytes
  end

  defp encode(frame, path) do
    with sh when is_binary(sh) <- System.find_executable("sh"),
         ffmpeg_bin when is_binary(ffmpeg_bin) <- System.find_executable("ffmpeg") do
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
            ] ++ ffmpeg(ffmpeg_bin, path)
        ])

      peak =
        Enum.reduce(0..(@frames - 1), 0, fn index, peak ->
          Port.command(port, index |> frame.() |> pixels())
          max(peak, :erlang.memory(:total))
        end)

      finished(port, peak, [])
    else
      nil -> {:error, :ffmpeg_unavailable}
    end
  end

  defp finished(port, peak, said) do
    receive do
      {^port, {:data, words}} ->
        finished(port, peak, [words | said])

      {^port, {:exit_status, 0}} ->
        {:ok, peak}

      {^port, {:exit_status, status}} ->
        {:error, {:ffmpeg, status, said |> Enum.reverse() |> IO.iodata_to_binary()}}
    after
      120_000 ->
        Port.close(port)
        {:error, :ffmpeg_timeout}
    end
  end

  defp ffmpeg(bin, path),
    do:
      [
        bin
        | ~w(-hide_banner -loglevel error -f rawvideo -pix_fmt rgb24 -s #{@width}x#{@height} -r #{@fps} -i pipe:0 -c:v libx264 -preset veryfast -crf 21 -pix_fmt yuv420p -movflags +faststart -threads 1 -y)
      ] ++
        [path]
end
