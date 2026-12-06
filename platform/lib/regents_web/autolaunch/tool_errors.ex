defmodule RegentsWeb.Autolaunch.ToolErrors do
  @moduledoc false
  alias Regents.Autolaunch.{
    AgentBid,
    AgentFinish,
    AgentLaunch,
    AgentPayment,
    AgentRobinhoodBid,
    AgentStake,
    AgentSwap
  }

  alias RegentsWeb.Autolaunch.{
    AccountAnswer,
    AgentAnswer,
    ApiError,
    CoveredCallsAnswer,
    EarnAnswer,
    ExposureAnswer,
    MarketAnswer,
    Refusal,
    TradeAnswer
  }

  alias RegentsWeb.Autolaunch.AgentTools.{Account, Market}

  @agent_kinds %{
    AgentBid => :bid,
    AgentRobinhoodBid => :robinhood_bid,
    AgentLaunch => :launch,
    AgentFinish => :finish,
    AgentStake => :stake,
    AgentSwap => :swap,
    AgentPayment => :payment
  }
  @query_reads ~w(
    counts counts_answer auctions_answer auction_answer bid_quote_answer stocks stock
    opportunities automations tokens_answer token_answer after_hour_stocks_list
    after_hour_stocks_series revstake_draft memestock_draft my_positions
    my_after_hour_stocks after_hour_stocks_prepare bid_prepare bid_settlement_prepare
    robinhood_bid_prepare robinhood_bid_settlement_prepare launch_prepare finish_prepare
    stake_prepare points
  )a

  def input_refusal(Market, :bid_quote_answer, %{"input" => %{"amount" => a}})
      when not is_binary(a),
      do: text(MarketAnswer.invalid_decimal("invalid_amount", "amount"))

  def input_refusal(Market, :bid_quote_answer, %{"input" => %{"max_price" => p}})
      when not is_binary(p),
      do: text(MarketAnswer.invalid_decimal("invalid_max_price", "max_price"))

  def input_refusal(resource, action, _), do: refused(resource, action)

  defp refused(Regents.Autolaunch.Earn.Product, _),
    do: Jason.encode!(EarnAnswer.body(:invalid_request))

  defp refused(r, _) when is_map_key(@agent_kinds, r),
    do: Jason.encode!(AgentAnswer.body(@agent_kinds[r], :invalid_request))

  defp refused(_, cc) when cc in [:book_answer, :quote, :positions_answer, :prepare_answer],
    do: Jason.encode!(CoveredCallsAnswer.body(:invalid_request))

  defp refused(Regents.Autolaunch.Exposure.Series, _),
    do: text(ExposureAnswer.refusal(:invalid_request))

  defp refused(Market, a) when a in [:trade_assets, :trade_quote, :trade_spreads, :strategy_plan],
    do: text(TradeAnswer.invalid_request())

  defp refused(Account, :trade_prepare), do: text(TradeAnswer.invalid_request())
  defp refused(Market, :treasury_answer), do: text(MarketAnswer.invalid_treasury())

  defp refused(Account, s) when s in [:revstake_draft_save, :memestock_draft_save],
    do: text(AccountAnswer.invalid_draft())

  defp refused(_, r) when r in @query_reads, do: text(MarketAnswer.invalid_query())
  defp refused(_, _), do: Jason.encode!(RegentMCPAgents.Tools.refusal())
  defp text({:error, refusal}), do: text(refusal)
  defp text(%Refusal{code: c, message: m, hint: h}), do: Jason.encode!(ApiError.body(c, m, h))
end

defimpl AshAi.ToToolError, for: Regents.Account.Agents.Connection.Refused do
  def to_tool_error(%{error: %{} = e, retry_after: r}),
    do: Jason.encode!(if(r, do: %{error: e, retry_after: r}, else: %{error: e}))

  def to_tool_error(%{wait: s}) when is_integer(s),
    do: Jason.encode!(RegentMCPAgents.Tools.wait(s))

  def to_tool_error(_), do: Jason.encode!(RegentMCPAgents.Tools.refusal())
end

defimpl AshAi.ToToolError, for: RegentsWeb.Autolaunch.Refusal do
  def to_tool_error(%{code: c, message: m, hint: h}),
    do: Jason.encode!(RegentsWeb.Autolaunch.ApiError.body(c, m, h))
end

for {mod, answer} <- [
      {Regents.Autolaunch.CoveredCalls.Refused, RegentsWeb.Autolaunch.CoveredCallsAnswer},
      {Regents.Autolaunch.Earn.Refused, RegentsWeb.Autolaunch.EarnAnswer}
    ] do
  defimpl AshAi.ToToolError, for: mod do
    def to_tool_error(%{reason: r}), do: Jason.encode!(unquote(answer).body(r))
  end
end

for {mod, kind} <- [
      {Regents.Autolaunch.AgentBid.Refused, :bid},
      {Regents.Autolaunch.AgentRobinhoodBid.Refused, :robinhood_bid},
      {Regents.Autolaunch.AgentLaunch.Refused, :launch},
      {Regents.Autolaunch.AgentFinish.Refused, :finish},
      {Regents.Autolaunch.AgentStake.Refused, :stake},
      {Regents.Autolaunch.AgentSwap.Refused, :swap},
      {Regents.Autolaunch.AgentPayment.Refused, :payment}
    ] do
  defimpl AshAi.ToToolError, for: mod do
    def to_tool_error(r),
      do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(unquote(kind), r))
  end
end

defimpl AshAi.ToToolError, for: Ash.Error.Unknown.UnknownError do
  def to_tool_error(error) do
    Regents.Autolaunch.ReadFailure.log("hosted tool", error)

    Jason.encode!(
      RegentsWeb.Autolaunch.ApiError.body("internal_error", "The request could not be completed.")
    )
  end
end
