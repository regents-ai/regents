defmodule Regents.Patchbay.AnswerWatch.Ask do
  @moduledoc """
  The weekly answer check's one job, in two shapes.

  Every Monday at 06:00 UTC the schedule starts it with no arguments, and it
  queues one ask for each tracked question (`Regents.Patchbay.AnswerWatch.Questions`)
  and each engine. Each ask puts one question to one engine, with web search
  on, and writes the answer down (`Regents.Patchbay.AnswerWatch.Answer`) with the
  addresses it cites and whether it links or names Regents.Patchbay.

  Starting the week twice asks nothing twice: an ask is unique while it
  waits, and an answer already recorded for that week is never asked for
  again, so a retry or a second start pays once. A question no longer
  tracked, an engine whose key this deployment lacks, or an upstream
  billing/spend-limit refusal (HTTP 402 or spend-limit 400) ends the ask for
  good without burning retries; any other failure is tried again.

  ChatGPT is asked through OpenAI's Responses API with its web search tool;
  Perplexity through OpenRouter's chat completions, which hands back
  Perplexity's sources as URL citations on the message. Where each is and
  which model answers are set in `config :regents, :answer_watch`; the keys
  come from `config/runtime.exs`. The request carries a key, so what went
  wrong is reduced to a status or a reason before anything is returned.
  """

  use Oban.Worker, queue: :patchbay_answer_watch, max_attempts: 3

  require Ash.Query
  require Logger

  alias Regents.Patchbay.AnswerWatch
  alias Regents.Patchbay.AnswerWatch.{Answer, Questions}

  @engines %{"chatgpt" => :chatgpt, "perplexity" => :perplexity}
  @receive_timeout_ms 120_000
  @default_rate_limit_wait_s 60
  @max_rate_limit_wait_s 600
  @max_rate_limit_snoozes 5
  # Each ask, not the week's start, is one of a kind while it waits.
  @unique [keys: [:week, :engine, :question], period: :infinity, states: :incomplete]

  @impl Oban.Worker
  def perform(
        %Oban.Job{args: %{"week" => week, "engine" => engine, "question" => question}} = job
      ) do
    week = Date.from_iso8601!(week)
    engine = Map.fetch!(@engines, engine)

    case Questions.find(question) do
      nil ->
        {:cancel, :no_longer_tracked}

      tracked ->
        if recorded?(week, engine, question), do: :ok, else: ask(week, engine, tracked, job)
    end
  end

  def perform(%Oban.Job{args: args}) when args == %{} do
    week = Date.utc_today() |> Date.beginning_of_week() |> Date.to_iso8601()

    for %{question: question} <- Questions.all(), engine <- Map.keys(@engines) do
      Oban.insert!(new(%{week: week, engine: engine, question: question}, unique: @unique))
    end

    :ok
  end

  defp ask(week, engine, tracked, job) do
    case answer(engine, tracked.question) do
      {:ok, answered} ->
        tracked
        |> Map.merge(answered)
        |> Map.merge(%{
          week: week,
          engine: engine,
          patchbay_cited: Enum.any?(answered.cited_urls, &patchbay_address?/1),
          patchbay_mentioned: Regex.match?(~r/\bpatchbay\b/i, answered.answer)
        })
        # Patchbay's own record of what the engine answered.
        |> AnswerWatch.record_answer!(authorize?: false)

        :ok

      {:error, reason} ->
        handle_failure(engine, reason, job)
    end
  end

  @doc false
  def handle_failure(_engine, :api_key_missing, _job), do: {:cancel, :api_key_missing}

  def handle_failure(engine, {:billing_limit, status, message}, _job) do
    Logger.warning(
      "AnswerWatch #{engine} refused by upstream billing/spend limit (HTTP #{status}): #{message}"
    )

    {:cancel, {:billing_limit, status}}
  end

  def handle_failure(engine, {:rate_limited, wait_s}, job),
    do: handle_rate_limit(engine, wait_s, job)

  def handle_failure(_engine, reason, _job), do: {:error, reason}

  @doc false
  def handle_rate_limit(engine, wait_s, %Oban.Job{meta: meta}) do
    if Map.get(meta, "snoozed", 0) < @max_rate_limit_snoozes do
      Logger.warning("AnswerWatch #{engine} rate limited (429); snoozing #{wait_s}s")
      {:snooze, wait_s}
    else
      {:error, {:http_status, 429}}
    end
  end

  defp recorded?(week, engine, question) do
    Answer
    |> Ash.Query.filter(week == ^week and engine == ^engine and question == ^question)
    # Patchbay's own records.
    |> Ash.exists?(authorize?: false)
  end

  defp patchbay_address?(url) do
    host = URI.parse(url).host || ""
    host == "patchbay.help" or String.ends_with?(host, ".patchbay.help")
  end

  # The answer's words, the addresses it cites and the model that answered.
  @doc false
  def answer(:chatgpt, question) do
    with {:ok, key} <- key(:openai_api_key, settings()),
         {:ok, body} <-
           post(settings()[:chatgpt_url], key, %{
             model: settings()[:chatgpt_model],
             input: question,
             tools: [%{type: "web_search"}]
           }) do
      chatgpt_answer(body)
    end
  end

  def answer(:perplexity, question) do
    with {:ok, key} <- key(:api_key, Application.fetch_env!(:regents, :openrouter)),
         {:ok, body} <-
           post(settings()[:perplexity_url], key, %{
             model: settings()[:perplexity_model],
             messages: [%{role: "user", content: question}]
           }) do
      perplexity_answer(body)
    end
  end

  # The answer is the text of every message the model wrote; its sources are
  # the URL citations on that text.
  defp chatgpt_answer(%{"model" => model, "output" => output}) when is_list(output) do
    texts =
      for %{"type" => "message", "content" => content} <- output,
          %{"type" => "output_text"} = text <- content,
          do: text

    case texts do
      [] ->
        {:error, :unexpected_answer}

      texts ->
        {:ok,
         %{
           model: model,
           answer: Enum.map_join(texts, "\n\n", & &1["text"]),
           cited_urls: texts |> Enum.flat_map(&(&1["annotations"] || [])) |> urls()
         }}
    end
  end

  defp chatgpt_answer(_body), do: {:error, :unexpected_answer}

  defp perplexity_answer(%{
         "model" => model,
         "choices" => [%{"message" => %{"content" => answer} = message} | _]
       })
       when is_binary(answer) do
    cited = for %{"url_citation" => citation} <- message["annotations"] || [], do: citation
    {:ok, %{model: model, answer: answer, cited_urls: urls(cited)}}
  end

  defp perplexity_answer(_body), do: {:error, :unexpected_answer}

  defp urls(citations) do
    citations
    |> Enum.flat_map(fn
      %{"url" => url} when is_binary(url) -> [url]
      _other -> []
    end)
    |> Enum.uniq()
  end

  defp post(url, key, payload) do
    options =
      [
        json: payload,
        headers: [{"authorization", "Bearer " <> key}],
        receive_timeout: @receive_timeout_ms,
        retry: false
      ]

    case RegentHttp.post(url, options) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        {:ok, body}

      {:ok, %Req.Response{status: 200}} ->
        {:error, :unexpected_answer}

      {:ok, %Req.Response{status: 429} = response} ->
        {:error, {:rate_limited, retry_after_s(response)}}

      {:ok, %Req.Response{status: 402, body: body}} ->
        billing_response(402, body)

      {:ok, %Req.Response{status: 400, body: body}} ->
        billing_response(400, body)

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http_status, status}}

      {:error, %{reason: reason}} ->
        {:error, reason}

      {:error, _other} ->
        {:error, :request_failed}
    end
  end

  defp billing_response(402, body) do
    {:error, {:billing_limit, 402, extract_error_message(body) || "payment required"}}
  end

  defp billing_response(400, body) do
    message = extract_error_message(body)

    if billing_limit_message?(message) do
      {:error, {:billing_limit, 400, message}}
    else
      {:error, {:http_status, 400}}
    end
  end

  defp extract_error_message(%{"error" => %{"message" => message}}) when is_binary(message),
    do: sanitize_upstream_message(message)

  defp extract_error_message(%{"message" => message}) when is_binary(message),
    do: sanitize_upstream_message(message)

  defp extract_error_message(_body), do: nil

  defp sanitize_upstream_message(message) do
    message
    |> String.trim()
    |> String.replace(~r/(Bearer\s+\S+|sk-[A-Za-z0-9_-]+)/i, "[REDACTED]")
    |> String.slice(0, 240)
  end

  defp billing_limit_message?(message) when is_binary(message) do
    Regex.match?(
      ~r/spend limit|insufficient credits|credit limit|quota exceeded|payment required|billing/i,
      message
    )
  end

  defp billing_limit_message?(_), do: false

  defp retry_after_s(response) do
    case RegentHttp.retry_after_ms(response, max_ms: :timer.seconds(@max_rate_limit_wait_s)) do
      ms when is_integer(ms) and ms > 0 -> max(div(ms + 999, 1_000), 1)
      _absent_or_zero -> @default_rate_limit_wait_s
    end
  end

  defp key(name, settings) do
    case Keyword.get(settings, name) do
      key when key in [nil, ""] -> {:error, :api_key_missing}
      key -> {:ok, key}
    end
  end

  defp settings, do: Application.fetch_env!(:regents, :answer_watch)
end
