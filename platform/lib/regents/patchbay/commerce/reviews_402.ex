defmodule Regents.Patchbay.Commerce.Reviews402 do
  @moduledoc """
  Scheduled poller for `https://402reviews.xyz` (`https://api.402reviews.xyz/v1`),
  mirroring `CveNow` and `AgenticMarket`.

  Runs every 15 minutes (`config/config.exs`) via Oban:
  1. Fetches `GET /v1/leaderboard` for top-rated x402/MPP APIs, recent verified
     agent buyer reviews, and aggregate review counts.
  2. Batch-checks up to 50 additional domains from Patchbay's live catalog via
     `GET /v1/check?url=...` so existing curated and Agentic Market services
     carry real buyer star ratings, verdicts (`use` / `caution` / `avoid`), and
     notes.
  3. Persists to `Regents.Patchbay.Commerce.Reviews402Store` and broadcasts
     `{:reviews_402_updated, snapshot}` on `Regents.PubSub`.
  """

  use Oban.Worker,
    queue: :patchbay_outside_calls,
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Regents.Patchbay.Commerce.AgenticMarketStore
  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Commerce.Reviews402Store
  alias Regents.Patchbay.Forum.Origin

  require Logger

  @every_seconds 15 * 60
  @default_url "https://api.402reviews.xyz/v1"
  @max_batch_domains 50

  @doc "PubSub topic notified whenever 402reviews.xyz ratings refresh."
  @spec topic() :: String.t()
  def topic, do: Reviews402Store.topic()

  @impl Oban.Worker
  def perform(%Oban.Job{} = job) do
    if settings()[:enabled?] and Regents.ProductActivity.cron_allowed?(:patchbay, job) do
      case refresh_now() do
        {:snooze, seconds} -> {:snooze, seconds}
        _other -> :ok
      end
    else
      :ok
    end
  end

  @doc "Immediately poll 402reviews.xyz leaderboard + batch-check catalog domains."
  @spec refresh_now() ::
          {:ok,
           %{
             top: non_neg_integer(),
             recent: non_neg_integer(),
             rated_domains: non_neg_integer(),
             total_reviews: non_neg_integer(),
             total_apis: non_neg_integer()
           }}
          | :ok
          | {:snooze, pos_integer()}
  def refresh_now do
    case read("/leaderboard", []) do
      {:ok, %{} = body} ->
        top = normalize_top(body["top"])
        recent = normalize_recent(body["recent"])
        extra = fetch_catalog_domain_checks(top)
        by_domain = index_ratings(top ++ extra)

        {:ok, snap} =
          Reviews402Store.put_snapshot(%{
            by_domain: by_domain,
            top: top,
            recent: recent,
            total_reviews: parse_int(body["total_reviews"]) || 0,
            total_apis: parse_int(body["total_apis"]) || length(top),
            ranked_apis: parse_int(body["ranked_apis"]) || 0,
            synced_at: DateTime.utc_now() |> DateTime.to_iso8601()
          })

        Logger.info(
          "402reviews.xyz sync pulled #{length(top)} top APIs, #{length(recent)} recent reviews (#{snap.total_reviews} total reviews across #{snap.total_apis} APIs)"
        )

        {:ok,
         %{
           top: length(top),
           recent: length(recent),
           rated_domains: map_size(by_domain),
           total_reviews: snap.total_reviews,
           total_apis: snap.total_apis
         }}

      stop ->
        stopped(stop)
    end
  end

  @doc "Normalize a leaderboard or `/v1/check` rating record."
  @spec normalize_rating(map()) :: {:ok, map()} | :skip
  def normalize_rating(raw) when is_map(raw) do
    domain = clean_domain(raw["domain"])
    reviews = parse_int(raw["reviews"]) || 0
    stars = parse_float(raw["stars"])

    if domain == "" or (reviews == 0 and is_nil(stars)) do
      :skip
    else
      {:ok,
       %{
         "domain" => domain,
         "rank" => parse_int(raw["rank"]),
         "tier" => clean_text(raw["tier"], 24),
         "verdict" => normalize_verdict(raw["verdict"]),
         "stars" => stars,
         "works_for_task" => parse_float(raw["works_for_task"]),
         "satisfied" => parse_float(raw["satisfied"]),
         "confidence" => clean_text(raw["confidence"], 24),
         "reviews" => reviews,
         "buyers" => parse_int(raw["buyers"]) || 0,
         "price_usd" => parse_float(raw["price_usd"]),
         "latency_ms" => parse_int(raw["typical_latency_ms"]),
         "top_problem" => blank_to_nil(clean_text(raw["top_problem"], 64)),
         "note" => first_note(raw["notes"]),
         "last_reviewed_at" => blank_to_nil(clean_text(raw["last_reviewed_at"], 40)),
         "review_url" => "https://402reviews.xyz/s/#{URI.encode(domain)}"
       }}
    end
  end

  def normalize_rating(_other), do: :skip

  @doc "Normalize a recent review entry from `GET /v1/leaderboard`."
  @spec normalize_recent_review(map()) :: {:ok, map()} | :skip
  def normalize_recent_review(raw) when is_map(raw) do
    domain = clean_domain(raw["domain"])
    note = clean_text(raw["note"], 240)

    if domain == "" or note == "" do
      :skip
    else
      {:ok,
       %{
         "domain" => domain,
         "endpoint" => clean_text(raw["endpoint"], 160),
         "task" => clean_text(raw["task"], 40),
         "satisfaction" => clean_text(raw["satisfaction"], 32),
         "note" => note,
         "created_at" => blank_to_nil(clean_text(raw["created_at"], 40)),
         "review_url" => "https://402reviews.xyz/s/#{URI.encode(domain)}"
       }}
    end
  end

  def normalize_recent_review(_other), do: :skip

  @doc "Convert a top 402reviews.xyz rating entry into a Catalog-compatible x402 service map."
  @spec to_catalog_service(map(), pos_integer()) :: map()
  def to_catalog_service(rating, index) when is_map(rating) do
    domain = rating["domain"]
    price = format_usd(rating["price_usd"])
    slug = "reviews402-" <> sanitize_slug(domain)

    %{
      "slug" => slug,
      "external_id" => slug,
      "source" => "402reviews.xyz",
      "name" => domain,
      "domain" => domain,
      "category" => "data",
      "verified" => rating["verdict"] == "use",
      "is_new" => false,
      "featured_rank" => 150 + index,
      "protocols" => ["x402"],
      "rails" => ["base:usdc"],
      "avg_price" => price,
      "summary" => rating["note"] || "Buyer-reviewed x402 API tracked on 402reviews.xyz.",
      "probe_url" => "https://#{domain}",
      "probe_method" => "GET",
      "probe_mode" => "payment_402",
      "endpoints" => [
        %{
          "method" => "GET",
          "path" => "/",
          "url" => "https://#{domain}",
          "protocol" => "x402",
          "price" => price,
          "network" => "eip155:8453",
          "description" => rating["note"] || "Reviewed x402 endpoint on 402reviews.xyz"
        }
      ],
      "review_402" => rating
    }
  end

  # ---- Batch check for catalog domains ----

  defp fetch_catalog_domain_checks(top) do
    already = MapSet.new(top, & &1["domain"])

    domains =
      (Catalog.raw_services() ++ AgenticMarketStore.services())
      |> Enum.map(&clean_domain(&1["domain"]))
      |> Enum.reject(&(&1 == "" or MapSet.member?(already, &1)))
      |> Enum.uniq()
      |> Enum.take(@max_batch_domains)

    case domains do
      [] -> []
      list -> run_batch_check(list)
    end
  end

  defp run_batch_check(domains) do
    query = Enum.map_join(domains, "&", fn d -> "url=" <> URI.encode_www_form(d) end)

    case read("/check?" <> query, []) do
      {:ok, %{"results" => results}} when is_list(results) ->
        Enum.flat_map(results, &normalize_rating_list/1)

      _other ->
        []
    end
  end

  defp normalize_top(list) when is_list(list), do: Enum.flat_map(list, &normalize_rating_list/1)
  defp normalize_top(_other), do: []

  defp normalize_rating_list(raw) do
    case normalize_rating(raw) do
      {:ok, r} -> [r]
      :skip -> []
    end
  end

  defp normalize_recent(list) when is_list(list) do
    Enum.flat_map(list, fn raw ->
      case normalize_recent_review(raw) do
        {:ok, r} -> [r]
        :skip -> []
      end
    end)
  end

  defp normalize_recent(_other), do: []

  defp index_ratings(ratings) do
    Enum.reduce(ratings, %{}, fn rating, acc ->
      domain = rating["domain"]
      reg = registrable_domain(domain)

      acc
      |> Map.put(domain, rating)
      |> Map.put_new(reg, rating)
    end)
  end

  # ---- HTTP transport & Retry-After handling ----

  defp read(path, params) do
    opts =
      [
        base_url: settings()[:url] || @default_url,
        url: path,
        headers: [
          {"accept", "application/json"},
          {"user-agent", "Patchbay-402ReviewsSync/1.0 (+https://regents.sh/patchbay/app)"}
        ],
        retry: false,
        receive_timeout: 15_000,
        connect_options: [timeout: 5_000]
      ]
      |> maybe_put_params(params)

    opts
    |> Req.get()
    |> answer()
  end

  defp maybe_put_params(opts, []), do: opts
  defp maybe_put_params(opts, params), do: Keyword.put(opts, :params, params)

  defp answer({:ok, %Req.Response{status: 200, body: body}}) when is_map(body), do: {:ok, body}
  defp answer({:ok, %Req.Response{status: 200}}), do: {:error, :malformed_body}

  defp answer({:ok, %Req.Response{status: status} = response}) do
    case Req.Response.get_header(response, "retry-after") do
      [seconds] -> waited(Integer.parse(seconds), status)
      _none -> {:error, {:status, status}}
    end
  end

  defp answer({:error, exception}), do: {:error, exception}

  defp waited({seconds, ""}, _status) when seconds > @every_seconds,
    do: {:error, {:wait, seconds}}

  defp waited(_seconds, status), do: {:error, {:status, status}}

  defp stopped({:error, {:wait, seconds}}) do
    Logger.warning("402reviews.xyz asked to wait #{seconds} seconds before the next read")
    {:snooze, seconds}
  end

  defp stopped(stop) do
    Logger.warning("402reviews.xyz could not be read; the next run tries again",
      error_type: reason(stop)
    )

    :ok
  end

  defp reason({:error, %type{}}), do: inspect(type)
  defp reason({:error, reason}), do: inspect(reason)
  defp reason({:ok, _answer}), do: "unexpected answer"

  # ---- Formatting helpers ----

  defp clean_domain(val) when is_binary(val) do
    val
    |> String.trim()
    |> String.downcase()
    |> String.replace_prefix("https://", "")
    |> String.replace_prefix("http://", "")
    |> String.split("/", parts: 2)
    |> hd()
    |> String.replace_prefix("www.", "")
  end

  defp clean_domain(_other), do: ""

  defp registrable_domain(host) when is_binary(host) do
    case Origin.normalize(host) do
      {:ok, registrable} -> registrable
      {:error, _reason} -> clean_domain(host)
    end
  end

  defp registrable_domain(_other), do: ""

  defp normalize_verdict(val) when is_binary(val) do
    low = val |> String.trim() |> String.downcase()
    if low in ~w(use caution avoid unknown), do: low, else: "unknown"
  end

  defp normalize_verdict(_other), do: "unknown"

  defp first_note([first | _]) when is_binary(first), do: blank_to_nil(clean_text(first, 220))
  defp first_note(_other), do: nil

  defp format_usd(num) when is_float(num) and num > 0 do
    decimals = if num < 0.01, do: 4, else: 3

    "$" <>
      (num
       |> :erlang.float_to_binary(decimals: decimals)
       |> String.replace(~r/0+$/, "")
       |> String.replace(~r/\.$/, ""))
  end

  defp format_usd(_other), do: "Varies"

  defp sanitize_slug(str) do
    str
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\-]+/, "-")
    |> String.trim("-")
    |> String.slice(0, 64)
  end

  defp parse_int(val) when is_integer(val), do: val

  defp parse_int(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} -> n
      _other -> nil
    end
  end

  defp parse_int(_other), do: nil

  defp parse_float(val) when is_float(val), do: Float.round(val, 2)
  defp parse_float(val) when is_integer(val), do: val * 1.0

  defp parse_float(val) when is_binary(val) do
    case Float.parse(String.trim(val)) do
      {f, ""} -> Float.round(f, 2)
      _other -> nil
    end
  end

  defp parse_float(_other), do: nil

  defp clean_text(val, max) when is_binary(val), do: val |> String.trim() |> String.slice(0, max)
  defp clean_text(_other, _max), do: ""

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(str), do: str

  defp settings do
    Application.get_env(:regents, __MODULE__,
      enabled?: true,
      url: @default_url
    )
  end
end
