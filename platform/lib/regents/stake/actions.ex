defmodule Regents.Stake.Actions do
  @moduledoc false
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.Human
  alias Regents.Chain.{Address, NameResolver}
  alias Regents.Stake.RpcClient

  @claims ~w(claim_usdc claim_regent claim_and_restake_regent)
  @decimals 18
  @max_atomic Integer.pow(2, 256) - 1
  @max_atomic_digits @max_atomic |> Integer.to_string() |> byte_size()

  def overview(_input, _context) do
    case Regents.Stake.SnapshotCache.snapshot() do
      nil -> {:error, :unavailable}
      snapshot -> {:ok, snapshot}
    end
  end

  def account(_input, %{actor: %Human{} = actor}) do
    with {:ok, account} <- Accounts.get_human_account(actor.human_account_id, actor: actor),
         {:ok, wallet} <- Address.normalize_wallet(account.wallet_address),
         do: RpcClient.wallet_snapshot(wallet)
  end

  def account(_input, _context), do: {:error, :authentication_required}

  def account_for_wallet(input, _context) do
    with {:ok, signer} <- NameResolver.resolve_wallet(input.arguments.expected_signer),
         do: RpcClient.wallet_snapshot(signer)
  end

  def parse_amount(value) when is_binary(value) do
    with {:ok, whole, fraction} <- split_amount(String.trim(value)),
         digits =
           (whole <> String.pad_trailing(fraction, @decimals, "0"))
           |> String.trim_leading("0"),
         true <- digits != "" and byte_size(digits) <= @max_atomic_digits,
         amount = String.to_integer(digits),
         true <- amount <= @max_atomic do
      {:ok, amount}
    else
      _ -> {:error, :invalid_amount}
    end
  end

  def parse_amount(_), do: {:error, :invalid_amount}

  defp split_amount(value) do
    case Regex.run(~r/\A(\d+)(?:\.(\d{1,18}))?\z/, value) do
      [_all, whole] -> {:ok, whole, ""}
      [_all, whole, fraction] -> {:ok, whole, fraction}
      _invalid -> :error
    end
  end

  def limit_refusal(%{paused: true}, "stake", _), do: :staking_paused

  def limit_refusal(%{paused: true}, "claim_and_restake_regent", _),
    do: :staking_paused

  def limit_refusal(staking, "stake", amount) do
    with {:ok, balance} <- atomic(staking.wallet_token_balance_raw),
         {:ok, capacity} <- atomic(staking.remaining_capacity_raw) do
      cond do
        amount > balance -> :amount_above_balance
        amount > capacity -> :amount_above_capacity
        true -> nil
      end
    else
      :error -> :chain_unavailable
    end
  end

  def limit_refusal(staking, "unstake", amount) do
    case atomic(staking.wallet_stake_balance_raw) do
      {:ok, staked} when amount <= staked -> nil
      {:ok, _} -> :amount_above_stake
      :error -> :chain_unavailable
    end
  end

  # The contract pays a USDC claim from what it has credited to stakers and not
  # yet paid, then covers any rounding overage from the treasury's residual. A
  # claim larger than both together reverts, so the reading says so first.
  def limit_refusal(staking, "claim_usdc", _) do
    with {:ok, claimable} <- atomic(staking.wallet_claimable_usdc_raw),
         {:ok, credited} <- atomic(staking.wallet_usdc_credited_raw),
         {:ok, claimed} <- atomic(staking.wallet_usdc_claimed_raw),
         {:ok, residual} <- atomic(staking.wallet_usdc_residual_raw) do
      cond do
        claimable == 0 -> :no_claimable_usdc
        claimable > credited - claimed + residual -> :usdc_rewards_short
        true -> nil
      end
    else
      :error -> :chain_unavailable
    end
  end

  def limit_refusal(staking, "claim_regent", _), do: funded_regent(staking)

  def limit_refusal(staking, "claim_and_restake_regent", _) do
    with nil <- funded_regent(staking),
         {:ok, earned} <- atomic(staking.wallet_claimable_regent_raw),
         {:ok, capacity} <- atomic(staking.remaining_capacity_raw) do
      if earned > capacity, do: :amount_above_capacity
    else
      :error -> :chain_unavailable
      refused -> refused
    end
  end

  @doc """
  What the last Base reading says about each claim, keyed by action.

  A reason here is what decides whether a claim reads as available: every claim
  control stays clickable, every press sends the claim step the server built,
  and the contract decides the outcome. `nil` means the reading had nothing to say against that
  claim, so it is offered as available.
  """
  def available_claims(nil), do: Map.new(@claims, &{&1, :chain_unavailable})

  def available_claims(staking),
    do: Map.new(@claims, &{&1, limit_refusal(staking, &1, nil)})

  @doc """
  The most REGENT the last reading lets this wallet stake or unstake, or
  `:unavailable` when a figure it would be counted from could not be read.
  """
  def spendable(%{wallet_token_balance_raw: wallet, remaining_capacity_raw: capacity}, "stake") do
    with {:ok, wallet} <- atomic(wallet),
         {:ok, capacity} <- atomic(capacity) do
      min(wallet, capacity)
    else
      :error -> :unavailable
    end
  end

  def spendable(%{wallet_stake_balance_raw: staked}, "unstake") do
    case atomic(staked) do
      {:ok, staked} -> staked
      :error -> :unavailable
    end
  end

  def spendable(_, _), do: :unavailable

  # Nothing earned and an inventory too small to cover what was earned are
  # different facts, and the page says which one the reading found.
  defp funded_regent(staking) do
    with {:ok, earned} <- atomic(staking.wallet_claimable_regent_raw),
         {:ok, funded} <- atomic(staking.wallet_funded_claimable_regent_raw) do
      cond do
        earned == 0 -> :no_regent_rewards
        funded < earned -> :regent_rewards_not_funded
        true -> nil
      end
    else
      :error -> :chain_unavailable
    end
  end

  # A figure is an exact integer written out; nothing else, blank or
  # unavailable, is a number this reading can count with.
  defp atomic(value) when is_binary(value) do
    case Integer.parse(value) do
      {amount, ""} -> {:ok, amount}
      _ -> :error
    end
  end

  defp atomic(_value), do: :error
end
