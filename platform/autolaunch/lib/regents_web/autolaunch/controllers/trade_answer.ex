defmodule RegentsWeb.Autolaunch.TradeAnswer do
  @moduledoc false
  alias Regents.Autolaunch.Trade.{Answer, Spreads, Strategy}
  alias RegentsWeb.Autolaunch.{ApiError, Refusal}

  @quote_keys ~w(chain sell buy amount slippage_bps)
  @prepare_keys ~w(chain sell buy amount slippage_bps signer)

  def assets(chain_filter \\ "all"), do: wrap(Answer.assets(chain_filter))

  def quote(params) when is_map(params) and not is_struct(params),
    do: run(params, @quote_keys, &Answer.quote/1)

  def quote(_), do: refusal(:invalid_request)

  def prepare(params, actor) when is_map(params) and not is_struct(params),
    do: run(params, @prepare_keys, &Answer.prepare_for_actor(&1, actor))

  def prepare(_, _), do: refusal(:invalid_request)

  def send(conn, {:ok, data}), do: ApiError.answer(conn, {:ok, %{data: data}})
  def send(conn, {:error, %Refusal{}} = error), do: ApiError.answer(conn, error)

  def spreads(params) when is_map(params) and not is_struct(params) do
    params =
      Map.reject(params, fn {k, v} ->
        k in [:amount, "amount", :symbols, "symbols"] and is_nil(v)
      end)

    if Enum.all?(params, fn {_, v} -> is_binary(v) end),
      do: research(Spreads.scan(params)),
      else: invalid_request()
  end

  def spreads(_), do: invalid_request()

  def plan(params) when is_map(params) and not is_struct(params),
    do:
      if(Enum.all?(params, &valid_plan_param?/1),
        do: research(Strategy.plan(params), :strategy_plan),
        else: invalid_strategy_plan()
      )

  def plan(_), do: invalid_strategy_plan()
  def invalid_request, do: research({:error, :invalid_request})
  def invalid_strategy_plan, do: research({:error, :invalid_request}, :strategy_plan)

  defp run(params, keys, fun) do
    case parse_params(params, keys) do
      {:ok, parsed} -> wrap(fun.(parsed))
      :error -> refusal(:invalid_request)
    end
  end

  defp valid_plan_param?({_, nil}), do: true

  defp valid_plan_param?({k, v})
       when k in [:vault_apys, "vault_apys", :execution_quotes, "execution_quotes"],
       do: is_map(v) or is_binary(v)

  defp valid_plan_param?({k, v})
       when k in [
              :chain,
              "chain",
              :current_apy_bps,
              "current_apy_bps",
              :slippage_bps,
              "slippage_bps"
            ],
       do: is_binary(v) or is_integer(v)

  defp valid_plan_param?({_, v}), do: is_binary(v)
  defp research(result, scope \\ :generic)
  defp research({:ok, data}, _scope), do: {:ok, data}

  defp research({:error, reason}, scope) do
    name = Atom.to_string(reason)

    {:error,
     Refusal.new(
       :unprocessable_entity,
       name,
       (name |> String.replace("_", " ") |> String.capitalize()) <> ".",
       research_hint(scope, reason)
     )}
  end

  defp research_hint(:strategy_plan, reason) when reason in [:invalid_request, :unknown_goal],
    do:
      "Pass goal as one of optimize_yield, idle_cash_to_tbill_sgov, stock_rotation, or best_stock_execution, plus amount as a positive decimal string (e.g. \"1000\")."

  defp research_hint(_scope, _reason), do: nil

  defp wrap({:ok, data}), do: {:ok, data}
  defp wrap({:error, reason}) when is_atom(reason), do: refusal(reason)

  defp refusal(reason) do
    {status, msg} = Answer.refusal(reason)
    {:error, Refusal.new(status, Atom.to_string(reason), msg)}
  end

  defp parse_params(params, allowed) do
    cleaned =
      params
      |> Map.new(fn {k, v} -> {if(is_atom(k), do: Atom.to_string(k), else: k), v} end)
      |> Map.reject(fn {_, v} -> is_nil(v) end)

    if Enum.all?(Map.keys(cleaned), &(&1 in allowed)) and valid_types?(cleaned) do
      {:ok,
       Map.new(~w(chain sell buy amount slippage_bps signer)a, &{&1, cleaned[Atom.to_string(&1)]})}
    else
      :error
    end
  end

  defp valid_types?(map) do
    Enum.all?(map, fn
      {"chain", v} -> is_binary(v) or is_atom(v) or is_integer(v)
      {"slippage_bps", v} -> is_integer(v) or is_binary(v)
      {k, v} when k in ~w(sell buy amount signer) -> is_binary(v)
      _ -> false
    end)
  end
end
