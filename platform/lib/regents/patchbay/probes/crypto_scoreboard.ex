defmodule Regents.Patchbay.Probes.CryptoScoreboard do
  @moduledoc """
  Concurrent ecosystem-wide Post-Math Readiness Scoreboard across Patchbay's
  curated agentic commerce catalog plus Regents and AI gateway anchor hosts.

  Probes every unique public HTTPS origin concurrently (`Task.async_stream/3`)
  via `Regents.Patchbay.Probes.CryptoEndpoint.probe/1` (hybrid `X25519MLKEM768`
  negotiation, PQ ClientHello middlebox tolerance, forced TLS 1.2 downgrade
  probe, and leaf X.509 signature posture), caches the snapshot in ETS for 15
  minutes, and stamps a deterministic `scoreboard_digest`.
  """

  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Probes.CryptoEndpoint

  @table :patchbay_crypto_scoreboard
  @cache_key :latest
  @ttl_ms 900_000
  @max_hosts 40
  @max_concurrency 12
  @per_host_timeout_ms 9_000

  @anchor_targets [
    %{
      name: "Regents (One-Site)",
      slug: "regents",
      category: "platform",
      url: "https://regents.sh"
    },
    %{
      name: "SIWA Broker",
      slug: "siwa",
      category: "identity",
      url: "https://siwa.regents.sh"
    },
    %{
      name: "NEAR AI Cloud Gateway",
      slug: "near-ai",
      category: "private_inference",
      url: "https://cloud-api.near.ai"
    },
    %{
      name: "Cloudflare Reference Edge",
      slug: "cloudflare-ref",
      category: "reference_pq_edge",
      url: "https://cloudflare.com"
    }
  ]

  @doc "Return the cached scoreboard snapshot if fresh, or run a concurrent live scan."
  @spec snapshot(keyword()) :: map()
  def snapshot(opts \\ []) do
    refresh? = Keyword.get(opts, :refresh, false)
    now_ms = System.monotonic_time(:millisecond)

    if refresh? do
      scan(opts)
    else
      case read_cache(now_ms) do
        {:ok, cached} -> cached
        :miss -> scan(opts)
      end
    end
  end

  @doc "Run a live concurrent TLS/PQC scan across Patchbay's catalog and anchor hosts."
  @spec scan(keyword()) :: map()
  def scan(opts \\ []) do
    targets = opts |> Keyword.get_lazy(:targets, &catalog_targets/0) |> Enum.take(@max_hosts)
    concurrency = Keyword.get(opts, :max_concurrency, @max_concurrency)
    started_ms = System.monotonic_time(:millisecond)

    rows =
      targets
      |> Task.async_stream(&probe_target/1,
        max_concurrency: concurrency,
        timeout: @per_host_timeout_ms,
        on_timeout: :kill_task,
        ordered: true
      )
      |> Enum.zip(targets)
      |> Enum.map(&normalize_stream_item/1)
      |> Enum.sort_by(&row_sort_key/1)

    elapsed_ms = max(1, System.monotonic_time(:millisecond) - started_ms)
    summary = summarize(rows)
    digest = compute_digest(rows)

    result = %{
      scanned_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      elapsed_ms: elapsed_ms,
      max_concurrency: concurrency,
      summary: summary,
      hosts: rows,
      scoreboard_digest: digest
    }

    write_cache(result)
    result
  end

  @doc "Build the deduplicated list of anchor + Patchbay catalog HTTPS target origins."
  @spec catalog_targets() :: [map()]
  def catalog_targets do
    catalog_entries =
      Catalog.raw_services()
      |> Enum.flat_map(&service_to_targets/1)

    (@anchor_targets ++ catalog_entries)
    |> Enum.reduce({MapSet.new(), []}, fn entry, {seen, acc} ->
      host = host_of(entry.url)

      if is_binary(host) and host != "" and not MapSet.member?(seen, host) do
        {MapSet.put(seen, host), [Map.put(entry, :host, host) | acc]}
      else
        {seen, acc}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.take(@max_hosts)
  end

  # --- Probing & normalization ---

  defp service_to_targets(service) do
    urls =
      [
        domain_url(service["domain"]),
        first_endpoint_origin(service["endpoints"] || [])
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    Enum.map(urls, fn url ->
      %{
        name: service["name"] || service["slug"] || host_of(url),
        slug: service["slug"] || host_of(url),
        category: service["category"] || "commerce",
        url: url
      }
    end)
  end

  defp domain_url(domain) when is_binary(domain) do
    trimmed = domain |> String.trim() |> String.downcase()
    if trimmed == "", do: nil, else: "https://#{trimmed}"
  end

  defp domain_url(_), do: nil

  defp first_endpoint_origin([%{"url" => url} | _]) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host} when is_binary(host) and host != "" ->
        "https://#{String.downcase(host)}"

      _ ->
        nil
    end
  end

  defp first_endpoint_origin(_), do: nil

  defp host_of(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) -> String.downcase(host)
      _ -> nil
    end
  end

  defp probe_target(target) do
    case CryptoEndpoint.probe(target.url) do
      {:ok, report} -> format_ok_row(target, report)
      {:error, reason} -> format_error_row(target, reason)
    end
  end

  defp format_ok_row(target, report) do
    conf = report.confidentiality
    auth = report.authentication
    downgrade = report.downgrade

    if conf.status == "unreachable" do
      err =
        Enum.find_value(report.checks, "TLS handshake failed", fn
          %{code: "tls_connect_failed", message: msg} -> msg
          _ -> nil
        end)

      format_error_row(target, err)
    else
      cert_key_type =
        case auth.leaf_certificate do
          %{public_key_algorithm: alg} when is_binary(alg) -> alg
          _ -> "unknown"
        end

      middlebox_status =
        if conf.pq_client_hello_tolerated?,
          do: "pq_client_hello_tolerated",
          else: "pq_client_hello_intolerant"

      %{
        name: target.name,
        slug: target.slug,
        category: target.category,
        host: report.host,
        url: report.url,
        verdict: Atom.to_string(report.verdict),
        hybrid_pq_negotiated?: conf.hybrid_pqc_negotiated?,
        negotiated_group: conf.negotiated_pq_group || "classical_ecc",
        tls_version: conf.tls_protocol,
        middlebox_status: middlebox_status,
        downgrade_status: downgrade.status || "not_tested",
        cert_key_type: cert_key_type,
        latency_ms: report.latency_ms,
        verification_digest: report.verification_digest,
        error: nil
      }
    end
  end

  defp format_error_row(target, reason) do
    %{
      name: target.name,
      slug: target.slug,
      category: target.category,
      host: target[:host] || host_of(target.url) || target.url,
      url: target.url,
      verdict: "unreachable",
      hybrid_pq_negotiated?: false,
      negotiated_group: nil,
      tls_version: nil,
      middlebox_status: "unreachable",
      downgrade_status: "unreachable",
      cert_key_type: "unknown",
      latency_ms: nil,
      verification_digest: nil,
      error: to_string(reason)
    }
  end

  defp normalize_stream_item({{:ok, row}, _target}), do: row

  defp normalize_stream_item({{:exit, _reason}, target}),
    do: format_error_row(target, "TLS probe timed out after #{@per_host_timeout_ms}ms")

  defp row_sort_key(row) do
    tier =
      cond do
        row.hybrid_pq_negotiated? and row.downgrade_status == "tls_1_3_enforced" -> 0
        row.hybrid_pq_negotiated? -> 1
        row.verdict in ["pass", "warn"] -> 2
        true -> 3
      end

    {tier, row.host}
  end

  defp summarize(rows) do
    total = length(rows)
    reachable = Enum.count(rows, &(&1.verdict != "unreachable"))
    hybrid = Enum.count(rows, & &1.hybrid_pq_negotiated?)
    middlebox_clean = Enum.count(rows, &(&1.middlebox_status == "pq_client_hello_tolerated"))
    tls13_enforced = Enum.count(rows, &(&1.downgrade_status == "tls_1_3_enforced"))
    tls12_accepted = Enum.count(rows, &(&1.downgrade_status == "tls_1_2_downgrade_accepted"))
    classical_only = max(0, reachable - hybrid)
    unreachable = total - reachable

    pct = if reachable > 0, do: Float.round(hybrid * 100.0 / reachable, 1), else: 0.0

    %{
      total_hosts: total,
      reachable_hosts: reachable,
      hybrid_pq_ready_count: hybrid,
      hybrid_pq_ready_pct: pct,
      middlebox_clean_count: middlebox_clean,
      tls_1_3_enforced_count: tls13_enforced,
      tls_1_2_accepted_count: tls12_accepted,
      classical_only_count: classical_only,
      unreachable_count: unreachable
    }
  end

  defp compute_digest(rows) do
    canonical =
      rows
      |> Enum.sort_by(& &1.host)
      |> Enum.map(fn r ->
        [
          r.host,
          r.verdict,
          r.hybrid_pq_negotiated?,
          r.negotiated_group,
          r.middlebox_status,
          r.downgrade_status,
          r.cert_key_type
        ]
      end)

    "sha256:" <> (:crypto.hash(:sha256, Jason.encode!(canonical)) |> Base.encode16(case: :lower))
  end

  # --- Lazy ETS cache ---

  defp read_cache(now_ms) do
    case :ets.whereis(@table) do
      :undefined ->
        :miss

      _tid ->
        case :ets.lookup(@table, @cache_key) do
          [{@cache_key, stored_ms, snapshot}] when now_ms - stored_ms < @ttl_ms ->
            {:ok, snapshot}

          _ ->
            :miss
        end
    end
  end

  defp write_cache(snapshot) do
    ensure_table()
    :ets.insert(@table, {@cache_key, System.monotonic_time(:millisecond), snapshot})
    :ok
  rescue
    ArgumentError -> :ok
  end

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
  end
end
