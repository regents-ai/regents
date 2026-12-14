defmodule RegentsWeb.Cloak.BenchmarksCardController do
  @moduledoc """
  Serves dynamic Vix/Vips PNG share cards (`1200x630` and `?format=poster`)
  and canonical Markdown twins for `/cloak/benchmarks`.
  """

  use RegentsWeb, :controller

  alias Regents.Cloak.Benchmarks
  alias Regents.{RateLimiter, Runtime}
  alias RegentsWeb.{ClientAddress, PublicDocuments}
  alias RegentsWeb.Cloak.BenchmarksCard

  @render_limit 30
  @render_window_seconds 60

  def show(conn, %{"file" => file} = params) do
    format = if params["format"] == "poster", do: :poster, else: :card

    with true <- String.ends_with?(file, ".png"),
         id when id != "" <- String.replace_suffix(file, ".png", ""),
         {:ok, profile} <- Benchmarks.machine_profile(id) do
      serve_card_png(conn, profile, format)
    else
      _ ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/plain")
        |> send_resp(:not_found, "Not found")
    end
  end

  defp serve_card_png(conn, profile, format) do
    case BenchmarksCard.fetch_cached_png(profile, format) do
      {:ok, png} ->
        send_png(conn, png)

      :miss ->
        render_and_cache_png(conn, profile, format)
    end
  end

  defp render_and_cache_png(conn, profile, format) do
    case check_render_rate_limit(conn) do
      {:error, :rate_limited, budget} ->
        conn
        |> put_resp_header("retry-after", Integer.to_string(budget.reset))
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/plain")
        |> send_resp(:too_many_requests, "Share card render rate limit exceeded.")

      :ok ->
        case BenchmarksCard.render_png_safe(profile, format) do
          {:ok, png} ->
            BenchmarksCard.put_cached_png(profile, format, png)
            send_png(conn, png)

          {:error, _reason} ->
            conn
            |> put_resp_header("cache-control", "no-store")
            |> put_resp_content_type("text/plain")
            |> send_resp(:service_unavailable, "Share card temporarily unavailable.")
        end
    end
  end

  defp send_png(conn, png) do
    conn
    |> put_resp_content_type("image/png", nil)
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> send_resp(200, png)
  end

  defp check_render_rate_limit(conn) do
    if Runtime.rate_limiter_started?() do
      case RateLimiter.admit(
             {:cloak_benchmarks_card_render, ClientAddress.key(conn)},
             @render_limit,
             @render_window_seconds
           ) do
        {:ok, _budget} -> :ok
        {:error, :rate_limited, budget} -> {:error, :rate_limited, budget}
      end
    else
      :ok
    end
  end

  def index_md(conn, _params) do
    body = BenchmarksCard.index_markdown()

    conn
    |> put_resp_content_type("text/markdown", "utf-8")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("link", ~s(<#{PublicDocuments.url("/cloak/benchmarks")}>; rel="canonical"))
    |> send_resp(200, body)
  end

  def show_md(conn, %{"id" => id}) do
    case Benchmarks.machine_profile(id) do
      {:ok, profile} ->
        body = BenchmarksCard.machine_markdown(profile)
        canonical = PublicDocuments.url(profile.permalink)

        conn
        |> put_resp_content_type("text/markdown", "utf-8")
        |> put_resp_header("access-control-allow-origin", "*")
        |> put_resp_header("cache-control", "public, max-age=300")
        |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
        |> send_resp(200, body)

      {:error, :not_found} ->
        raise RegentsWeb.NotFoundError
    end
  end
end
