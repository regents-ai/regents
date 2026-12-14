defmodule RegentsWeb.Cloak.ShareCardController do
  @moduledoc """
  Serves dynamic `1200×630` PNG Open Graph share cards for:

  - `GET /cloak/share-card/fit/:profile.png`
  - `GET /cloak/share-card/for/:slug.png`
  - `GET /cloak/share-card/stack.png`

  Uses bounded ETS caching and per-client rate limiting on cache misses.
  Strictly validates slugs against `RegentsWeb.Cloak.ShareCatalog` allowlists.
  """

  use RegentsWeb, :controller

  alias Regents.{RateLimiter, Runtime}
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Cloak.{ShareCard, ShareCatalog}

  @render_limit 30
  @render_window_seconds 60

  def fit(conn, %{"file" => file} = params) do
    with {:ok, slug} <- strip_png_suffix(file),
         {:ok, profile} <- ShareCatalog.fetch_hardware_profile(slug) do
      opts = platform_opts(params)

      platform =
        case opts[:platform] do
          nil -> if(profile.platform == :windows_linux, do: "Windows", else: "macOS")
          p -> ShareCard.normalize_platform(p)
        end

      serve_cached_or_render(conn, {:fit, profile.slug, platform}, fn ->
        ShareCard.fit_png(profile, opts)
      end)
    else
      _ -> send_not_found(conn)
    end
  end

  def for_use_case(conn, %{"file" => file} = params) do
    with {:ok, slug} <- strip_png_suffix(file),
         {:ok, use_case} <- ShareCatalog.fetch_use_case(slug) do
      opts = platform_opts(params)
      platform = ShareCard.normalize_platform(opts[:platform])

      serve_cached_or_render(conn, {:for, use_case.slug, platform}, fn ->
        ShareCard.for_png(use_case, opts)
      end)
    else
      _ -> send_not_found(conn)
    end
  end

  def stack(conn, params) do
    selection = ShareCatalog.parse_stack(params)
    opts = platform_opts(params)
    platform = ShareCard.normalize_platform(opts[:platform])
    cache_key = {:stack, ShareCatalog.stack_query(selection), platform}
    serve_cached_or_render(conn, cache_key, fn -> ShareCard.stack_png(selection, opts) end)
  end

  defp platform_opts(%{"platform" => p}) when is_binary(p) and p != "", do: [platform: p]
  defp platform_opts(_), do: []

  defp serve_cached_or_render(conn, cache_key, render_fun) do
    case ShareCard.fetch_cached(cache_key) do
      {:ok, png} ->
        send_png(conn, png)

      :miss ->
        case check_render_rate_limit(conn) do
          {:error, :rate_limited, budget} ->
            conn
            |> put_resp_header("retry-after", Integer.to_string(budget.reset))
            |> put_resp_header("cache-control", "no-store")
            |> put_resp_content_type("text/plain")
            |> send_resp(:too_many_requests, "Share card render rate limit exceeded.")

          :ok ->
            case render_fun.() do
              {:ok, png} ->
                send_png(conn, png)

              {:error, _reason} ->
                conn
                |> put_resp_header("cache-control", "no-store")
                |> put_resp_content_type("text/plain")
                |> send_resp(:service_unavailable, "Share card temporarily unavailable.")
            end
        end
    end
  end

  defp strip_png_suffix(file) when is_binary(file) do
    if String.ends_with?(file, ".png") do
      slug = String.replace_suffix(file, ".png", "")
      if slug != "", do: {:ok, slug}, else: :error
    else
      :error
    end
  end

  defp strip_png_suffix(_), do: :error

  defp send_png(conn, png) do
    conn
    |> put_resp_content_type("image/png", nil)
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> send_resp(200, png)
  end

  defp send_not_found(conn) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/plain")
    |> send_resp(:not_found, "Not found")
  end

  defp check_render_rate_limit(conn) do
    if Runtime.rate_limiter_started?() do
      case RateLimiter.admit(
             {:cloak_viral_share_card_render, ClientAddress.key(conn)},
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
end
