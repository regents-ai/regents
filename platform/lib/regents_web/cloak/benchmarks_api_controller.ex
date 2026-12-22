defmodule RegentsWeb.Cloak.BenchmarksApiController do
  @moduledoc """
  Public JSON API for Cloak Benchmarks (`cloak-bench/1`):

  - `GET /api/v1/cloak/benchmarks` — filtered leaderboard, facets, pinned suites,
    and featured machine summaries.
  - `POST /api/v1/cloak/benchmarks`: strictly verified ingestion of signed or
    self-reported `cloak-bench/1` envelopes.
  """

  use RegentsWeb, :controller

  alias Regents.Cloak.Benchmarks
  alias Regents.{RateLimiter, Runtime}
  alias RegentsWeb.{ClientAddress, PublicDocuments}

  @submit_limit 30
  @submit_window_seconds 60

  def index(conn, params) do
    pool = Benchmarks.list_all_submissions()
    board = Benchmarks.aggregate_leaderboard(pool, params)

    featured =
      Benchmarks.featured_machines(pool)
      |> Enum.map(fn machine ->
        %{
          machine_slug: machine.machine_slug,
          headline_banner: machine.headline_banner,
          machine_title: machine.machine_title,
          subtitle: machine.subtitle,
          benchmark_count: machine.benchmark_count,
          evidence_tier: machine.evidence_tier,
          trust_summary: machine.trust_summary,
          permalink: PublicDocuments.url(machine.machine_permalink),
          card_png_url: PublicDocuments.url(machine.card_png_url),
          poster_png_url: PublicDocuments.url(machine.poster_png_url)
        }
      end)

    conn
    |> put_resp_header("cache-control", "public, max-age=30, stale-while-revalidate=60")
    |> json(%{
      schema: Benchmarks.schema_version(),
      leaderboard: board.rows,
      facets: board.facets,
      stats: board.stats,
      suites: Benchmarks.suites(),
      featured_machines: featured
    })
  end

  def create(conn, params) do
    case check_rate_limit(conn) do
      {:error, :rate_limited, budget} ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(budget.reset))
        |> put_status(:too_many_requests)
        |> json(%{
          error: %{
            code: "rate_limited",
            message: "Benchmark submission rate limit exceeded. Retry after #{budget.reset}s."
          }
        })

      :ok ->
        handle_submission(conn, params)
    end
  end

  defp handle_submission(conn, params) do
    case Benchmarks.submit_envelope(params) do
      {:ok, sub} ->
        conn
        |> put_status(:created)
        |> put_resp_header("location", PublicDocuments.url("/cloak/benchmarks/#{sub.id}"))
        |> json(%{
          id: sub.id,
          machine_slug: sub.machine_slug,
          evidence_tier: sub.evidence_tier,
          receipt_sha256: sub.payload_sha256,
          signer_key_id: sub.signer_key_id,
          permalink: PublicDocuments.url("/cloak/benchmarks/#{sub.id}"),
          machine_permalink: PublicDocuments.url("/cloak/benchmarks/#{sub.machine_slug}"),
          card_png_url: PublicDocuments.url("/cloak/benchmarks/card/#{sub.id}.png"),
          poster_png_url:
            PublicDocuments.url("/cloak/benchmarks/card/#{sub.id}.png?format=poster")
        })

      {:error, :duplicate_submission} ->
        {code, message} = Benchmarks.format_error(:duplicate_submission)

        conn
        |> put_status(:conflict)
        |> json(%{error: %{code: code, message: message}})

      {:error, reason} ->
        {code, message} = Benchmarks.format_error(reason)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: %{code: code, message: message}})
    end
  end

  defp check_rate_limit(conn) do
    if Runtime.rate_limiter_started?() do
      case RateLimiter.admit(
             {:cloak_benchmarks_submit, ClientAddress.key(conn)},
             @submit_limit,
             @submit_window_seconds
           ) do
        {:ok, _budget} -> :ok
        {:error, :rate_limited, budget} -> {:error, :rate_limited, budget}
      end
    else
      :ok
    end
  end
end
