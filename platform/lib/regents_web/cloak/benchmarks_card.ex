defmodule RegentsWeb.Cloak.BenchmarksCard do
  @moduledoc """
  Vix/Vips SVG→PNG renderer and canonical Markdown / JSON serializer for Cloak
  Benchmarks (`/cloak/benchmarks`, `/cloak/benchmarks/:id`, and
  `/cloak/benchmarks/card/:id.png`).

  Supports two crisp editorial PNG layouts:
  - `:card` (`1200x630`): X / iMessage Open Graph share card.
  - `:poster` (`1200x1360`): Full Pratik-style Machine Showcase Card grouped
    into Task benchmarks, Generation speed, and Head-to-head runs.
  """

  require Logger

  alias Regents.Cloak.Benchmarks
  alias Regents.EtsOwner
  alias RegentsWeb.PublicDocuments
  alias Vix.Vips.Operation

  @card_width 1200
  @card_height 630
  @poster_width 1200
  @poster_height 1360
  @png_cache_table :cloak_benchmarks_png_cache
  @png_cache_ttl_ms 300_000
  @max_png_cache_entries 128
  @xml_illegal_control_regex ~r/[\x{0000}-\x{001F}\x{007F}-\x{009F}\x{FFFE}\x{FFFF}]+/u

  @canvas_bg "#F5F4F0"
  @card_bg "#FFFFFF"
  @ink "#111318"
  @muted "#5B6270"
  @subtle "#8790A0"
  @hairline "#E5E7EB"
  @surface_soft "#F8F9FB"
  @violet "#6D28D9"
  @violet_soft "#F3EEFF"
  @emerald "#047857"
  @emerald_soft "#ECFDF5"
  @amber "#B45309"
  @amber_soft "#FFFBEB"

  @doc "Renders a 1200x630 X/iMessage PNG share card or 1200x1360 poster for a machine profile."
  @spec render_png(map(), :card | :poster) :: binary()
  def render_png(profile, :poster) do
    profile
    |> poster_svg()
    |> svg_to_png()
  end

  def render_png(profile, _card) do
    profile
    |> social_card_svg()
    |> svg_to_png()
  end

  @doc "Safely renders a PNG share card without raising on unexpected libvips failures."
  @spec render_png_safe(map(), :card | :poster) :: {:ok, binary()} | {:error, term()}
  def render_png_safe(profile, format) do
    svg = if format == :poster, do: poster_svg(profile), else: social_card_svg(profile)

    with {:ok, {image, _flags}} <- Operation.svgload_buffer(svg),
         {:ok, png} <- Operation.pngsave_buffer(image, compression: 9, effort: 7) do
      {:ok, png}
    else
      {:error, reason} ->
        Logger.warning("Cloak benchmark PNG render failed: #{inspect(reason)}")
        {:error, reason}
    end
  rescue
    err ->
      Logger.warning("Cloak benchmark PNG render raised: #{Exception.message(err)}")
      {:error, err}
  end

  @doc "Looks up a rendered PNG card in the bounded ETS cache using a content-addressed profile fingerprint."
  @spec fetch_cached_png(map(), :card | :poster) :: {:ok, binary()} | :miss
  def fetch_cached_png(profile, format) do
    case :ets.whereis(@png_cache_table) do
      :undefined ->
        :miss

      tid ->
        key = png_cache_key(profile, format)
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

  @doc "Stores a rendered PNG card in the bounded ETS cache."
  @spec put_cached_png(map(), :card | :poster, binary()) :: :ok
  def put_cached_png(profile, format, png) when is_binary(png) do
    if Process.whereis(EtsOwner) do
      tid =
        EtsOwner.ensure_table(@png_cache_table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true
        ])

      now = System.monotonic_time(:millisecond)
      prune_png_cache(tid, now)
      :ets.insert(tid, {png_cache_key(profile, format), png, now + @png_cache_ttl_ms})
    end

    :ok
  end

  @doc "Clears the bounded PNG render cache (for test isolation)."
  @spec clear_png_cache() :: :ok
  def clear_png_cache do
    case :ets.whereis(@png_cache_table) do
      :undefined ->
        :ok

      tid ->
        :ets.delete_all_objects(tid)
        :ok
    end
  end

  @doc "Canonical Markdown twin for `/cloak/benchmarks.md` (accepts optional pre-fetched submissions pool)."
  @spec index_markdown([map()] | nil) :: String.t()
  def index_markdown(submissions \\ nil) do
    pool = submissions || Benchmarks.list_all_submissions()
    board = Benchmarks.aggregate_leaderboard(pool, %{})
    featured = Benchmarks.featured_machines(pool)
    index_markdown(board, featured)
  end

  @doc "Canonical Markdown twin built from pre-aggregated leaderboard and featured machines."
  @spec index_markdown(map(), [map()]) :: String.t()
  def index_markdown(board, featured) when is_map(board) and is_list(featured) do
    canonical = PublicDocuments.url("/cloak/benchmarks")

    rows_md =
      Enum.map_join(board.rows, "\n", fn row ->
        "| #{row.chip} (#{row.ram_gib} GB · #{row.os}) | #{row.model_display_name} | #{row.suite_used_for} | #{row.setup_label} | #{row.median_display} | #{row.iqr_display} | #{row.median_peak_ram_gb} GB | #{tier_label(row.evidence_tier)} |"
      end)

    machines_md =
      Enum.map_join(featured, "\n", fn m ->
        "- **#{m.headline_banner}** (#{m.subtitle}) — [Showcase](#{PublicDocuments.url(m.machine_permalink)}) · [Share Card PNG](#{PublicDocuments.url(m.card_png_url)}) · [Poster PNG](#{PublicDocuments.url(m.poster_png_url)})"
      end)

    suites_md =
      Enum.map_join(Benchmarks.suites(), "\n", fn s ->
        "- **`#{s.id}`** (`#{s.category}`, `v#{s.version}`, SHA-256 `#{s.digest_sha256}`): #{s.summary}"
      end)

    """
    ---
    title: "Cloak · Benchmarks"
    description: "Hardware-matched local AI benchmarks for Mac, Windows, and Linux with Ed25519-signed Cloak receipts, IQR medians, and shareable machine cards."
    canonical: "#{canonical}"
    schema: "#{Benchmarks.schema_version()}"
    ---

    # Cloak Benchmarks

    Find what local models run fastest and cleanest on your exact hardware — backed by offline-first deterministic suites, optional Ed25519-signed Cloak client receipts, and Tukey IQR outlier quarantine.

    - **Live API:** `GET #{PublicDocuments.url("/api/v1/cloak/benchmarks")}`
    - **Submit signed receipt:** `POST #{PublicDocuments.url("/api/v1/cloak/benchmarks")}` (`cloak-bench/1`)
    - **Trust model:** [Trust Boundaries & Evidence Taxonomy](#{PublicDocuments.url("/docs/trust-boundaries")})

    ## Pinned V1 Benchmark Suites

    #{suites_md}

    ## Hardware Leaderboard (Default Verified & Reference Medians)

    > Self-reported unsigned imports are excluded from default medians and shown only when explicitly toggled.

    | Hardware | Model | Task | Runtime & Setup | Median | p25–p75 IQR | Peak RAM | Trust Tier |
    | --- | --- | --- | --- | --- | --- | --- | --- |
    #{rows_md}

    ## Machine Showcase Cards

    #{machines_md}

    ## Run & Submit From Your Machine

    1. Open **Cloak → Local → Models → Benchmarks** (100% offline by default).
    2. Or run from Terminal with the Cloak CLI:

    ```bash
    cloak bench run --suite speed-mem-v1 --model <model-id> --out bench.json
    cloak bench run --suite tool-call-v1 --model <model-id> --out tool-bench.json
    cloak bench list
    cloak bench inspect bench.json
    cloak bench verify bench.json
    cloak bench submit bench.json --yes
    ```

    ## Honest Trust Boundaries

    A **Cloak Signed** receipt proves the canonical JSON payload matches its SHA-256 digest and was signed by a local Ed25519 key with a pinned suite digest and non-zero wall duration. It does **not** prevent a user from modifying their own OS or hardware clock. Groups automatically promote to **Community Corroborated** once `>= 3` distinct signing keys report the same hardware, model, runtime, and suite, with Tukey IQR fences (`[Q1 - 1.5*IQR, Q3 + 1.5*IQR]`) quarantining extreme outliers. See [#{PublicDocuments.url("/docs/trust-boundaries")}](#{PublicDocuments.url("/docs/trust-boundaries")}).
    """
    |> String.trim()
  end

  @doc "Canonical Markdown twin for a single machine showcase `/cloak/benchmarks/:id.md`."
  @spec machine_markdown(map()) :: String.t()
  def machine_markdown(profile) do
    canonical = PublicDocuments.url(profile.permalink)

    task_lines =
      Enum.map_join(profile.task_benchmarks, "\n", fn row ->
        "| #{row.model_display_name} | #{row.suite_used_for} | #{row.setup_label || row.engine} | #{row.headline_value} | #{row.peak_ram_gb} GB | #{tier_label(row.evidence_tier)} |"
      end)

    gen_lines =
      Enum.map_join(profile.generation_speed, "\n", fn row ->
        ttft = if row.ttft_ms, do: "#{row.ttft_ms} ms", else: "—"

        "| #{row.model_display_name} | #{row.setup_label || row.engine} | #{row.headline_value} | #{ttft} | #{row.peak_ram_gb} GB | #{tier_label(row.evidence_tier)} |"
      end)

    """
    ---
    title: "Cloak Benchmarks · #{profile.machine_title}"
    description: "#{profile.headline_banner} — #{profile.subtitle}."
    canonical: "#{canonical}"
    machine_slug: "#{profile.machine_slug}"
    evidence_tier: "#{profile.evidence_tier}"
    ---

    # #{profile.headline_banner}

    **#{profile.subtitle}** · Trust tier: **#{tier_label(profile.evidence_tier)}**

    - **1200×630 Share Card PNG:** #{PublicDocuments.url(profile.card_png_url)}
    - **Full Poster PNG:** #{PublicDocuments.url(profile.poster_png_url)}
    - **Trust Model:** #{PublicDocuments.url("/docs/trust-boundaries")}

    ## Task Benchmarks

    | Model | Used For | Setup | Score | Peak RAM | Tier |
    | --- | --- | --- | --- | --- | --- |
    #{if(task_lines == "", do: "| — | No task runs recorded yet | — | — | — | — |", else: task_lines)}

    ## Generation Speed

    | Model | Setup | Speed | TTFT | Peak RAM | Tier |
    | --- | --- | --- | --- | --- | --- |
    #{if(gen_lines == "", do: "| — | No speed runs recorded yet | — | — | — | — |", else: gen_lines)}
    """
    |> String.trim()
  end

  @doc "Pretty-printed exportable JSON receipt bundle for a machine profile."
  @spec export_json(map()) :: String.t()
  def export_json(profile) do
    sel = Benchmarks.hydrate_submission(profile.selected_submission)

    payload = %{
      "schema" => Benchmarks.schema_version(),
      "machine_slug" => profile.machine_slug,
      "machine_title" => profile.machine_title,
      "evidence_tier" => sel.evidence_tier,
      "payload_sha256" => sel.payload_sha256,
      "signer_key_id" => sel.signer_key_id,
      "signature" =>
        if(sel.signature_b64,
          do: %{
            "algorithm" => "ed25519",
            "public_key_b64" => sel.public_key_b64,
            "signature_b64" => sel.signature_b64
          }
        ),
      "payload_canonical_json" => sel.payload_canonical_json
    }

    Jason.encode!(payload, pretty: true)
  end

  @doc "Human-readable badge label for an evidence tier string."
  @spec tier_label(String.t()) :: String.t()
  def tier_label("community_corroborated"), do: "Community Corroborated"
  def tier_label("cloak_signed"), do: "Cloak Signed"
  def tier_label("curated_reference"), do: "Curated Reference"
  def tier_label("self_reported"), do: "Self Reported"
  def tier_label(other), do: to_string(other)

  # --- SVG Rendering ---

  defp svg_to_png(svg) do
    {image, _flags} = Operation.svgload_buffer!(svg)
    Operation.pngsave_buffer!(image, compression: 9, effort: 7)
  end

  defp social_card_svg(profile) do
    {badge_bg, badge_fg} = tier_colors(profile.evidence_tier)
    badge_text = esc(String.upcase(tier_label(profile.evidence_tier)))
    banner = esc(truncate(profile.headline_banner, 42))
    subtitle = esc(truncate(profile.subtitle, 76))
    rows = Enum.take(profile.generation_speed ++ profile.task_benchmarks, 4)

    rows_svg =
      rows
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {row, idx} ->
        y = 266 + idx * 72
        model = esc(truncate(row.model_display_name, 26))
        setup = esc(truncate(row.setup_label || row.engine, 36))
        task = esc(truncate(row.suite_used_for, 18))
        val = esc(row.headline_value)
        ram = esc("#{row.peak_ram_gb} GB")

        """
        <rect x="64" y="#{y}" width="1072" height="58" rx="10" fill="#{@surface_soft}" stroke="#{@hairline}" stroke-width="1"/>
        <text x="86" y="#{y + 27}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="19" font-weight="700" fill="#{@ink}">#{model}</text>
        <text x="86" y="#{y + 47}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="14" fill="#{@muted}">#{setup}</text>
        <text x="640" y="#{y + 35}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="15" fill="#{@muted}">#{task}</text>
        <text x="880" y="#{y + 35}" font-family="DejaVu Sans Mono, monospace" font-size="16" fill="#{@muted}">#{ram}</text>
        <text x="1114" y="#{y + 36}" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="21" font-weight="700" fill="#{@violet}">#{val}</text>
        """
      end)

    receipt_short = esc(String.slice(profile.selected_submission.payload_sha256 || "", 0, 14))

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@card_width}" height="#{@card_height}" viewBox="0 0 #{@card_width} #{@card_height}">
      <rect width="#{@card_width}" height="#{@card_height}" fill="#{@canvas_bg}"/>
      <rect x="28" y="24" width="1144" height="582" rx="18" fill="#{@card_bg}" stroke="#{@hairline}" stroke-width="1.5"/>
      <rect x="28" y="24" width="1144" height="6" rx="3" fill="#{@violet}"/>
      <rect x="64" y="58" width="218" height="30" rx="15" fill="#{@violet_soft}"/>
      <text x="80" y="78" font-family="DejaVu Sans Mono, monospace" font-size="13" font-weight="700" fill="#{@violet}">CLOAK BENCHMARKS</text>
      <rect x="910" y="58" width="226" height="30" rx="15" fill="#{badge_bg}"/>
      <text x="1023" y="78" text-anchor="middle" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{badge_fg}">#{badge_text}</text>
      <text x="64" y="152" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="44" font-weight="700" fill="#{@ink}">#{banner}</text>
      <text x="64" y="190" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="20" fill="#{@muted}">#{subtitle}</text>
      <line x1="64" y1="216" x2="1136" y2="216" stroke="#{@hairline}" stroke-width="1"/>
      <text x="86" y="246" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{@subtle}">MODEL &amp; RUNTIME</text>
      <text x="640" y="246" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{@subtle}">WORKLOAD</text>
      <text x="880" y="246" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{@subtle}">PEAK RAM</text>
      <text x="1114" y="246" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{@subtle}">RESULT</text>
      #{rows_svg}
      <line x1="64" y1="564" x2="1136" y2="564" stroke="#{@hairline}" stroke-width="1"/>
      <text x="64" y="590" font-family="DejaVu Sans Mono, monospace" font-size="14" font-weight="700" fill="#{@ink}">regents.sh/cloak/benchmarks</text>
      <text x="1136" y="590" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="13" fill="#{@subtle}">cloak-bench/1 · sha256:#{receipt_short}</text>
    </svg>
    """
  end

  defp poster_svg(profile) do
    {badge_bg, badge_fg} = tier_colors(profile.evidence_tier)
    badge_text = esc(String.upcase(tier_label(profile.evidence_tier)))
    banner = esc(truncate(profile.headline_banner, 42))
    subtitle = esc(truncate(profile.subtitle, 78))

    task_rows = Enum.take(profile.task_benchmarks, 4)
    gen_rows = Enum.take(profile.generation_speed, 4)
    h2h_rows = Enum.take(profile.head_to_head, 2)

    {task_svg, next_y} = render_poster_section("TASK BENCHMARKS", task_rows, 248)
    {gen_svg, h2h_y} = render_poster_section("GENERATION SPEED", gen_rows, next_y + 24)
    h2h_svg = render_poster_h2h(h2h_rows, h2h_y + 24)

    receipt_short = esc(String.slice(profile.selected_submission.payload_sha256 || "", 0, 18))

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{@poster_width}" height="#{@poster_height}" viewBox="0 0 #{@poster_width} #{@poster_height}">
      <rect width="#{@poster_width}" height="#{@poster_height}" fill="#{@canvas_bg}"/>
      <rect x="32" y="28" width="1136" height="1304" rx="20" fill="#{@card_bg}" stroke="#{@hairline}" stroke-width="1.5"/>
      <rect x="32" y="28" width="1136" height="8" rx="4" fill="#{@violet}"/>
      <rect x="68" y="66" width="222" height="32" rx="16" fill="#{@violet_soft}"/>
      <text x="86" y="87" font-family="DejaVu Sans Mono, monospace" font-size="13" font-weight="700" fill="#{@violet}">CLOAK BENCHMARKS</text>
      <rect x="896" y="66" width="236" height="32" rx="16" fill="#{badge_bg}"/>
      <text x="1014" y="87" text-anchor="middle" font-family="DejaVu Sans Mono, monospace" font-size="12" font-weight="700" fill="#{badge_fg}">#{badge_text}</text>
      <text x="68" y="162" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="46" font-weight="700" fill="#{@ink}">#{banner}</text>
      <text x="68" y="202" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="21" fill="#{@muted}">#{subtitle}</text>
      <line x1="68" y1="226" x2="1132" y2="226" stroke="#{@hairline}" stroke-width="1"/>
      #{task_svg}
      #{gen_svg}
      #{h2h_svg}
      <line x1="68" y1="1264" x2="1132" y2="1264" stroke="#{@hairline}" stroke-width="1"/>
      <text x="68" y="1298" font-family="DejaVu Sans Mono, monospace" font-size="15" font-weight="700" fill="#{@ink}">regents.sh/cloak/benchmarks/#{esc(profile.machine_slug)}</text>
      <text x="1132" y="1298" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="13" fill="#{@subtle}">cloak-bench/1 · sha256:#{receipt_short}</text>
    </svg>
    """
  end

  defp render_poster_section(heading, [], start_y) do
    svg = """
    <text x="68" y="#{start_y}" font-family="DejaVu Sans Mono, monospace" font-size="14" font-weight="700" fill="#{@violet}">#{esc(heading)}</text>
    <rect x="68" y="#{start_y + 16}" width="1064" height="58" rx="10" fill="#{@surface_soft}" stroke="#{@hairline}" stroke-width="1"/>
    <text x="90" y="#{start_y + 50}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="16" fill="#{@muted}">No runs recorded in this category yet. Run `cloak bench run` locally to populate.</text>
    """

    {svg, start_y + 92}
  end

  defp render_poster_section(heading, rows, start_y) do
    header_svg = """
    <text x="68" y="#{start_y}" font-family="DejaVu Sans Mono, monospace" font-size="14" font-weight="700" fill="#{@violet}">#{esc(heading)}</text>
    <text x="90" y="#{start_y + 28}" font-family="DejaVu Sans Mono, monospace" font-size="12" fill="#{@subtle}">MODEL &amp; SETUP</text>
    <text x="660" y="#{start_y + 28}" font-family="DejaVu Sans Mono, monospace" font-size="12" fill="#{@subtle}">WORKLOAD</text>
    <text x="860" y="#{start_y + 28}" font-family="DejaVu Sans Mono, monospace" font-size="12" fill="#{@subtle}">PEAK RAM</text>
    <text x="1110" y="#{start_y + 28}" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="12" fill="#{@subtle}">SCORE</text>
    """

    rows_svg =
      rows
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {row, idx} ->
        y = start_y + 42 + idx * 78
        model = esc(truncate(row.model_display_name, 28))
        setup = esc(truncate(row.setup_label || row.engine, 40))
        task = esc(truncate(row.suite_used_for, 18))
        ram = esc("#{row.peak_ram_gb} GB")
        val = esc(row.headline_value)

        """
        <rect x="68" y="#{y}" width="1064" height="64" rx="10" fill="#{@surface_soft}" stroke="#{@hairline}" stroke-width="1"/>
        <text x="90" y="#{y + 29}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="19" font-weight="700" fill="#{@ink}">#{model}</text>
        <text x="90" y="#{y + 51}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="14" fill="#{@muted}">#{setup}</text>
        <text x="660" y="#{y + 38}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="15" fill="#{@muted}">#{task}</text>
        <text x="860" y="#{y + 38}" font-family="DejaVu Sans Mono, monospace" font-size="16" fill="#{@muted}">#{ram}</text>
        <text x="1110" y="#{y + 39}" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="22" font-weight="700" fill="#{@ink}">#{val}</text>
        """
      end)

    end_y = start_y + 42 + length(rows) * 78
    {header_svg <> "\n" <> rows_svg, end_y}
  end

  defp render_poster_h2h([], _start_y), do: ""

  defp render_poster_h2h(h2h_rows, start_y) when start_y < 1140 do
    header =
      ~s(<text x="68" y="#{start_y}" font-family="DejaVu Sans Mono, monospace" font-size="14" font-weight="700" fill="#{@emerald}">HEAD-TO-HEAD RUNS</text>)

    items =
      h2h_rows
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {item, idx} ->
        y = start_y + 20 + idx * 72
        title = esc(truncate("#{item.model_display_name} · #{item.suite_used_for}", 42))

        detail =
          esc(
            truncate(
              "#{item.winner_setup} (#{item.winner_value}) vs #{item.baseline_setup} (#{item.baseline_value})",
              72
            )
          )

        delta = esc(item.delta_label)

        """
        <rect x="68" y="#{y}" width="1064" height="60" rx="10" fill="#{@emerald_soft}" stroke="#{@hairline}" stroke-width="1"/>
        <text x="90" y="#{y + 26}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="17" font-weight="700" fill="#{@ink}">#{title}</text>
        <text x="90" y="#{y + 47}" font-family="DejaVu Sans, Helvetica, Arial, sans-serif" font-size="13" fill="#{@muted}">#{detail}</text>
        <text x="1110" y="#{y + 37}" text-anchor="end" font-family="DejaVu Sans Mono, monospace" font-size="20" font-weight="700" fill="#{@emerald}">#{delta}</text>
        """
      end)

    header <> "\n" <> items
  end

  defp render_poster_h2h(_h2h_rows, _start_y), do: ""

  defp tier_colors("community_corroborated"), do: {@emerald_soft, @emerald}
  defp tier_colors("cloak_signed"), do: {@violet_soft, @violet}
  defp tier_colors("curated_reference"), do: {@surface_soft, @muted}
  defp tier_colors(_other), do: {@amber_soft, @amber}

  @doc "Escapes text for safe XML 1.0 SVG PCDATA, stripping illegal XML control characters."
  @spec escape_xml(term()) :: String.t()
  def escape_xml(text) do
    text
    |> to_string()
    |> String.replace(@xml_illegal_control_regex, "")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end

  defp esc(text), do: escape_xml(text)

  defp png_cache_key(profile, format) do
    row_hashes =
      (profile.generation_speed ++ profile.task_benchmarks)
      |> Enum.take(12)
      |> Enum.map(& &1.payload_sha256)

    digest =
      :erlang.term_to_binary({
        format,
        profile.machine_slug,
        profile.headline_banner,
        profile.subtitle,
        profile.evidence_tier,
        profile.selected_submission.payload_sha256,
        row_hashes
      })
      |> Benchmarks.sha256_hex()

    {format, digest}
  end

  defp prune_png_cache(tid, now) do
    if :ets.info(tid, :size) >= @max_png_cache_entries do
      entries = :ets.tab2list(tid)
      delete_expired_png_entries(tid, entries, now)
      evict_overflow_png_entries(tid, entries)
    end
  end

  defp delete_expired_png_entries(tid, entries, now) do
    Enum.each(entries, fn
      {k, _png, exp} when exp <= now -> :ets.delete(tid, k)
      _ -> :ok
    end)
  end

  defp evict_overflow_png_entries(tid, entries) do
    if :ets.info(tid, :size) >= @max_png_cache_entries do
      entries
      |> Enum.sort_by(&elem(&1, 2))
      |> Enum.take(div(@max_png_cache_entries, 4) + 1)
      |> Enum.each(fn {k, _png, _exp} -> :ets.delete(tid, k) end)
    end
  end

  defp truncate(text, max_len) do
    clean = text |> to_string() |> String.trim()

    if String.length(clean) <= max_len do
      clean
    else
      String.slice(clean, 0, max_len - 1) <> "…"
    end
  end
end
