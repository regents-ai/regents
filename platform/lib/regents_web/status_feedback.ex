defmodule RegentsWeb.StatusFeedback do
  @moduledoc """
  Public Cloak feedback board reader and privacy-preserving Sentinel intake
  bridge for `regents.sh/status/feedback`.

  - Reads public Cloak threads from the existing `/patchbay/cloak` Patchbay
    board (`RegentsWeb.Patchbay.Forum.Discussions`) with zero second store.
  - Submits new web feedback privately to Sentinel (`POST /api/feedback`),
    where it is secret-masked, sanitized, and held for owner review before any
    redacted post is published to `/patchbay/cloak`.
  - Checks submission acknowledgement and Patchbay publication status via
    Sentinel's receipt-token endpoint (`POST /api/feedback/status`).
  """

  require Logger

  alias Regents.Limits
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.Feed
  alias Regents.Patchbay.Forum.FeedCount
  alias Regents.Patchbay.Forum.PostAddress
  alias Regents.Patchbay.Forum.PostSummary
  alias Regents.Patchbay.Forum.ProductBoards
  alias Regents.Patchbay.Forum.Types.ThreadKind
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Endpoint

  @default_submit_url "https://sentinel.regents.sh/api/feedback"
  @default_status_url "https://sentinel.regents.sh/api/feedback/status"
  @cursor_salt "status-feedback-pages-v1"
  @page_size 12
  @report_loads [:author, :reply_count, :solved, :post_like_count, :post_kind, :address, :site]
  @allowed_kinds ~w(feedback bug_report)
  @allowed_platforms ~w(macos windows linux unknown)
  @allowed_scopes ~w(newest unanswered solved)
  @receipt_id_re ~r/\Afb_[0-9a-f]{16}\z/
  @patchbay_url_prefix "https://regents.sh/patchbay/"
  @max_message_chars 4_000
  @max_version_chars 64
  @max_token_chars 128
  @timeout_ms 8_000

  @doc "Loads the public Cloak feedback board from `/patchbay/cloak`."
  @spec load_board(map()) :: map()
  def load_board(params \\ %{}) when is_map(params) do
    case Keyword.get(config(), :board_loader) do
      loader when is_function(loader, 1) ->
        loader.(params)

      _ ->
        load_live_board(params)
    end
  end

  @doc "Lightweight count of public Cloak feedback threads for the `/status` hero tab."
  @spec public_count() :: non_neg_integer() | nil
  def public_count do
    case Keyword.get(config(), :count_loader) do
      loader when is_function(loader, 0) ->
        loader.()

      _ ->
        board = ProductBoards.fetch!("cloak")
        topic = ProductBoards.selected_topic(board, nil)
        filters = cloak_filters(board, "newest", topic)

        case FeedCount.count(filters, []) do
          {:ok, count} when is_integer(count) and count >= 0 -> count
          _ -> nil
        end
    end
  rescue
    _ -> nil
  end

  @doc """
  Validates, rate-limits, and forwards a web Cloak feedback submission to
  Sentinel's sanitized intake endpoint.
  """
  @spec submit(Plug.Conn.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def submit(conn, params) when is_map(params) do
    if honeypot_filled?(params) do
      {:ok,
       %{
         id: nil,
         status_token: nil,
         secrets_redacted: false,
         message: "Feedback received."
       }}
    else
      with :ok <- admit_limit(:cloak_web_feedback, conn),
           {:ok, payload} <- validate_submission(params) do
        post_json(submit_url(), payload, &parse_submit_response/1)
      end
    end
  end

  @doc """
  Looks up acknowledgement and Patchbay publication status for a previously
  submitted feedback receipt (`id` + `token`).
  """
  @spec check_receipt(Plug.Conn.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def check_receipt(conn, params) when is_map(params) do
    with :ok <- admit_limit(:cloak_web_feedback_status, conn),
         {:ok, id, token} <- validate_receipt_query(params) do
      payload = %{"items" => [%{"id" => id, "token" => token}]}
      post_json(status_url(), payload, &parse_status_response(&1, id))
    end
  end

  @doc "Allowed feedback kinds for the web submission form."
  @spec allowed_kinds() :: [String.t()]
  def allowed_kinds, do: @allowed_kinds

  @doc "Allowed platforms for the web submission form."
  @spec allowed_platforms() :: [String.t()]
  def allowed_platforms, do: @allowed_platforms

  defp load_live_board(params) do
    board = ProductBoards.fetch!("cloak")
    topic = ProductBoards.selected_topic(board, params["topic"])
    scope = if params["scope"] in @allowed_scopes, do: params["scope"], else: "newest"
    filters = cloak_filters(board, scope, topic)

    total_count =
      case FeedCount.count(filters, []) do
        {:ok, n} when is_integer(n) -> n
        _ -> nil
      end

    case load_page(filters, params["after"]) do
      {:ok, reports, next_page} ->
        %{
          board_path: board.path,
          topics: board.topics,
          topic: topic,
          scope: scope,
          total_count: total_count,
          items: Enum.map(reports, &serialize_report/1),
          next_page: next_page,
          unavailable?: false
        }

      {:error, _reason} ->
        %{
          board_path: board.path,
          topics: board.topics,
          topic: topic,
          scope: scope,
          total_count: total_count,
          items: [],
          next_page: nil,
          unavailable?: true
        }
    end
  rescue
    _ ->
      board = ProductBoards.fetch!("cloak")

      %{
        board_path: board.path,
        topics: board.topics,
        topic: ProductBoards.selected_topic(board, nil),
        scope: "newest",
        total_count: nil,
        items: [],
        next_page: nil,
        unavailable?: true
      }
  end

  defp cloak_filters(board, scope, topic) do
    %{
      q: "",
      site: "",
      tool: "",
      tag: topic.tag || "",
      scope: scope,
      sort: "recent",
      source_kind: nil,
      product_board: ProductBoards.feed_spec(board),
      since: nil,
      package: nil,
      version: nil,
      needs_answer: nil
    }
  end

  defp load_page(filters, token) do
    with {:ok, keyset} <- verify_cursor(token, filters),
         {:ok, page} <-
           Forum.list_feed_reports(
             query: Feed.query(filters, []),
             page: if(keyset, do: [limit: @page_size, after: keyset], else: [limit: @page_size])
           ),
         {:ok, page} <- Ash.load(page, @report_loads) do
      {:ok, page.results, next_cursor(page, filters)}
    end
  end

  defp next_cursor(%{more?: true, results: [_ | _] = results}, filters) do
    Phoenix.Token.sign(Endpoint, @cursor_salt, {filters, List.last(results).__metadata__.keyset})
  end

  defp next_cursor(_page, _filters), do: nil

  defp verify_cursor(nil, _filters), do: {:ok, nil}
  defp verify_cursor("", _filters), do: {:ok, nil}

  defp verify_cursor(token, filters) when is_binary(token) and byte_size(token) <= 8_192 do
    case Phoenix.Token.verify(Endpoint, @cursor_salt, token, max_age: :infinity) do
      {:ok, {^filters, keyset}} when is_binary(keyset) -> {:ok, keyset}
      _ -> {:ok, nil}
    end
  end

  defp verify_cursor(_other, _filters), do: {:ok, nil}

  defp serialize_report(report) do
    %{
      id: report.id,
      title: PostSummary.post_title(report),
      summary: report |> PostSummary.description() |> truncate(200),
      href: PostAddress.path(report),
      kind_label: thread_kind_label(report),
      solved: report.solved == true,
      reply_count: report.reply_count || 0,
      like_count: report.post_like_count || 0,
      tags: report.topic_tags |> List.wrap() |> Enum.take(4),
      author_name: author_label(report),
      inserted_at: report.inserted_at
    }
  end

  defp thread_kind_label(%{thread_kind: :failure_report, post_kind: :failure}), do: "Bug report"

  defp thread_kind_label(%{thread_kind: :failure_report, post_kind: :discussion}),
    do: "Discussion"

  defp thread_kind_label(%{thread_kind: :failure_report}), do: "Report"
  defp thread_kind_label(%{thread_kind: kind}) when not is_nil(kind), do: ThreadKind.label(kind)
  defp thread_kind_label(_), do: "Feedback"

  defp author_label(%{author: %{name: name}}) when is_binary(name) and name != "", do: name

  defp author_label(%{author: %{handle: handle}}) when is_binary(handle) and handle != "",
    do: handle

  defp author_label(_), do: "Community"

  defp admit_limit(limit_name, conn) do
    case Limits.admit(limit_name, ClientAddress.key(conn)) do
      :ok ->
        :ok

      {:limited, retry_after} ->
        {:error,
         "Too many requests from this address. Please wait #{retry_after} seconds and try again."}
    end
  end

  defp honeypot_filled?(params) do
    val = params["website"] || ""
    is_binary(val) and String.trim(val) != ""
  end

  defp validate_submission(params) do
    raw_kind = params["kind"] |> to_trimmed_string()
    kind = if raw_kind in @allowed_kinds, do: raw_kind, else: "feedback"

    raw_platform = params["platform"] |> to_trimmed_string() |> String.downcase()
    platform = if raw_platform in @allowed_platforms, do: raw_platform, else: "unknown"

    raw_version = params["app_version"] |> to_trimmed_string()

    app_version =
      cond do
        raw_version == "" ->
          "web"

        String.length(raw_version) > @max_version_chars ->
          String.slice(raw_version, 0, @max_version_chars)

        true ->
          raw_version
      end

    message = params["message"] |> to_trimmed_string()

    cond do
      not String.valid?(message) ->
        {:error, "Feedback message must be valid UTF-8 text."}

      message == "" ->
        {:error, "Please enter your Cloak feedback or bug report before submitting."}

      String.length(message) > @max_message_chars ->
        {:error, "Feedback message must be #{@max_message_chars} characters or fewer."}

      true ->
        {:ok,
         %{
           "kind" => kind,
           "platform" => platform,
           "app_version" => app_version,
           "active_view" => "regents.sh/status/feedback",
           "message" => message
         }}
    end
  end

  defp validate_receipt_query(params) do
    id = params["receipt_id"] |> to_trimmed_string()
    token = params["status_token"] |> to_trimmed_string()

    cond do
      not Regex.match?(@receipt_id_re, id) ->
        {:error, "Enter a valid receipt ID (for example, fb_0123456789abcdef)."}

      token == "" or String.length(token) > @max_token_chars ->
        {:error, "Enter the status token returned when you submitted your feedback."}

      true ->
        {:ok, id, token}
    end
  end

  defp post_json(url, payload, parser) do
    client = Keyword.get(config(), :http_client, &default_post_json/2)

    case client.(url, payload) do
      {:ok, %{status: status, body: body}} when status in [200, 201] and is_map(body) ->
        parser.(body)

      {:ok, %{status: 429}} ->
        {:error, "Rate limit reached. Please wait a few minutes before submitting again."}

      {:ok, %{status: 422, body: %{"error" => %{"message" => msg}}}} when is_binary(msg) ->
        {:error, String.slice(msg, 0, 240)}

      {:ok, %{status: status}} ->
        Logger.warning("StatusFeedback upstream #{url} answered HTTP #{status}")
        {:error, "Feedback service is temporarily unavailable. Please try again in a moment."}

      {:error, reason} ->
        Logger.warning("StatusFeedback upstream #{url} failed: #{inspect(reason)}")
        {:error, "Could not reach the feedback service right now. Please try again shortly."}
    end
  end

  defp default_post_json(url, payload) do
    Req.post(url,
      json: payload,
      headers: [
        {"accept", "application/json"},
        {"user-agent", "regents-status-feedback/1.0"}
      ],
      receive_timeout: @timeout_ms,
      retry: false
    )
  end

  defp parse_submit_response(%{"ok" => true} = body) do
    id = safe_receipt_id(body["id"])
    token = safe_token(body["status_token"])

    {:ok,
     %{
       id: id,
       status_token: token,
       secrets_redacted: body["secrets_redacted"] == true,
       message: "Feedback received."
     }}
  end

  defp parse_submit_response(_other) do
    {:error, "Unexpected response from the feedback service. Please try again."}
  end

  defp parse_status_response(%{"statuses" => statuses}, requested_id) when is_list(statuses) do
    case Enum.find(statuses, &(is_map(&1) and &1["id"] == requested_id)) do
      %{} = item ->
        {:ok,
         %{
           id: requested_id,
           acknowledged: item["acknowledged"] == true,
           acknowledged_at: safe_iso(item["acknowledged_at"]),
           acknowledgment_note: safe_note(item["acknowledgment_note"]),
           patchbay_thread_url: safe_patchbay_url(item["patchbay_thread_url"]),
           patchbay_posted_at: safe_iso(item["patchbay_posted_at"]),
           status: safe_status_label(item)
         }}

      nil ->
        {:error, "No feedback report matched that receipt ID and status token."}
    end
  end

  defp parse_status_response(_other, _requested_id) do
    {:error, "Could not read receipt status right now. Please try again."}
  end

  defp safe_receipt_id(id) when is_binary(id) do
    if Regex.match?(@receipt_id_re, id), do: id, else: nil
  end

  defp safe_receipt_id(_), do: nil

  defp safe_token(token) when is_binary(token) and byte_size(token) in 8..128, do: token
  defp safe_token(_), do: nil

  defp safe_iso(val) when is_binary(val) and byte_size(val) <= 40, do: val
  defp safe_iso(_), do: nil

  defp safe_note(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> String.slice(trimmed, 0, 500)
    end
  end

  defp safe_note(_), do: nil

  defp safe_patchbay_url(url) when is_binary(url) do
    if String.starts_with?(url, @patchbay_url_prefix) and String.length(url) <= 240,
      do: url,
      else: nil
  end

  defp safe_patchbay_url(_), do: nil

  defp safe_status_label(item) do
    cond do
      is_binary(safe_patchbay_url(item["patchbay_thread_url"])) -> "published"
      item["acknowledged"] == true -> "acknowledged"
      true -> "received"
    end
  end

  defp truncate(nil, _max), do: nil

  defp truncate(text, max) when is_binary(text) do
    clean = text |> String.replace(~r/\s+/, " ") |> String.trim()

    cond do
      clean == "" -> nil
      String.length(clean) <= max -> clean
      true -> String.slice(clean, 0, max - 1) <> "…"
    end
  end

  defp to_trimmed_string(v) when is_binary(v), do: String.trim(v)
  defp to_trimmed_string(_), do: ""

  defp submit_url, do: Keyword.get(config(), :submit_url, @default_submit_url)
  defp status_url, do: Keyword.get(config(), :status_url, @default_status_url)
  defp config, do: Application.get_env(:regents, __MODULE__, [])
end
