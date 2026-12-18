defmodule RegentsWeb.Autolaunch.Refusal do
  @moduledoc false
  use Splode.Error, fields: [:status, :code, :message, :hint], class: :unknown

  def new(status, code, message, hint \\ nil),
    do: exception(status: status, code: code, message: message, hint: hint)

  def message(%{code: code, message: message}), do: "#{code}: #{message}"
end

defmodule RegentsWeb.Autolaunch.ApiError do
  @moduledoc false
  import Plug.Conn, only: [put_status: 2]
  import Phoenix.Controller, only: [json: 2]
  alias RegentsWeb.Autolaunch.{PublicDocuments, Refusal}

  def send(conn, status, code, message, hint \\ nil),
    do: conn |> put_status(status) |> json(body(code, message, hint))

  def answer(conn, {:ok, body}), do: json(conn, body)

  def answer(conn, {:error, %Refusal{status: status, code: code, message: message, hint: hint}}),
    do: send(conn, status, code, message, hint)

  def data({:ok, %{data: data}}), do: {:ok, data}
  def data({:error, %Refusal{}} = refused), do: refused

  def body(code, message, next_step \\ nil),
    do: %{error: %{code: code, message: message, hint: next_step || hint(code)}}

  def shared_refusals(chain_msg, site_msg \\ nil, site_keys \\ [], extra \\ %{}) do
    chain = {:service_unavailable, chain_msg}
    site = if site_msg, do: Map.new(site_keys, &{&1, {:service_unavailable, site_msg}}), else: %{}

    %{
      wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
      wallet_required: {:conflict, "This account has no wallet to act with."},
      authentication_required:
        {:unauthorized, "Nobody is signed in on this site in this browser."},
      chain_unavailable: chain,
      invalid_chain_response: chain,
      invalid_block_header: chain,
      wrong_chain: chain
    }
    |> Map.merge(site)
    |> Map.merge(extra)
  end

  def send_map(conn, {:ok, answer}, _refusals, _reason_fn, _hint_fn),
    do: json(conn, %{data: answer})

  def send_map(conn, {:error, error}, refusals, reason_fn, hint_fn),
    do: refuse_map(conn, refusals, reason_fn.(error), hint_fn)

  def refuse_map(conn, refusals, reason, hint_fn \\ fn _ -> nil end),
    do: answer(conn, {:error, refusal_map(refusals, reason, hint_fn)})

  def refusal_map(refusals, reason, hint_fn \\ fn _ -> nil end) do
    {status, message} = Map.fetch!(refusals, reason)
    Refusal.new(status, Atom.to_string(reason), message, hint_fn.(reason))
  end

  def body_map(refusals, reason, hint_fn \\ fn _ -> nil end) do
    {_, message} = Map.fetch!(refusals, reason)
    body(Atom.to_string(reason), message, hint_fn.(reason))
  end

  def prepare_input(%{"kind" => kind} = body, check) when is_binary(kind),
    do: if(Enum.all?(body, check), do: {:ok, Map.delete(body, "kind")}, else: :error)

  def prepare_input(_, _), do: :error

  defp hint("invalid_request"),
    do:
      "Check the accepted parameters and values for this operation in /autolaunch/openapi.json, then correct the request."

  defp hint("invalid_cursor"),
    do:
      "Send after as the previous page's pagination.next_cursor, unchanged, or omit it for the newest entries."

  defp hint("not_found"),
    do:
      "List what exists with GET #{PublicDocuments.url("/api/v1/autolaunch/auctions")} or GET #{PublicDocuments.url("/api/v1/autolaunch/tokens")}. Every endpoint is described at #{PublicDocuments.url("/openapi.json")}. Sending the same request again will not help."

  defp hint("invalid_amount"),
    do:
      "Send amount as digits with at most one decimal point, no sign, exponent or thousands separator, in the auction's quote token. Sending the same value again will not help."

  defp hint("invalid_max_price"),
    do:
      "Send max_price as digits with at most one decimal point, no sign, exponent or thousands separator: the most you would pay per token, in the auction's quote token. Sending the same value again will not help."

  defp hint("estimate_not_offered"),
    do:
      "Read the auction's figures with GET #{PublicDocuments.url("/api/v1/autolaunch/auctions/{id}")} or on its page (its url). Sending the same request again will not help."

  defp hint(code) when code in ["unknown_listing", "unknown_bid"],
    do:
      "Read the current order book with GET /api/v1/autolaunch/covered-calls/{symbol} or the covered_call_book hosted tool (autolaunch_covered_call_listings in WebMCP), then use an offer ID from that market. For a call you hold or a closed order, read your positions with GET /api/agent/v1/autolaunch/covered-calls/{symbol}/positions or the covered_call_positions hosted tool."

  defp hint(code) when code in ["expiry_not_offered", "expiry_passed"],
    do:
      "Read expiries with GET /api/v1/autolaunch/covered-calls/{symbol} or the covered_call_book hosted tool (autolaunch_covered_call_listings in WebMCP). Choose an expiry from that answer and request a new quote."

  defp hint("unknown_series"),
    do:
      "List the current series with GET /api/v1/autolaunch/after-hour-stocks or the autolaunch_after_hour_stocks_list tool. Use the series address from that answer."

  defp hint("unknown_product"),
    do:
      "List the current products with GET /api/v1/autolaunch/earn/products or the earn_products hosted tool (autolaunch_earn_products in WebMCP). Use the product id from that answer."

  defp hint("agent_not_paired"),
    do:
      "Ask your person to sign in on this site and pair you with Pair New Agent on their Agents page, then send the request again."

  defp hint("wrong_signer"),
    do:
      "Omit signer to use your paired account's primary wallet, or pass one of the account's own verified wallets (check account_wallets)."

  defp hint("wallet_required"),
    do:
      "Pass signer as a 0x address, .base.eth Basename, or .eth ENS name when calling anonymously, or ask your person to sign in with their wallet on any Regent site."

  defp hint("authentication_required"),
    do:
      "Ask the person to sign in at #{PublicDocuments.url("/")} in this browser, then call again."

  defp hint("prelaunch_read_only"),
    do: "Reading and pairing work now. Send the request again once Autolaunch opens."

  defp hint("chain_unavailable"), do: "Try again in a moment."
  defp hint("account_unavailable"), do: "Try again in a moment."

  defp hint("internal_error"),
    do: "Try again in a moment. If it keeps failing, tell us at #{PublicDocuments.url("/about")}."

  defp hint(_code),
    do:
      "Every endpoint is described at #{PublicDocuments.url("/openapi.json")} and the agent guide is at #{PublicDocuments.url("/llms.txt")}."
end
