defmodule Regents.WorkerResilienceAuditTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Regents.Autolaunch.AuctionFinish
  alias Regents.Autolaunch.AuctionFinish.Finish
  alias Regents.Autolaunch.Stocks.StockCandidate.ListFeeds
  alias Regents.Keyfleet.Keys.KeyPicture
  alias Regents.Keyfleet.Notebooks.HubClient
  alias Regents.Patchbay.AnswerWatch.Ask
  alias Regents.Patchbay.Assist.Run
  alias Regents.Patchbay.Forum.{EscrowRevenuePush, EventSubscription, Report, Site, SiteCheck}
  alias Regents.Techtree.Watchdog.Host

  setup do
    {:ok, _} = Application.ensure_all_started(:req)
    old_req = Req.default_options()
    on_exit(fn -> Req.default_options(old_req) end)
    :ok
  end

  test "retryable AshOban triggers calling external APIs/RPCs suppress attempt-1 error logs" do
    expected = [
      {Report, :read_by_jev, false, true},
      {Report, :push_escrow_revenue, false, false},
      {Run, :forward_fee, false, true},
      {SiteCheck, :run, false, true},
      {Site, :take_picture, false, false},
      {Site, :refresh_picture, false, false},
      {EventSubscription, :deliver, false, true},
      {KeyPicture, :close_up, false, true},
      {KeyPicture, :small_card, false, true},
      {Host, :check_ownership, false, false},
      {Host, :reverify, false, false}
    ]

    for {resource, trigger_name, log_errors?, log_final_error?} <- expected do
      trigger =
        resource
        |> AshOban.Info.oban_triggers()
        |> Enum.find(&(&1.name == trigger_name))

      assert trigger != nil, "expected trigger #{inspect(resource)}.#{trigger_name}"

      assert trigger.log_errors? == log_errors?,
             "expected #{inspect(resource)}.#{trigger_name} log_errors? to be #{log_errors?}"

      assert trigger.log_final_error? == log_final_error?,
             "expected #{inspect(resource)}.#{trigger_name} log_final_error? to be #{log_final_error?}"
    end
  end

  test "HubClient.wait_while_away snoozes transient hub restarts and fails after cap" do
    err = {:error, {:hub, "http://hub.internal", {:status, 503}}}

    assert {:snooze, 300} = HubClient.wait_while_away(err, %Oban.Job{meta: %{}})
    assert {:snooze, 300} = HubClient.wait_while_away(err, %Oban.Job{meta: %{"snoozed" => 5}})
    assert ^err = HubClient.wait_while_away(err, %Oban.Job{meta: %{"snoozed" => 6}})

    refusal = {:error, {:hub, "http://hub.internal", {:status, 403}}}
    assert ^refusal = HubClient.wait_while_away(refusal, %Oban.Job{meta: %{}})
  end

  test "hourly Keyfleet hub readers retry transient hub refusals (e.g. JWKS fetch timeout 401)" do
    for worker <- [Regents.Keyfleet.Atlas.ReadHub, Regents.Keyfleet.Usage.ReadHub] do
      opts = worker.__opts__()
      assert opts[:queue] == :keyfleet_notebook_hubs
      assert is_integer(opts[:max_attempts]) and opts[:max_attempts] >= 3
      assert Keyword.has_key?(opts, :unique)
    end
  end

  test "AuctionFinish.Finish warns and keeps launch running on :chain_unavailable, fails with UnknownError otherwise" do
    [finish_trigger] = AshOban.Info.oban_triggers(AuctionFinish)
    assert finish_trigger.max_attempts == 1

    finish = %AuctionFinish{
      id: Ecto.UUID.generate(),
      launchpad: :base_memestock,
      chain_id: 8453,
      contract: "0x1111111111111111111111111111111111111111",
      launch_id: 7,
      auction: "0x2222222222222222222222222222222222222222",
      migration_block: 100,
      state: :running
    }

    changeset = Ash.Changeset.new(finish)

    {degraded, log} =
      with_log(fn ->
        Finish.handle_result(changeset, {:error, :chain_unavailable})
      end)

    assert %Ash.Changeset{valid?: true, errors: []} = degraded
    assert log =~ "auction finisher skipped base_memestock launch 7: chain unavailable"

    failed = Finish.handle_result(changeset, {:error, :execution_reverted})
    assert %Ash.Changeset{valid?: false, errors: [%Ash.Error.Unknown.UnknownError{}]} = failed
  end

  test "StockCandidate.ListFeeds honors Retry-After: 0 on 429 and succeeds on retry" do
    attempts = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        attempt = :counters.get(attempts, 1) + 1
        :counters.add(attempts, 1, 1)

        if attempt == 1 do
          conn
          |> Plug.Conn.put_resp_header("retry-after", "0")
          |> Plug.Conn.send_resp(429, "rate limited")
        else
          body =
            Jason.encode!([
              %{
                "name" => "Coinbase AAPL / USD",
                "proxyAddress" => "0x3333333333333333333333333333333333333333"
              }
            ])

          Plug.Conn.send_resp(conn, 200, body)
        end
      end
    )

    assert {:ok, %{"AAPL" => "0x3333333333333333333333333333333333333333"}} =
             ListFeeds.stock_feeds("feeds-ethereum-mainnet-base-1.json", :coinbase)

    assert :counters.get(attempts, 1) == 2
  end

  test "EscrowRevenuePush suppresses Logger.error on early retries and logs on final attempt" do
    old_escrow = Application.fetch_env(:regents, :escrow)
    Application.put_env(:regents, :escrow, [])

    on_exit(fn ->
      case old_escrow do
        {:ok, v} -> Application.put_env(:regents, :escrow, v)
        :error -> Application.delete_env(:regents, :escrow)
      end
    end)

    report = %Report{id: Ecto.UUID.generate(), escrow_status: :released}

    attempt_1_cs =
      %Ash.Changeset{
        data: report,
        context: %{ash_oban: %{job: %Oban.Job{attempt: 1, max_attempts: 5, meta: %{}}}}
      }

    {res1, log1} = with_log(fn -> EscrowRevenuePush.update(attempt_1_cs, [], %{}) end)
    assert {:error, :not_configured} = res1
    assert log1 == ""

    attempt_5_cs =
      %Ash.Changeset{
        data: report,
        context: %{ash_oban: %{job: %Oban.Job{attempt: 5, max_attempts: 5, meta: %{}}}}
      }

    {res5, log5} = with_log(fn -> EscrowRevenuePush.update(attempt_5_cs, [], %{}) end)
    assert {:error, :not_configured} = res5
    assert log5 =~ "Patchbay fee push failed on final attempt"
  end

  test "AnswerWatch.Ask parses Retry-After on 429, snoozes up to 5 times, then returns 429 error" do
    old_aw = Application.fetch_env(:regents, :answer_watch)

    Application.put_env(:regents, :answer_watch,
      openai_api_key: "test-key",
      chatgpt_url: "http://openai.test/v1/responses",
      chatgpt_model: "gpt-test",
      perplexity_url: "http://openrouter.test/v1/chat/completions",
      perplexity_model: "pplx-test"
    )

    on_exit(fn ->
      case old_aw do
        {:ok, v} -> Application.put_env(:regents, :answer_watch, v)
        :error -> Application.delete_env(:regents, :answer_watch)
      end
    end)

    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_resp_header("retry-after", "120")
        |> Plug.Conn.send_resp(429, "too many requests")
      end
    )

    assert {:error, {:rate_limited, 120}} = Ask.answer(:chatgpt, "test question")

    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_resp_header("retry-after", "9999")
        |> Plug.Conn.send_resp(429, "too many requests")
      end
    )

    assert {:error, {:rate_limited, 600}} = Ask.answer(:chatgpt, "test question")

    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_resp_header("retry-after", "bogus")
        |> Plug.Conn.send_resp(429, "too many requests")
      end
    )

    assert {:error, {:rate_limited, 60}} = Ask.answer(:chatgpt, "test question")

    {snoozed, log} =
      with_log(fn ->
        Ask.handle_rate_limit(:chatgpt, 120, %Oban.Job{meta: %{"snoozed" => 4}})
      end)

    assert {:snooze, 120} = snoozed
    assert log =~ "AnswerWatch chatgpt rate limited (429); snoozing 120s"

    assert {:error, {:http_status, 429}} =
             Ask.handle_rate_limit(:chatgpt, 120, %Oban.Job{meta: %{"snoozed" => 5}})
  end

  test "RegentHttp.retry_after_ms parses seconds, HTTP-dates, clamps, and ignores malformed values" do
    resp = fn headers -> %Req.Response{status: 429, headers: headers} end

    assert RegentHttp.retry_after_ms(resp.(%{})) == nil
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => ["0"]})) == 0
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => [" 15 "]})) == 15_000
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => ["999"]}), max_ms: 60_000) == 60_000
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => ["-5"]})) == nil
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => ["1.5"]})) == nil
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => ["not-a-date"]})) == nil

    past = "Wed, 21 Oct 2015 07:28:00 GMT"
    assert RegentHttp.retry_after_ms(resp.(%{"retry-after" => [past]})) == 0

    future =
      DateTime.utc_now()
      |> DateTime.add(30, :second)
      |> Calendar.strftime("%a, %d %b %Y %H:%M:%S GMT")

    future_ms = RegentHttp.retry_after_ms(resp.(%{"retry-after" => [future]}), max_ms: 60_000)
    assert is_integer(future_ms) and future_ms > 0 and future_ms <= 60_000
  end

  test "RegentHttp.transient_retry honors Retry-After, invokes on_rate_limit, and rejects non-transient errors" do
    parent = self()

    retry_fn =
      RegentHttp.transient_retry(
        base_ms: 1_000,
        max_ms: 10_000,
        on_rate_limit: fn delay -> send(parent, {:rate_limited, delay}) end
      )

    req0 = Req.new()
    req1 = Req.Request.put_private(req0, :req_retry_count, 1)

    assert {:delay, 4_000} ==
             retry_fn.(req0, %Req.Response{status: 429, headers: %{"retry-after" => ["4"]}})

    assert_received {:rate_limited, 4_000}

    assert {:delay, 2_000} == retry_fn.(req1, %Req.Response{status: 503, headers: %{}})
    assert_received {:rate_limited, 2_000}

    assert {:delay, 1_000} == retry_fn.(req0, %Req.Response{status: 502, headers: %{}})
    refute_received {:rate_limited, _}

    assert {:delay, 2_000} == retry_fn.(req1, %Req.TransportError{reason: :timeout})
    refute_received {:rate_limited, _}

    assert false == retry_fn.(req0, %Req.Response{status: 404, headers: %{}})
    assert false == retry_fn.(req0, %Req.TransportError{reason: :nxdomain})
  end
end
