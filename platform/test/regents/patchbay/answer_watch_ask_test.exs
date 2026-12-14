defmodule Regents.Patchbay.AnswerWatch.AskTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Regents.Patchbay.AnswerWatch.{Ask, Questions}

  setup do
    original_answer_watch = Application.get_env(:regents, :answer_watch)
    original_openrouter = Application.get_env(:regents, :openrouter)
    original_req_options = Req.default_options()

    Application.put_env(
      :regents,
      :answer_watch,
      Keyword.merge(original_answer_watch || [],
        chatgpt_url: "https://api.openai.test/v1/responses",
        chatgpt_model: "gpt-test",
        perplexity_url: "https://openrouter.test/api/v1/chat/completions",
        perplexity_model: "perplexity/sonar",
        openai_api_key: "test-openai-key"
      )
    )

    Application.put_env(:regents, :openrouter, api_key: "test-openrouter-key")

    on_exit(fn ->
      Req.default_options(original_req_options)

      if original_answer_watch,
        do: Application.put_env(:regents, :answer_watch, original_answer_watch),
        else: Application.delete_env(:regents, :answer_watch)

      if original_openrouter,
        do: Application.put_env(:regents, :openrouter, original_openrouter),
        else: Application.delete_env(:regents, :openrouter)
    end)

    tracked = hd(Questions.all())
    {:ok, tracked: tracked}
  end

  test "cancels cleanly on OpenRouter HTTP 400 spend-limit paid-tool refusal", %{tracked: tracked} do
    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_status(400)
        |> Req.Test.json(%{
          "error" => %{
            "code" => 400,
            "message" =>
              "This API key's spend limit does not cover another paid tool call in this request."
          }
        })
      end
    )

    assert {:error, {:billing_limit, 400, message}} = Ask.answer(:perplexity, tracked.question)
    assert message =~ "spend limit does not cover another paid tool call"

    job = %Oban.Job{args: %{}, meta: %{}}

    log =
      capture_log(fn ->
        assert {:cancel, {:billing_limit, 400}} =
                 Ask.handle_failure(:perplexity, {:billing_limit, 400, message}, job)
      end)

    assert log =~ "AnswerWatch perplexity refused by upstream billing/spend limit (HTTP 400)"
    assert log =~ "spend limit does not cover another paid tool call"
  end

  test "cancels cleanly on HTTP 402 payment required", %{tracked: tracked} do
    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_status(402)
        |> Req.Test.json(%{"error" => %{"message" => "Insufficient credits"}})
      end
    )

    assert {:error, {:billing_limit, 402, "Insufficient credits"}} =
             Ask.answer(:perplexity, tracked.question)

    log =
      capture_log(fn ->
        assert {:cancel, {:billing_limit, 402}} =
                 Ask.handle_failure(
                   :perplexity,
                   {:billing_limit, 402, "Insufficient credits"},
                   %Oban.Job{args: %{}, meta: %{}}
                 )
      end)

    assert log =~ "HTTP 402"
    assert log =~ "Insufficient credits"
  end

  test "keeps retrying non-billing HTTP 400 errors", %{tracked: tracked} do
    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_status(400)
        |> Req.Test.json(%{"error" => %{"message" => "Invalid model parameter"}})
      end
    )

    assert {:error, {:http_status, 400}} = Ask.answer(:perplexity, tracked.question)

    assert {:error, {:http_status, 400}} =
             Ask.handle_failure(:perplexity, {:http_status, 400}, %Oban.Job{args: %{}, meta: %{}})
  end

  test "redacts any accidental key-like token echoed in upstream billing message", %{
    tracked: tracked
  } do
    Req.default_options(
      plug: fn conn ->
        conn
        |> Plug.Conn.put_status(402)
        |> Req.Test.json(%{
          "error" => %{"message" => "Spend limit hit for sk-or-v1-secret123456"}
        })
      end
    )

    assert {:error, {:billing_limit, 402, message}} = Ask.answer(:perplexity, tracked.question)
    assert message =~ "[REDACTED]"
    refute message =~ "sk-or-v1-secret123456"
  end
end
