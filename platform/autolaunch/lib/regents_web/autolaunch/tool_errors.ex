defmodule RegentsWeb.Autolaunch.ToolErrors do
  @moduledoc false
  alias Regents.Autolaunch.{AgentBid, AgentFinish, AgentLaunch, AgentPayment}
  alias Regents.Autolaunch.{AgentRobinhoodBid, AgentStake, AgentSwap}

  alias RegentsWeb.Autolaunch.{AccountAnswer, AgentAnswer, ApiError, CoveredCallsAnswer}
  alias RegentsWeb.Autolaunch.{EarnAnswer, ExposureAnswer, MarketAnswer, Refusal, TradeAnswer}

  alias RegentsWeb.Autolaunch.AgentTools.{Account, Market}
  alias RegentsWeb.McpInputHints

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

  def input_refusal(resource, action, args)
      when is_map(args) and map_size(args) > 0 and not is_map_key(args, "input") do
    if known_autolaunch_action?(resource, action) do
      Jason.encode!(
        ApiError.body(
          "invalid_request",
          "Wrap tool arguments inside an \"input\" object.",
          McpInputHints.unwrapped_hint(action, args)
        )
      )
    else
      refused(resource, action)
    end
  end

  def input_refusal(resource, action, _), do: refused(resource, action)

  defp known_autolaunch_action?(Regents.Autolaunch.Earn.Product, _), do: true
  defp known_autolaunch_action?(Regents.Autolaunch.Options.Market, _), do: true
  defp known_autolaunch_action?(Regents.Autolaunch.Exposure.Series, _), do: true
  defp known_autolaunch_action?(Market, _), do: true
  defp known_autolaunch_action?(Account, _), do: true

  defp known_autolaunch_action?(res, _),
    do:
      res in [
        AgentBid,
        AgentRobinhoodBid,
        AgentLaunch,
        AgentFinish,
        AgentStake,
        AgentSwap,
        AgentPayment
      ]

  defp refused(Regents.Autolaunch.Earn.Product, _),
    do: Jason.encode!(EarnAnswer.body(:invalid_request))

  defp refused(Regents.Autolaunch.Options.Market, _),
    do:
      Jason.encode!(%{
        error: %{
          code: "invalid_request",
          message: "Check the options tool parameters and value types.",
          hint: "Inspect the schema at /autolaunch/openapi.json and retry.",
          retryable: false
        }
      })

  defp refused(AgentBid, _), do: agent_refusal(:bid)
  defp refused(AgentRobinhoodBid, _), do: agent_refusal(:robinhood_bid)
  defp refused(AgentLaunch, _), do: agent_refusal(:launch)
  defp refused(AgentFinish, _), do: agent_refusal(:finish)
  defp refused(AgentStake, _), do: agent_refusal(:stake)
  defp refused(AgentSwap, _), do: agent_refusal(:swap)
  defp refused(AgentPayment, _), do: agent_refusal(:payment)

  defp refused(_, cc) when cc in [:book_answer, :quote, :positions_answer, :prepare_answer],
    do: Jason.encode!(CoveredCallsAnswer.body(:invalid_request))

  defp refused(Regents.Autolaunch.Exposure.Series, _),
    do: text(ExposureAnswer.refusal(:invalid_request))

  defp refused(Market, :strategy_plan), do: text(TradeAnswer.invalid_strategy_plan())

  defp refused(Market, a)
       when a in [:trade_assets, :trade_quote, :trade_spreads, :wallet_xray],
       do: text(TradeAnswer.invalid_request())

  defp refused(Account, a) when a in [:trade_prepare, :prepare_revoke],
    do: text(TradeAnswer.invalid_request())

  defp refused(Market, :treasury_answer), do: text(MarketAnswer.invalid_treasury())

  defp refused(Account, s) when s in [:revstake_draft_save, :memestock_draft_save],
    do: text(AccountAnswer.invalid_draft())

  defp refused(_, r) when r in @query_reads, do: text(MarketAnswer.invalid_query())
  defp refused(_, _), do: Jason.encode!(RegentMCPAgents.Tools.refusal())
  defp agent_refusal(kind), do: Jason.encode!(AgentAnswer.body(kind, :invalid_request))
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

defimpl AshAi.ToToolError, for: Regents.Autolaunch.CoveredCalls.Refused do
  def to_tool_error(%{reason: r}),
    do: Jason.encode!(RegentsWeb.Autolaunch.CoveredCallsAnswer.body(r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.Options.Refused do
  def to_tool_error(err) do
    Jason.encode!(%{
      error: %{
        code: err.code || "invalid_request",
        message: err.message,
        hint: err.hint,
        field: err.error_field,
        retryable: err.retryable == true,
        source_time: err.source_time
      }
    })
  end
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.Earn.Refused do
  def to_tool_error(%{reason: r}), do: Jason.encode!(RegentsWeb.Autolaunch.EarnAnswer.body(r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentBid.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:bid, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentRobinhoodBid.Refused do
  def to_tool_error(r),
    do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:robinhood_bid, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentLaunch.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:launch, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentFinish.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:finish, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentStake.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:stake, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentSwap.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:swap, r))
end

defimpl AshAi.ToToolError, for: Regents.Autolaunch.AgentPayment.Refused do
  def to_tool_error(r), do: Jason.encode!(RegentsWeb.Autolaunch.AgentAnswer.body(:payment, r))
end

defimpl AshAi.ToToolError, for: Ash.Error.Unknown.UnknownError do
  def to_tool_error(error) do
    Regents.Autolaunch.ReadFailure.log("hosted tool", error)

    Jason.encode!(
      RegentsWeb.Autolaunch.ApiError.body("internal_error", "The request could not be completed.")
    )
  end
end
