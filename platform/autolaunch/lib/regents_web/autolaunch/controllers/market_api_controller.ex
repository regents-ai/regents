defmodule RegentsWeb.Autolaunch.MarketApiController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentAgentAccess.RateLimit
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{CoveredCalls, Earn, Exposure}

  alias RegentsWeb.Autolaunch.{
    ApiError,
    CoveredCallsAnswer,
    EarnAnswer,
    ExposureAnswer,
    MarketAnswer,
    Refusal,
    TradeAnswer
  }

  alias RegentsWeb.ClientAddress

  plug :limit_list when action == :auctions

  def auctions(conn, params), do: ApiError.answer(conn, MarketAnswer.auctions(params))
  def auction(conn, params), do: ApiError.answer(conn, MarketAnswer.auction(params))
  def bid_quote(conn, params), do: ApiError.answer(conn, MarketAnswer.bid_quote(params))
  def tokens(conn, params), do: ApiError.answer(conn, MarketAnswer.tokens(params))
  def treasury(conn, params), do: ApiError.answer(conn, MarketAnswer.treasury(params))

  def token(conn, params) do
    conn = Plug.Conn.fetch_query_params(conn)

    if conn.query_params == %{},
      do: ApiError.answer(conn, MarketAnswer.token(params)),
      else: ApiError.answer(conn, MarketAnswer.invalid_query())
  end

  def auction_counts(conn, params), do: ApiError.answer(conn, MarketAnswer.auction_counts(params))

  def trade_assets(conn, params) do
    if Map.drop(params, ["chain"]) == %{},
      do: TradeAnswer.send(conn, TradeAnswer.assets(params["chain"])),
      else:
        ApiError.answer(
          conn,
          {:error,
           Refusal.new(:unprocessable_entity, "invalid_request", "Only chain is accepted.")}
        )
  end

  def trade_spreads(conn, params), do: TradeAnswer.send(conn, TradeAnswer.spreads(params))
  def trade_plan(conn, params), do: TradeAnswer.send(conn, TradeAnswer.plan(params))
  def trade_quote(conn, params), do: TradeAnswer.send(conn, TradeAnswer.quote(params))

  def trade_prepare(conn, _),
    do: TradeAnswer.send(conn, TradeAnswer.prepare(conn.body_params, public_or_actor(conn)))

  def earn_products(conn, params),
    do: only_keys(conn, params, 0, EarnAnswer, [], fn -> Earn.earn_products(actor: nil) end)

  def earn_quote(conn, _), do: run_public_earn(conn, &Earn.earn_quote/4)
  def earn_prepare(conn, _), do: run_public_earn(conn, &Earn.prepare_earn/4)

  def earn_rebalance(conn, _) do
    actor = public_or_actor(conn)

    case EarnAnswer.rebalance_input(conn.body_params) do
      {:ok, from_id, to_id, input} ->
        EarnAnswer.send(conn, Earn.prepare_earn_rebalance(from_id, to_id, input, actor: actor))

      :error ->
        EarnAnswer.refuse(conn, :invalid_request)
    end
  end

  def aave_repay(conn, _) do
    actor = public_or_actor(conn)

    case EarnAnswer.aave_repay_input(conn.body_params) do
      {:ok, asset, amount, input} ->
        EarnAnswer.send(conn, Earn.prepare_aave_repay(asset, amount, input, actor: actor))

      :error ->
        EarnAnswer.refuse(conn, :invalid_request)
    end
  end

  defp run_public_earn(conn, op) do
    actor = public_or_actor(conn)

    case EarnAnswer.input(conn.body_params) do
      {:ok, prod, kind, input} ->
        EarnAnswer.send(conn, op.(prod, kind, input, actor: actor))

      :error ->
        EarnAnswer.refuse(conn, :invalid_request)
    end
  end

  defp public_or_actor(conn),
    do: conn.assigns[:agent] || conn.assigns[:human] || %{role: :public}

  def earn_mine(conn, _),
    do: with_human(conn, EarnAnswer, [], &Earn.earn_positions(actor: &1))

  def covered_calls_book(conn, %{"symbol" => sym} = params),
    do:
      only_keys(conn, params, 1, CoveredCallsAnswer, [], fn ->
        CoveredCalls.covered_call_book(sym, actor: nil)
      end)

  def covered_calls_quote(conn, %{"symbol" => sym}) do
    case CoveredCallsAnswer.quote_input(conn.body_params) do
      {:ok, input} ->
        CoveredCallsAnswer.send(conn, CoveredCalls.covered_call_quote(sym, input, actor: nil))

      :error ->
        CoveredCallsAnswer.refuse(conn, :invalid_request)
    end
  end

  def covered_calls_mine(conn, %{"symbol" => sym}),
    do:
      with_human(
        conn,
        CoveredCallsAnswer,
        [],
        &CoveredCalls.covered_call_positions(sym, actor: &1)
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

  def exposure_index(conn, params),
    do:
      only_keys(conn, params, 0, ExposureAnswer, [:list], fn ->
        Exposure.exposure_series_list(actor: nil)
      end)

  def exposure_show(conn, %{"series" => s} = params),
    do:
      only_keys(conn, params, 1, ExposureAnswer, [:series], fn ->
        Exposure.exposure_series(s, actor: nil)
      end)

  def exposure_mine(conn, %{"series" => s}),
    do: with_human(conn, ExposureAnswer, [:holdings], &Exposure.exposure_holdings(s, actor: &1))

  defp only_keys(conn, params, count, mod, extra, read_fn) do
    if map_size(params) == count,
      do: apply(mod, :send, [conn, read_fn.() | extra]),
      else: mod.refuse(conn, :invalid_request)
  end

  defp with_human(%{assigns: %{current_human_account: nil}} = conn, mod, _, _),
    do: mod.refuse(conn, :authentication_required)

  defp with_human(%{assigns: %{current_human_account: a}} = conn, mod, extra, read_fn),
    do: apply(mod, :send, [conn, read_fn.(%Human{human_account_id: a.id}) | extra])

  defp limit_list(conn, _opts) do
    RateLimit.call(
      conn,
      MarketAnswer.list_limit(fn req -> elem(ClientAddress.key(req), 0) end)
    )
  end
end
