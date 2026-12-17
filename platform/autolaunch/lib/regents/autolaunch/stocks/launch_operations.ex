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

  def transact(%{lineage: lineage, account_id: account_id}, callback, resource \\ LaunchOperation) do
    case SessionAuthority.transact_lease(lineage, account_id, callback) do
      {:error, :stale_authority} -> unavailable(:session_unavailable, resource)
      result -> result
    end
  end

  def action_id, do: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)

  def draft_facts(draft, f),
    do: %{
      "draft_id" => draft.id,
      "name" => f.name,
      "symbol" => f.symbol,
      "description" => f.description,
      "website" => f.website,
      "telegram" => f.telegram,
      "discord" => f.discord,
      "links" => f.links,
      "image" => f.image,
      "agent_set_fields" => Enum.map(draft.agent_set_fields, &Atom.to_string/1)
    }

  def opening_price(floor_q96, quote_dec, token_dec, supply) do
    p = Regents.Autolaunch.Stocks.Amounts.format_cca_price(floor_q96, quote_dec, token_dec)
    %{price: p, fdv: p |> Decimal.new(max_digits: :infinity) |> Decimal.mult(supply)}
  end

  def base_risk_copy(extra \\ "") do
    if Regents.Autolaunch.Lab.test_chain?(),
      do:
        "Your wallet creates this launch on a Base fork with test assets and no mainnet value. There is no launch fee.",
      else:
        "Your wallet creates this launch on Base. There is no launch fee#{extra}. A launch cannot be undone."
  end

  def open(lease, draft_id, signer, rev, resource \\ LaunchOperation) do
    transact(
      lease,
      fn acct ->
        with :ok <- signer_matches(acct, signer, resource) do
          resource
          |> Ash.Changeset.for_create(
            :prepare,
            %{
              action_id: action_id(),
              human_account_id: acct.id,
              launch_draft_id: draft_id,
              review: rev,
              signer: signer,
              step: :launch
            },
            domain: @domain,
            actor: @actor
          )
          |> Ash.create()
        end
      end,
      resource
    )
  end

  def lab(mod, reason, resource \\ LaunchOperation) do
    case mod.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(reason, resource)
    end
  end

  def signer_matches(account, signer, resource \\ LaunchOperation) do
    case linked(account, signer) do
      :ok -> :ok
      {:refused, reason} -> unavailable(reason, resource)
    end
  end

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

  def address(value, reason \\ :invalid_address, resource \\ LaunchOperation) do
    case Address.normalize(value) do
      {:ok, addr} -> {:ok, addr}
      :error -> unavailable(reason, resource)
    end
  end

  def chain(result, resource \\ LaunchOperation)
  def chain({:ok, value}, _resource), do: {:ok, value}

  def chain({:error, reason}, resource) when reason in @transient,
    do: unavailable(:chain_unavailable, resource)

  def chain({:error, reason}, resource), do: unavailable(reason, resource)
  def refusable(result, resource \\ LaunchOperation)
  def refusable({:error, reason}, resource), do: unavailable(reason, resource)
  def refusable(result, _resource), do: result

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
