defmodule RegentsWeb.Autolaunch.UnfetchedBodyParamsTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias Regents.Account.Actors.Agent
  alias Regents.Autolaunch.AgentDrafts
  alias RegentsWeb.Autolaunch.{AgentAnswer, CoveredCallsAnswer, Refusal, TradeAnswer}
  alias RegentsWeb.Endpoint

  @unfetched %Plug.Conn.Unfetched{aspect: :body_params}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  setup do
    previous = Application.fetch_env(:regents, :prelaunch_read_only)
    Application.put_env(:regents, :prelaunch_read_only, false)

    on_exit(fn ->
      case previous do
        {:ok, v} -> Application.put_env(:regents, :prelaunch_read_only, v)
        :error -> Application.delete_env(:regents, :prelaunch_read_only)
      end
    end)

    :ok
  end

  test "POST /api/v1/autolaunch/trade/steps with unparsed Content-Type returns 422 invalid_request" do
    conn =
      conn(:post, "/api/v1/autolaunch/trade/steps", "raw-text-body")
      |> Plug.Conn.put_req_header("content-type", "text/plain")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.body_params == @unfetched
    assert conn.status == 422
    assert %{"error" => %{"code" => "invalid_request"}} = Jason.decode!(conn.resp_body)
  end

  test "POST /api/v1/autolaunch/covered-calls/:symbol/quote with unparsed Content-Type returns 422 invalid_request" do
    conn =
      conn(:post, "/api/v1/autolaunch/covered-calls/AMZNc/quote", "raw-text-body")
      |> Plug.Conn.put_req_header("content-type", "text/plain")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.body_params == @unfetched
    assert conn.status == 422
    assert %{"error" => %{"code" => "invalid_request"}} = Jason.decode!(conn.resp_body)
  end

  test "Autolaunch answer and draft parsers reject Plug.Conn.Unfetched structs cleanly" do
    assert {:error, %Refusal{status: :unprocessable_entity, code: "invalid_request"}} =
             TradeAnswer.prepare(@unfetched, %{role: :public})

    assert {:error, %Refusal{status: :unprocessable_entity, code: "invalid_request"}} =
             TradeAnswer.quote(@unfetched)

    assert {:error, %Refusal{status: :unprocessable_entity, code: "invalid_request"}} =
             TradeAnswer.spreads(@unfetched)

    assert {:error, %Refusal{status: :unprocessable_entity, code: "invalid_request"}} =
             TradeAnswer.plan(@unfetched)

    assert :error = CoveredCallsAnswer.quote_input(@unfetched)
    assert :error = AgentAnswer.input(:bid, :prepare, @unfetched)

    actor = %Agent{
      human_account_id: 1,
      wallet_address: "0x1111111111111111111111111111111111111111",
      chain_id: 8453,
      verification_method: :siwa,
      audience: "regents"
    }

    assert {:error, :invalid_draft} = AgentDrafts.save("launch", @unfetched, actor)
  end
end
