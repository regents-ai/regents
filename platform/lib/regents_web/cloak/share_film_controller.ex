defmodule RegentsWeb.Cloak.ShareFilmController do
  @moduledoc """
  Serves `1080×1350` 30fps H.264 MP4 share films rendered via
  `RegentsWeb.Cloak.ShareFilm` (built on `RegentsWeb.Autolaunch.ShareVideo.Canvas`):

  - `GET /cloak/share-film/:kind/:slug.mp4`
  - `GET /cloak/share-film/:kind.mp4` (uses default preset for `:kind`)

  Strictly limited to public `:benchmark`, `:uplift`, and `:staking` stories.
  Enforces bounded ETS byte/entry caching and per-client rate limiting on
  cache misses so both web browsers and Cloak desktop can preview or download
  MP4s safely.
  """

  use RegentsWeb, :controller

  require Logger

  alias Regents.{EtsOwner, RateLimiter, Runtime}
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Cloak.ShareFilm

  @cache_table :cloak_share_film_cache
  @cache_ttl_ms 900_000
  @max_cache_entries 12
  @max_cache_bytes 32 * 1024 * 1024
  @render_limit 6
  @render_window_seconds 60

  @doc "Clears the bounded MP4 film cache (for test isolation)."
  @spec clear_cache() :: :ok
  def clear_cache do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      tid -> :ets.delete_all_objects(tid)
    end

    :ok
  end

  def default(conn, %{"file" => file} = params) do
    with {:ok, kind} <- strip_mp4_suffix(file),
         {:ok, slug} <- ShareFilm.default_slug(kind),
         {:ok, story} <- ShareFilm.story(kind, slug, platform_opts(params)) do
      serve_film(conn, story, params["download"] == "1")
    else
      _ -> send_not_found(conn)
    end
  end

  def show(conn, %{"kind" => kind, "file" => file} = params) do
    with {:ok, slug} <- strip_mp4_suffix(file),
         {:ok, story} <- ShareFilm.story(kind, slug, platform_opts(params)) do
      serve_film(conn, story, params["download"] == "1")
    else
      _ -> send_not_found(conn)
    end
  end

  defp platform_opts(%{"platform" => p}) when is_binary(p) and p != "", do: [platform: p]
  defp platform_opts(_), do: []

  defp serve_film(conn, story, download?) do
    case fetch_cached(story.cache_key) do
      {:ok, mp4} ->
        send_mp4(conn, mp4, story, download?)

      :miss ->
        case check_render_rate_limit(conn) do
          {:error, :rate_limited, budget} ->
            conn
            |> put_resp_header("retry-after", Integer.to_string(budget.reset))
            |> put_resp_header("cache-control", "no-store")
            |> put_resp_content_type("text/plain")
            |> send_resp(:too_many_requests, "Share film render rate limit exceeded.")

          :ok ->
            render_and_send(conn, story, download?)
        end
    end
  end

  defp render_and_send(conn, story, download?) do
    renderer = Application.get_env(:regents, :cloak_share_film_renderer, ShareFilm)

    case safe_render(renderer, story) do
      {:ok, mp4, _metrics} when is_binary(mp4) ->
        put_cached(story.cache_key, mp4)
        send_mp4(conn, mp4, story, download?)

      {:error, reason} ->
        Logger.warning(
          "Cloak share film render failed for #{story.cache_key}: #{inspect(reason)}"
        )

        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/plain")
        |> send_resp(:service_unavailable, "Share film temporarily unavailable.")
    end
  end

  defp safe_render(renderer, story) do
    renderer.render(story)
  rescue
    err -> {:error, err}
  end

  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_mp4(conn, mp4, story, download?) do
    conn =
      conn
      |> put_resp_content_type("video/mp4", nil)
      |> put_resp_header("cache-control", "public, max-age=900")
      |> put_resp_header("x-content-type-options", "nosniff")

    conn =
      if download? do
        filename = "regents-#{story.kind}-#{story.slug}.mp4"
        put_resp_header(conn, "content-disposition", ~s|attachment; filename="#{filename}"|)
      else
        conn
      end

    send_resp(conn, 200, mp4)
  end

  defp send_not_found(conn) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/plain")
    |> send_resp(:not_found, "Not found")
  end

  defp strip_mp4_suffix(file) when is_binary(file) do
    if String.ends_with?(file, ".mp4") do
      name = String.replace_suffix(file, ".mp4", "")
      if name != "", do: {:ok, name}, else: :error
    else
      :error
    end
  end

  defp strip_mp4_suffix(_), do: :error

  defp check_render_rate_limit(conn) do
    if Runtime.rate_limiter_started?() do
      case RateLimiter.admit(
             {:cloak_share_film_render, ClientAddress.key(conn)},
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

  defp fetch_cached(key) do
    case :ets.whereis(@cache_table) do
      :undefined ->
        :miss

      tid ->
        now = System.monotonic_time(:millisecond)

        case :ets.lookup(tid, key) do
          [{^key, mp4, expires_at, _size}] when expires_at > now ->
            {:ok, mp4}

          [{^key, _mp4, _expired, _size}] ->
            :ets.delete(tid, key)
            :miss

          _ ->
            :miss
        end
    end
  end

  defp put_cached(key, mp4) when is_binary(mp4) do
    if Process.whereis(EtsOwner) do
      tid =
        EtsOwner.ensure_table(@cache_table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true
        ])

      now = System.monotonic_time(:millisecond)
      prune_cache(tid, now, byte_size(mp4))
      :ets.insert(tid, {key, mp4, now + @cache_ttl_ms, byte_size(mp4)})
    end

    :ok
  end

  defp prune_cache(tid, now, incoming_bytes) do
    entries = :ets.tab2list(tid)

    Enum.each(entries, fn
      {k, _mp4, exp, _sz} when exp <= now -> :ets.delete(tid, k)
      _ -> :ok
    end)

    live = :ets.tab2list(tid) |> Enum.sort_by(&elem(&1, 2))
    total_bytes = Enum.reduce(live, 0, fn {_k, _mp4, _exp, sz}, acc -> acc + sz end)

    if length(live) >= @max_cache_entries or total_bytes + incoming_bytes > @max_cache_bytes do
      live
      |> Enum.reduce_while({length(live), total_bytes}, fn {k, _mp4, _exp, sz}, {cnt, bytes} ->
        if cnt < @max_cache_entries and bytes + incoming_bytes <= @max_cache_bytes do
          {:halt, {cnt, bytes}}
        else
          :ets.delete(tid, k)
          {:cont, {cnt - 1, bytes - sz}}
        end
      end)
    end
  end
end
