defmodule Regents.Autolaunch.CoveredCalls.Signer do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.{HumanAccount, VerifiedSession}
  alias Regents.Account.Actors.{Agent, Human, System}
  alias Regents.Autolaunch.Lab
  alias Regents.Chain.NameResolver

  def verified(%actor{human_account_id: id}) when actor in [Human, Agent] do
    with {:ok, account} <- account(id) do
      if VerifiedSession.current?(account), do: {:ok, account}, else: {:error, :wallet_required}
    end
  end

  def verified(_actor), do: {:error, :authentication_required}

  def wallet(%actor{human_account_id: id}, candidate) when actor in [Human, Agent] do
    with {:ok, account} <- account(id), do: wallet(account, candidate)
  end

  def wallet(%HumanAccount{wallet_address: primary, wallet_addresses: addresses}, candidate) do
    with {:ok, wallet} <- candidate(candidate || primary) do
      if Enum.any?(addresses || [], &Address.equal?(&1, wallet)),
        do: {:ok, wallet},
        else: {:error, :wrong_signer}
    end
  end

  def wallet(_actor, _candidate), do: {:error, :authentication_required}

  def step_wallet(%Agent{} = agent, candidate) do
    with {:ok, account} <- verified(agent), do: wallet(account, candidate)
  end

  def step_wallet(actor, candidate), do: wallet(actor, candidate)

  def public_or_wallet(%{role: :public}, candidate), do: candidate(candidate)
  def public_or_wallet(actor, candidate), do: wallet(actor, candidate)

  def public_or_step_wallet(%{role: :public}, candidate), do: candidate(candidate)
  def public_or_step_wallet(actor, candidate), do: step_wallet(actor, candidate)

  defp account(id) do
    case Accounts.points_account(id, actor: %System{}) do
      {:ok, account} -> {:ok, account}
      _missing -> {:error, :authentication_required}
    end
  end

  defp candidate(value) when is_binary(value) do
    case Address.normalize(value) do
      {:ok, wallet} -> {:ok, wallet}
      :error -> resolve_named_candidate(value)
    end
  end

  defp candidate(_value), do: {:error, :wallet_required}

  defp resolve_named_candidate(value) do
    if NameResolver.name?(value) do
      opts =
        case Lab.current() do
          {:ok, lab} -> [rpc_opts: Lab.rpc_opts(lab)]
          _ -> []
        end

      case NameResolver.resolve_address(value, opts) do
        {:ok, wallet} -> {:ok, wallet}
        {:error, _} -> {:error, :wallet_required}
      end
    else
      {:error, :wallet_required}
    end
  end
end
