defmodule Regents.Autolaunch.AgentAction do
  @moduledoc false

  alias Ash.Error.Invalid.Unavailable
  alias Regents.Autolaunch.{Auction, ReadFailure}
  alias Regents.Autolaunch.CoveredCalls.Signer

  def enabled?(env_key), do: Application.get_env(:regents, env_key, :off) == :on

  def with_signer(actor, signer_arg, fun) do
    with {:ok, account} <- Signer.verified(actor),
         {:ok, signer} <- Signer.wallet(account, signer_arg) do
      fun.(account, signer)
    end
  end

  def listed_auction(id) do
    case Regents.Autolaunch.get_listed_auction(id, actor: nil) do
      {:ok, %Auction{} = auction} -> {:ok, auction}
      {:ok, nil} -> {:error, :auction_not_listed}
      {:error, error} -> {:error, error}
    end
  end

  def refuse({:ok, _} = ok, _code_fn, _ref_mod, _fallback, _label), do: ok
  def refuse({:error, %{__struct__: mod}} = r, _c, mod, _f, _l), do: r

  def refuse({:error, %Unavailable{reason: r}}, c, mod, f, l),
    do: refuse({:error, r}, c, mod, f, l)

  def refuse({:error, %Ash.Error.Invalid{errors: [%Unavailable{reason: r}]}}, c, mod, f, l),
    do: refuse({:error, r}, c, mod, f, l)

  def refuse({:error, reason}, code_fn, ref_mod, fallback, label) do
    code = code_fn.(reason)
    if code == fallback, do: ReadFailure.log(label, reason)
    {:error, ref_mod.exception(reason: code)}
  end

  def unpaired?(%Ash.Error.Forbidden.Policy{facts: facts}),
    do: Enum.any?(facts, &match?({{RegentAgents.Checks.Paired, _}, false}, &1))

  def unpaired?(_), do: false
end
