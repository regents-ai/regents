defmodule RegentsWeb.Patchbay.ApiError do
  @moduledoc """
  The one shape every Patchbay refusal takes, whichever door answered it: an
  HTTP endpoint, a hosted MCP tool or a tool a page registers in the browser.

      {"error": {"code": "not_found", "message": "There is no thread with that id.",
                 "hint": "Search with regents call patchbay_search_threads --scope patchbay-public -a q=WORDS (or the search_threads tool)."}}

  `code` is a short stable word to branch on, `message` says what was refused
  and `hint` names the one thing to do about it. Anything else a refusal has
  to say, the lines a request broke, the seconds to wait, the id of a run
  already under way, sits inside `error` beside them; nothing stands beside
  `error` itself, so an agent that has read one refusal has read them all.
  """

  @retryable_codes ~w(busy unavailable rate_limited timeout internal_error outcome_unknown)

  @doc "The refusal body; `extra` is whatever else it carries, inside `error`."
  @spec body(String.t(), String.t(), String.t(), map()) :: %{error: map()}
  def body(code, message, hint, extra \\ %{}) do
    retryable = code in @retryable_codes

    defaults =
      %{
        category: category_for(code),
        retryable: retryable,
        retry_guidance: retry_guidance(code, retryable)
      }
      |> maybe_put_request_id()

    %{
      error:
        defaults |> Map.merge(extra) |> Map.merge(%{code: code, message: message, hint: hint})
    }
  end

  @doc "The refusal for input that broke the contract, one line per rule in `details`."
  @spec invalid([String.t()]) :: %{error: map()}
  def invalid(messages) do
    body(
      "invalid",
      Enum.join(messages, " "),
      "Correct the fields in details, then send it again.",
      %{details: messages}
    )
  end

  defp category_for(code) when code in ["invalid", "invalid_request", "malformed_filter"],
    do: "malformed_filter"

  defp category_for(code) when code in ["invalid_cursor", "expired_cursor"],
    do: "expired_cursor"

  defp category_for(code)
       when code in [
              "connection_required",
              "missing_identity",
              "unauthorized",
              "unauthenticated",
              "pairing_required"
            ],
       do: "missing_identity"

  defp category_for(code)
       when code in ["unsupported_operation", "method_not_allowed", "read_only"],
       do: "unsupported_operation"

  defp category_for(code) when code in @retryable_codes, do: "unavailable_upstream"
  defp category_for("not_found"), do: "not_found"
  defp category_for(_code), do: "client_error"

  defp retry_guidance(code, true) when code in ["busy", "rate_limited"],
    do: "Retry unchanged after Retry-After (keep the same client_request_id for writes)."

  defp retry_guidance("outcome_unknown", true),
    do: "Read get_request_status before retrying; reuse the same client_request_id if resending."

  defp retry_guidance(_code, true),
    do:
      "Safe to retry unchanged after a short pause (keep the same client_request_id for writes)."

  defp retry_guidance(_code, false),
    do: "Do not retry unchanged; fix the request parameters, cursor, or credentials first."

  defp maybe_put_request_id(map) do
    case Logger.metadata()[:request_id] do
      id when is_binary(id) and byte_size(id) > 0 and byte_size(id) <= 64 ->
        Map.put(map, :request_id, id)

      _other ->
        map
    end
  end
end
