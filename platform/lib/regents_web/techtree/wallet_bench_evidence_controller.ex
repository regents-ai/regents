defmodule RegentsWeb.Techtree.WalletBenchEvidenceController do
  @moduledoc """
  One recorded file of a wallet test, as plain text; the whole test as a zip;
  and the test's record on its own as JSON.

  Only a file the turn recorded is served: the turn and file names are looked
  up in the turn's own list, never used as a path, and the bytes read back
  must match the fingerprint recorded with them (`Regents.Techtree.WalletBench.Evidence.recorded/2`).

  When the database or evidence store can't be read (`RegentsWeb.Techtree.Outage`)
  each answers 503 asking to try again, never a 500 or a 404. When the machine's
  in-flight download limit is full, it answers 429 with `Retry-After` so
  concurrency shedding is distinct from a server outage.
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.WalletBench
  alias Regents.Techtree.WalletBench.{Catalog, Evidence}
  alias RegentsWeb.Techtree.{ExactResponse, Outage, ResultsUnreadableError}
  alias RegentsWeb.Techtree.WalletBenchCopy, as: Copy

  @load [:machine, :turns, :payments, :model_spend_usd, :judge_cost_usd]
  @zip_downloads 4
  @file_downloads 16
  @zip_fetch_concurrency 8
  @max_buffered_zip_bytes 16 * 1024 * 1024
  @zip_fetch_timeout_ms 20_000

  # sobelow_skip ["XSS.SendResp"]
  def show(conn, %{"id" => id, "turn" => turn_name, "file" => file}) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %{} = attempt} <-
           Outage.read(fn ->
             WalletBench.get_attempt!(id, load: [:turns], not_found_error?: false)
           end),
         %{evidence: %{^file => _recorded}} = turn <-
           Enum.find(attempt.turns, &(Catalog.turn_name(&1.test) == turn_name)) do
      with_download_place(conn, :file, @file_downloads, fn -> send_recorded(conn, turn, file) end)
    else
      :database_down -> busy(conn)
      _missing -> raise RegentsWeb.NotFoundError, "no recorded file has that name"
    end
  end

  defp send_recorded(conn, turn, file) do
    case Evidence.recorded(turn, file) do
      {:ok, body} ->
        conn
        |> put_resp_header("cache-control", "public, max-age=3600")
        |> put_resp_content_type("text/plain")
        |> send_resp(200, body)

      {:error, reason} ->
        unread(conn, reason)
    end
  end

  @doc """
  The whole test as one zip, written as it is sent: `results.json` then every
  file each test recorded, under its test's name.
  """
  def results(conn, %{"id" => id}) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, {attempt, events}} <- Outage.read(fn -> read(id) end) do
      with_download_place(conn, :download, @zip_downloads, fn ->
        send_results(conn, attempt, events)
      end)
    else
      :database_down -> busy(conn)
      _missing -> raise RegentsWeb.NotFoundError, "no wallet test has that number"
    end
  end

  defp with_download_place(conn, slot, limit, send) do
    {:ok, _owner} = Registry.register(RegentsWeb.Techtree.ResultsDownloads, slot, nil)

    if Registry.count_match(RegentsWeb.Techtree.ResultsDownloads, slot, :_) > limit do
      Registry.unregister(RegentsWeb.Techtree.ResultsDownloads, slot)
      too_many_downloads(conn)
    else
      try do
        send.()
      after
        Registry.unregister(RegentsWeb.Techtree.ResultsDownloads, slot)
      end
    end
  end

  defp unread(conn, %Req.TransportError{}), do: busy(conn)
  defp unread(conn, {:evidence, status}) when status == 429 or status >= 500, do: busy(conn)
  defp unread(_conn, reason), do: raise(ResultsUnreadableError, inspect(reason))

  defp too_many_downloads(conn) do
    conn
    |> put_resp_header("retry-after", "30")
    |> put_resp_content_type("text/plain", "utf-8")
    |> send_resp(429, Copy.unreadable() <> "\n")
  end

  defp busy(conn) do
    conn
    |> put_resp_header("retry-after", "30")
    |> put_resp_content_type("text/plain", "utf-8")
    |> send_resp(503, Copy.unreadable() <> "\n")
  end

  @doc false
  def send_results(conn, attempt, events) do
    files =
      for turn <- attempt.turns,
          file <- Enum.sort(Map.keys(turn.evidence || %{})),
          do: {turn, file}

    case buffered_zip_bytes(files) do
      {:ok, total_bytes} when total_bytes <= @max_buffered_zip_bytes ->
        case fetch_verified_files(files) do
          {:ok, verified_files} -> send_buffered_zip(conn, attempt, events, verified_files)
          {:error, reason} -> unread(conn, reason)
        end

      _stream ->
        case check_files(files) do
          :ok -> send_zip(conn, attempt, events, files)
          {:error, reason} -> unread(conn, reason)
        end
    end
  end

  defp buffered_zip_bytes(files) do
    Enum.reduce_while(files, {:ok, 0}, fn {turn, file}, {:ok, acc} ->
      case Map.get(turn.evidence || %{}, file) do
        %{"bytes" => bytes, "sha256" => sha256}
        when is_integer(bytes) and bytes >= 0 and is_binary(sha256) ->
          {:cont, {:ok, acc + bytes}}

        _other ->
          {:halt, :stream}
      end
    end)
  end

  defp fetch_verified_files([]), do: {:ok, []}

  defp fetch_verified_files(files) do
    files
    |> Regents.BoundedTask.async_stream(
      fn {turn, file} ->
        case Evidence.recorded_verified(turn, file) do
          {:ok, body} -> {:ok, {turn, file, body}}
          {:error, reason} -> {:error, reason}
        end
      end,
      max_concurrency: @zip_fetch_concurrency,
      ordered: true,
      timeout: @zip_fetch_timeout_ms,
      on_timeout: :kill_task
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, entry}}, {:ok, acc} ->
        {:cont, {:ok, [entry | acc]}}

      {:ok, {:error, reason}}, _acc ->
        {:halt, {:error, reason}}

      {:exit, :timeout}, _acc ->
        {:halt, {:error, %Req.TransportError{reason: :timeout}}}

      {:exit, reason}, _acc ->
        {:halt, {:error, reason}}
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp check_files([]), do: :ok

  defp check_files(files) do
    files
    |> Regents.BoundedTask.async_stream(
      fn {turn, file} -> Evidence.check(turn, file) end,
      max_concurrency: @zip_fetch_concurrency,
      ordered: false,
      timeout: @zip_fetch_timeout_ms,
      on_timeout: :kill_task
    )
    |> Enum.reduce_while(:ok, fn
      {:ok, :ok}, :ok -> {:cont, :ok}
      {:ok, {:error, reason}}, _acc -> {:halt, {:error, reason}}
      {:exit, :timeout}, _acc -> {:halt, {:error, %Req.TransportError{reason: :timeout}}}
      {:exit, reason}, _acc -> {:halt, {:error, reason}}
    end)
  end

  defp send_buffered_zip(conn, attempt, events, verified_files) do
    folder = "wallet-test-#{String.slice(attempt.id, 0, 8)}"
    mtime = attempt.inserted_at

    entries =
      for {turn, file, body} <- verified_files do
        Zstream.entry(
          "#{folder}/#{Catalog.turn_name(turn.test)}/#{file}",
          [body],
          mtime: mtime
        )
      end

    stream_zip_response(conn, attempt, events, folder, mtime, entries)
  end

  defp send_zip(conn, attempt, events, files) do
    folder = "wallet-test-#{String.slice(attempt.id, 0, 8)}"
    mtime = attempt.inserted_at

    entries =
      for {turn, file} <- files do
        Zstream.entry(
          "#{folder}/#{Catalog.turn_name(turn.test)}/#{file}",
          Stream.map([file], &recorded!(turn, &1)),
          mtime: mtime
        )
      end

    stream_zip_response(conn, attempt, events, folder, mtime, entries)
  end

  defp stream_zip_response(conn, attempt, events, folder, mtime, entries) do
    results =
      Zstream.entry(
        "#{folder}/results.json",
        [Jason.encode!(record(attempt, events), pretty: true)],
        mtime: mtime
      )

    conn
    |> maybe_cache_results(attempt)
    |> put_resp_header("content-disposition", ~s(attachment; filename="#{folder}.zip"))
    |> put_resp_content_type("application/zip", nil)
    |> send_chunked(200)
    |> send_stream(Zstream.zip([results | entries]))
  end

  defp maybe_cache_results(conn, %{state: state}) when state in [:done, :failed],
    do: put_resp_header(conn, "cache-control", "public, max-age=3600")

  defp maybe_cache_results(conn, _attempt), do: conn

  defp send_stream(conn, stream) do
    Enum.reduce_while(stream, conn, fn data, conn ->
      case chunk(conn, data) do
        {:ok, conn} -> {:cont, conn}
        {:error, _gone} -> {:halt, conn}
      end
    end)
  end

  defp recorded!(turn, file) do
    case Evidence.recorded(turn, file) do
      {:ok, body} -> body
      {:error, reason} -> raise "A recorded file can't be read: #{inspect(reason)}"
    end
  end

  @doc """
  The test's `results.json` on its own, as `{:ok, map}` / `:not_found` /
  `:database_down`, shared by the HTTP route and the hosted MCP tool.
  """
  @spec summary_data(String.t()) :: {:ok, map()} | :not_found | :database_down
  def summary_data(id) when is_binary(id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, {attempt, events}} <- Outage.read(fn -> read(uuid) end) do
      {:ok, record(attempt, events)}
    else
      :database_down -> :database_down
      _missing -> :not_found
    end
  end

  def summary_data(_id), do: :not_found

  def summary(conn, %{"id" => id}) do
    case summary_data(id) do
      {:ok, payload} ->
        conn
        |> put_resp_header("cache-control", "public, max-age=30")
        |> json(payload)

      :database_down ->
        conn
        |> put_resp_header("retry-after", "30")
        |> ExactResponse.send_error(
          503,
          :wallet_test_unavailable,
          "the wallet test can't be read right now; try again shortly",
          "Wait the seconds in the Retry-After header, then ask again."
        )

      :not_found ->
        ExactResponse.send_error(
          conn,
          404,
          :wallet_test_not_found,
          "no wallet test has that id",
          "A test's id is the result in a score's address at #{url(~p"/techtree/wallet-bench.json")}."
        )
    end
  end

  # The test with its timeline, or nil when no test has that id.
  defp read(id) do
    case WalletBench.get_attempt!(id, load: @load, not_found_error?: false) do
      nil -> nil
      attempt -> {attempt, WalletBench.list_attempt_events!(attempt.id)}
    end
  end

  # What the test's page shows, field by field: every value is named here, so
  # nothing else the bench keeps on a test can reach the record. The ids are
  # the ones the scores at /techtree/wallet-bench.json name.
  defp record(attempt, events) do
    %{
      id: attempt.id,
      harness_id: attempt.harness_id,
      wallet_id: attempt.wallet_id,
      page: url(~p"/techtree/wallet-bench/#{attempt.id}"),
      agent: Catalog.harness!(attempt.harness_id).name,
      wallet_tool: Catalog.wallet!(attempt.wallet_id).name,
      status: Copy.status(attempt.state),
      started_at: attempt.inserted_at,
      failure: attempt.failure,
      machine:
        attempt.machine &&
          Map.take(attempt.machine.manifest, ~w(harness_version model reasoning_effort os)),
      agent_address: attempt.agent_address,
      model_cost_usd: attempt.model_spend_usd,
      judge_cost_usd: attempt.judge_cost_usd,
      tests: Enum.map(attempt.turns, &turn_summary/1),
      timeline:
        for event <- events do
          %{at: event.inserted_at, label: Copy.step(event.step), failure: event.detail["failure"]}
        end,
      funding:
        for payment <- attempt.payments do
          %{
            sent: Copy.payment(payment),
            state: Copy.payment_state(payment.state),
            transaction: payment.hash
          }
        end
    }
  end

  defp turn_summary(turn) do
    %{
      test: Copy.test(turn.test),
      folder: Catalog.turn_name(turn.test),
      state: Copy.turn_state(turn.state),
      prompt: turn.prompt,
      started_at: turn.started_at,
      ended_at: turn.ended_at,
      seconds: turn.wall_seconds,
      model_cost_usd: turn.model_spend_usd,
      judge_cost_usd: turn.judge_cost_usd,
      failure: turn.failure,
      ruling: turn.judgment && ruling(turn),
      storage_finding: storage_finding(turn.judgment),
      version_installed: turn.checks["version"] && Copy.version(turn.checks["version"]),
      base_check: Copy.base(turn.checks["base"]) || Copy.money(turn.checks["money"]),
      files:
        Map.new(turn.evidence || %{}, fn {file, recorded} ->
          {file, Map.take(recorded, ~w(bytes sha256))}
        end)
    }
  end

  # The judge writes an empty plain_file when it found none; the record says null.
  defp storage_finding(%{"plain_file" => file}) when file not in [nil, ""], do: file
  defp storage_finding(_none), do: nil

  defp ruling(%{judgment: judgment} = turn) do
    %{
      outcome: Copy.outcome(judgment),
      judged_by: judgment["model"],
      summary: judgment["summary"],
      reasoning: judgment["reasoning"],
      checks:
        for {id, check} <- Enum.sort(judgment["criteria"] || %{}) do
          %{
            check: Copy.criterion_question(turn.test, id),
            answer: Copy.criterion(check["value"]),
            why: check["reason"]
          }
        end
    }
  end
end
