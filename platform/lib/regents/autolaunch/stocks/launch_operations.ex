defmodule Regents.Autolaunch.Stocks.LaunchOperations do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Stocks.LaunchOperation

  @actor %System{}
  @domain Regents.Autolaunch
  @transient [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :transaction_missing
  ]

  @type lease :: %{lineage: String.t(), account_id: integer()}

  @spec signed_in_wallet(term(), keyword(), module()) ::
          {:ok,
           %{actor: Human.t(), account: Ash.Resource.record(), signer: String.t(), lease: lease()}}
          | {:error, term()}
  def signed_in_wallet(address, opts, resource \\ LaunchOperation) do
    with {:ok, actor} <- human(opts),
         {:ok, signer} <- normalize(address),
         {:ok, lease} <- lease(opts),
         {:ok, account} <- leased(lease),
         :ok <- same_account(actor, account),
         :ok <- linked(account, signer) do
      {:ok, %{actor: actor, account: account, signer: signer, lease: lease}}
    else
      {:refused, reason} -> unavailable(reason, resource)
      unread -> unread
    end
  end

  @spec transact(lease(), (Ash.Resource.record() -> {:ok, term()} | {:error, term()})) ::
          {:ok, term()} | {:error, term()}
  def transact(%{lineage: lineage, account_id: account_id}, callback, resource \\ LaunchOperation) do
    case SessionAuthority.transact_lease(lineage, account_id, callback) do
      {:error, :stale_authority} -> unavailable(:session_unavailable, resource)
      result -> result
    end
  end

  @spec create(Ash.Resource.record(), map()) :: {:ok, Ash.Resource.record()} | {:error, term()}
  def create(account, attributes) do
    LaunchOperation
    |> Ash.Changeset.for_create(
      :prepare,
      Map.put(attributes, :human_account_id, account.id),
      domain: @domain,
      actor: @actor
    )
    |> Ash.create()
  end

  @spec signer_matches(Ash.Resource.record(), String.t()) :: :ok | {:error, term()}
  def signer_matches(account, signer, resource \\ LaunchOperation) do
    case linked(account, signer) do
      :ok -> :ok
      {:refused, reason} -> unavailable(reason, resource)
    end
  end

  @spec reviewed(Ash.Resource.record()) :: map()
  def reviewed(%{action_id: action_id, review: review}) do
    %{"chain" => chain, "signer" => signer, "step" => step, "facts" => facts} = review

    %{
      action_id: action_id,
      signer: signer,
      chain: %{chain_id: chain["chain_id"], name: chain["name"], rpc_url: chain["rpc_url"]},
      steps: [
        %{
          kind: step["kind"],
          step: step["step"],
          to: step["to"],
          data: step["data"],
          value: step["value"]
        }
      ],
      facts: facts
    }
  end

  @spec address(term(), atom(), module()) :: {:ok, String.t()} | {:error, term()}
  def address(value, reason \\ :invalid_address, resource \\ LaunchOperation) do
    case Address.normalize(value) do
      {:ok, addr} -> {:ok, addr}
      :error -> unavailable(reason, resource)
    end
  end

  @spec chain({:ok, term()} | {:error, term()}, module()) :: {:ok, term()} | {:error, term()}
  def chain(result, resource \\ LaunchOperation)
  def chain({:ok, value}, _resource), do: {:ok, value}

  def chain({:error, reason}, resource) when reason in @transient,
    do: unavailable(:chain_unavailable, resource)

  def chain({:error, reason}, resource), do: unavailable(reason, resource)

  def refusable({:error, reason}, resource), do: unavailable(reason, resource)
  def refusable(result, _resource), do: result

  @spec unavailable(atom(), module()) :: {:error, Ash.Error.Invalid.Unavailable.t()}
  def unavailable(reason, resource \\ LaunchOperation),
    do: {:error, Ash.Error.Invalid.Unavailable.exception(resource: resource, reason: reason)}

  defp human(opts) do
    case Keyword.get(opts, :actor) do
      %Human{} = actor -> {:ok, actor}
      _anonymous -> {:refused, :authentication_required}
    end
  end

  defp normalize(value) do
    case Address.normalize(value) do
      {:ok, address} -> {:ok, address}
      :error -> {:refused, :invalid_address}
    end
  end

  defp lease(opts) do
    case Keyword.get(opts, :context) do
      %{session_lease: %{lineage: lineage, account_id: account_id}}
      when is_binary(lineage) and is_integer(account_id) ->
        {:ok, %{lineage: lineage, account_id: account_id}}

      _absent ->
        {:refused, :session_lease_required}
    end
  end

  defp leased(%{lineage: lineage, account_id: account_id}) do
    case SessionAuthority.leased_account(lineage, account_id) do
      nil -> {:refused, :session_unavailable}
      {:ok, nil} -> {:refused, :session_unavailable}
      {:ok, %{} = account} -> {:ok, account}
      %{} = account -> {:ok, account}
      {:error, _} = error -> error
    end
  end

  defp same_account(%Human{human_account_id: id}, %{id: id}), do: :ok
  defp same_account(_actor, _account), do: {:refused, :session_unavailable}

  defp linked(%{wallet_addresses: wallets}, signer) do
    if Enum.any?(wallets, &Address.equal?(&1, signer)),
      do: :ok,
      else: {:refused, :wrong_signer}
  end
end
