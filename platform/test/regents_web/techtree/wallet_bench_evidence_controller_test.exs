defmodule RegentsWeb.Techtree.WalletBenchEvidenceControllerTest do
  use ExUnit.Case, async: false

  alias Regents.Techtree.WalletBench.{Catalog, Evidence}
  alias RegentsWeb.Techtree.{ResultsUnreadableError, WalletBenchEvidenceController}

  @attempt_id "bbf12a7d-193e-44be-be7e-1f8237a08ba9"

  setup do
    {:ok, _} = Application.ensure_all_started(:req)
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(RegentsWeb.Endpoint) do
      start_supervised!(RegentsWeb.Endpoint)
    end

    previous = Application.get_env(:regents, Evidence)

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(:regents, Evidence)
      else
        Application.put_env(:regents, Evidence, previous)
      end
    end)

    :ok
  end

  defp configure_evidence(plug) do
    Application.put_env(:regents, Evidence,
      endpoint: "https://evidence.test",
      bucket: "wb-bucket",
      region: "auto",
      access_key_id: "test-key",
      secret_access_key: "test-secret",
      req_options: [plug: plug]
    )
  end

  defp sample_attempt(state, files_map) do
    [harness_id | _] = Catalog.harness_ids()
    [wallet_id | _] = Catalog.wallet_ids()
    [test_id | _] = Catalog.tests()

    evidence =
      Map.new(files_map, fn {name, body} ->
        {name,
         %{
           "bytes" => byte_size(body),
           "sha256" => Base.encode16(:crypto.hash(:sha256, body), case: :lower)
         }}
      end)

    turn = %{
      attempt_id: @attempt_id,
      test: test_id,
      state: :judged,
      prompt: "test prompt",
      started_at: ~U[2026-12-09 00:00:00Z],
      ended_at: ~U[2026-12-09 00:01:00Z],
      wall_seconds: 60,
      model_spend_usd: 0.01,
      judge_cost_usd: 0.01,
      failure: nil,
      judgment: nil,
      checks: %{},
      evidence: evidence
    }

    attempt = %{
      id: @attempt_id,
      harness_id: harness_id,
      wallet_id: wallet_id,
      state: state,
      inserted_at: ~U[2026-12-09 00:00:00Z],
      failure: nil,
      machine: nil,
      agent_address: nil,
      model_spend_usd: 0.01,
      judge_cost_usd: 0.01,
      turns: [turn],
      payments: []
    }

    {attempt, Catalog.turn_name(test_id)}
  end

  test "fetches each evidence file once concurrently, verifies sha256/size, caches completed archives, and builds a valid zip" do
    files_map =
      Map.new(1..12, fn idx ->
        {"file_#{String.pad_leading(Integer.to_string(idx), 2, "0")}.txt",
         "recorded evidence body #{idx}\n"}
      end)

    {attempt, turn_name} = sample_attempt(:done, files_map)
    counter = :counters.new(1, [:atomics])

    configure_evidence(fn conn ->
      :counters.add(counter, 1, 1)
      file = conn.request_path |> String.split("/") |> List.last()
      body = Map.fetch!(files_map, file)
      Plug.Conn.send_resp(conn, 200, body)
    end)

    conn =
      Plug.Test.conn(:get, "/techtree/wallet-bench/#{@attempt_id}/results.zip")
      |> WalletBenchEvidenceController.send_results(attempt, [])

    assert conn.status == 200
    assert Plug.Conn.get_resp_header(conn, "cache-control") == ["public, max-age=3600"]
    assert :counters.get(counter, 1) == map_size(files_map)

    {:ok, entries} = :zip.unzip(conn.resp_body, [:memory])
    entry_map = Map.new(entries, fn {name, body} -> {to_string(name), body} end)

    folder = "wallet-test-bbf12a7d"
    assert Map.has_key?(entry_map, "#{folder}/results.json")

    for {file, body} <- files_map do
      assert entry_map["#{folder}/#{turn_name}/#{file}"] == body
    end
  end

  test "returns 503 before streaming 200 when evidence storage returns 503" do
    {attempt, _turn_name} = sample_attempt(:done, %{"a.txt" => "hello", "b.txt" => "world"})

    configure_evidence(fn conn ->
      Plug.Conn.send_resp(conn, 503, "storage busy")
    end)

    conn =
      Plug.Test.conn(:get, "/techtree/wallet-bench/#{@attempt_id}/results.zip")
      |> WalletBenchEvidenceController.send_results(attempt, [])

    assert conn.status == 503
    assert Plug.Conn.get_resp_header(conn, "retry-after") == ["30"]
  end

  test "raises ResultsUnreadableError before streaming 200 on sha256 mismatch" do
    {attempt, _turn_name} = sample_attempt(:done, %{"a.txt" => "expected"})

    configure_evidence(fn conn ->
      Plug.Conn.send_resp(conn, 200, "tampered")
    end)

    assert_raise ResultsUnreadableError, fn ->
      Plug.Test.conn(:get, "/techtree/wallet-bench/#{@attempt_id}/results.zip")
      |> WalletBenchEvidenceController.send_results(attempt, [])
    end
  end

  test "does not set long public cache-control on non-terminal attempts" do
    {attempt, _turn_name} = sample_attempt(:testing, %{"a.txt" => "in-progress"})

    configure_evidence(fn conn ->
      Plug.Conn.send_resp(conn, 200, "in-progress")
    end)

    conn =
      Plug.Test.conn(:get, "/techtree/wallet-bench/#{@attempt_id}/results.zip")
      |> WalletBenchEvidenceController.send_results(attempt, [])

    assert conn.status == 200

    assert Plug.Conn.get_resp_header(conn, "cache-control") == [
             "max-age=0, private, must-revalidate"
           ]
  end

  test "robots.txt disallows crawling results.zip archives" do
    assert RegentsWeb.PublicDocuments.robots_txt() =~
             "Disallow: /techtree/wallet-bench/*/results.zip"
  end
end
