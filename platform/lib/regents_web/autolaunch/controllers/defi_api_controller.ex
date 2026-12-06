defmodule RegentsWeb.Autolaunch.DefiApiController do
  @moduledoc false
  use RegentsWeb, :controller
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{CoveredCalls, Earn, Exposure}

  alias RegentsWeb.Autolaunch.{ApiError, CoveredCallsAnswer, EarnAnswer, ExposureAnswer}
  alias RegentsWeb.Autolaunch.{Refusal, TradeAnswer}

  def trade_assets(conn, params) do
    if Map.drop(params, ["chain"]) == %{} do
      TradeAnswer.send(conn, TradeAnswer.assets(params["chain"]))
    else
      ApiError.answer(
        conn,
        {:error, Refusal.new(:unprocessable_entity, "invalid_request", "Only chain is accepted.")}
      )
    end
  end

  def trade_spreads(conn, params), do: TradeAnswer.send(conn, TradeAnswer.spreads(params))
  def trade_plan(conn, params), do: TradeAnswer.send(conn, TradeAnswer.plan(params))
  def trade_quote(conn, params), do: TradeAnswer.send(conn, TradeAnswer.quote(params))

  def earn_products(conn, params) do
    if params == %{},
      do: EarnAnswer.send(conn, Earn.earn_products(actor: nil)),
      else: EarnAnswer.refuse(conn, :invalid_request)
  end

  def earn_mine(%{assigns: %{current_human_account: nil}} = conn, _),
    do: EarnAnswer.refuse(conn, :authentication_required)

  def earn_mine(%{assigns: %{current_human_account: a}} = conn, _),
    do: EarnAnswer.send(conn, Earn.earn_positions(actor: %Human{human_account_id: a.id}))

  def covered_calls_book(conn, %{"symbol" => sym} = params) do
    if map_size(params) == 1,
      do: CoveredCallsAnswer.send(conn, CoveredCalls.covered_call_book(sym, actor: nil)),
      else: CoveredCallsAnswer.refuse(conn, :invalid_request)
  end

  def covered_calls_quote(conn, %{"symbol" => sym}) do
    case CoveredCallsAnswer.quote_input(conn.body_params) do
      {:ok, input} ->
        CoveredCallsAnswer.send(conn, CoveredCalls.covered_call_quote(sym, input, actor: nil))

      :error ->
        CoveredCallsAnswer.refuse(conn, :invalid_request)
    end
  end

  def covered_calls_mine(%{assigns: %{current_human_account: nil}} = conn, _),
    do: CoveredCallsAnswer.refuse(conn, :authentication_required)

  def covered_calls_mine(%{assigns: %{current_human_account: a}} = conn, %{"symbol" => sym}),
    do:
      CoveredCallsAnswer.send(
        conn,
        CoveredCalls.covered_call_positions(sym, actor: %Human{human_account_id: a.id})
      )

  # The file is named by the hash itself, checked to be 32 bytes of hex first.
  # sobelow_skip ["Traversal.FileModule"]
  def exposure_terms(conn, %{"hash" => "0x" <> hex}) when byte_size(hex) == 64 do
    with {:ok, _} <- Base.decode16(hex, case: :lower),
         {:ok, text} <-
           File.read(Application.app_dir(:regents, "priv/autolaunch/exposure_terms/0x#{hex}.md")) do
      conn |> put_resp_content_type("text/plain") |> send_resp(200, text)
    else
      _ -> ExposureAnswer.refuse(conn, :unknown_terms)
    end
  end

  def exposure_terms(conn, _), do: ExposureAnswer.refuse(conn, :unknown_terms)

  def exposure_index(conn, params) do
    if params == %{},
      do: ExposureAnswer.send(conn, Exposure.exposure_series_list(actor: nil), :list),
      else: ExposureAnswer.refuse(conn, :invalid_request)
  end

  def exposure_show(conn, %{"series" => s} = params) do
    if map_size(params) == 1,
      do: ExposureAnswer.send(conn, Exposure.exposure_series(s, actor: nil), :series),
      else: ExposureAnswer.refuse(conn, :invalid_request)
  end

  def exposure_mine(%{assigns: %{current_human_account: nil}} = conn, _),
    do: ExposureAnswer.refuse(conn, :authentication_required)

  def exposure_mine(%{assigns: %{current_human_account: a}} = conn, %{"series" => s}),
    do:
      ExposureAnswer.send(
        conn,
        Exposure.exposure_holdings(s, actor: %Human{human_account_id: a.id}),
        :holdings
      )
end
