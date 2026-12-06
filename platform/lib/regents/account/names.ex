defmodule Regents.Account.Names do
  @moduledoc """
  Preserved historical names, the claims a wallet may still make, and the one
  write: a free claim, recorded on this site and sent to no chain.
  """
  use Ash.Domain

  alias Regents.Account.Names.Allowance
  alias Regents.Account.Names.Claim
  alias Regents.Account.Names.PaymentCredit
  import Regents.AshDomain

  resources do
    register_resource(Claim)

    register_resource(Allowance)

    register_resource(PaymentCredit)
  end

  @label_rule ~r/\A[a-z0-9-]+\z/

  @doc "Recorded name evidence only; payment and entitlement fields remain private."
  def present(claim) do
    %{
      id: Integer.to_string(claim.id),
      name: claim.fqdn,
      ens_name: claim.ens_fqdn,
      owner_address: claim.owner_address,
      status: claim.claim_status,
      transaction: claim.tx_hash,
      ens_transaction: claim.ens_tx_hash,
      claimed_at: claim.created_at,
      ens_assigned_at: claim.ens_assigned_at
    }
  end

  @doc """
  How many names the actor's wallets may still claim: free claims granted at
  the snapshot and not yet used, and paid claims bought and not yet spent.
  """
  @spec claims_available(keyword()) ::
          {:ok, %{free: non_neg_integer(), paid: non_neg_integer()}} | {:error, term()}
  def claims_available(opts) do
    with {:ok, allowances} <- list_my_allowances(opts),
         {:ok, credits} <- list_my_payment_credits(opts) do
      {:ok,
       %{
         free: Enum.sum_by(allowances, &Kernel.max(&1.snapshot_total - &1.free_mints_used, 0)),
         paid: Enum.count(credits, &is_nil(&1.consumed_at))
       }}
    end
  end

  @doc """
  What stands in the way of claiming `label`, as sentences for the person
  typing it. An empty list means the label follows every rule.
  """
  @spec label_problems(String.t()) :: [String.t()]
  def label_problems(label) do
    [
      {String.length(label) < 3, "Use at least 3 characters."},
      {String.length(label) > 14, "Use at most 14 characters."},
      {not Regex.match?(@label_rule, label), "Use only lowercase letters, numbers and hyphens."},
      {String.starts_with?(label, "-") or String.ends_with?(label, "-"),
       "A name can’t start or end with a hyphen."}
    ]
    |> Enum.filter(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  @doc "Whether any recorded claim already holds `label`, in either form of the name."
  @spec label_claimed?(String.t(), keyword()) :: {:ok, boolean()} | {:error, term()}
  def label_claimed?(label, opts) do
    Claim
    |> Ash.Query.for_read(:holding_label, %{label: label}, opts)
    |> Ash.exists(opts)
  end

  delegate_interface(Regents.Account.Names.Claim, [
    {:can_claim_free_name, 2},
    {:can_claim_free_name, 3},
    {:can_claim_free_name, 4},
    {:can_claim_free_name?, 2},
    {:can_claim_free_name?, 3},
    {:can_claim_free_name?, 4},
    {:can_list_my_claims, 1},
    {:can_list_my_claims, 2},
    {:can_list_my_claims, 3},
    {:can_list_my_claims?, 1},
    {:can_list_my_claims?, 2},
    {:can_list_my_claims?, 3},
    {:changeset_to_claim_free_name, 1},
    {:changeset_to_claim_free_name, 2},
    {:changeset_to_claim_free_name, 3},
    {:claim_free_name, 1},
    {:claim_free_name, 2},
    {:claim_free_name, 3},
    {:claim_free_name!, 1},
    {:claim_free_name!, 2},
    {:claim_free_name!, 3},
    {:list_my_claims, 0},
    {:list_my_claims, 1},
    {:list_my_claims, 2},
    {:list_my_claims!, 0},
    {:list_my_claims!, 1},
    {:list_my_claims!, 2},
    {:query_to_list_my_claims, 0},
    {:query_to_list_my_claims, 1},
    {:query_to_list_my_claims, 2}
  ])

  delegate_interface(Regents.Account.Names.Allowance, [
    {:can_list_my_allowances, 1},
    {:can_list_my_allowances, 2},
    {:can_list_my_allowances, 3},
    {:can_list_my_allowances?, 1},
    {:can_list_my_allowances?, 2},
    {:can_list_my_allowances?, 3},
    {:can_use_free_claim, 2},
    {:can_use_free_claim, 3},
    {:can_use_free_claim, 4},
    {:can_use_free_claim?, 2},
    {:can_use_free_claim?, 3},
    {:can_use_free_claim?, 4},
    {:changeset_to_use_free_claim, 1},
    {:changeset_to_use_free_claim, 2},
    {:changeset_to_use_free_claim, 3},
    {:list_my_allowances, 0},
    {:list_my_allowances, 1},
    {:list_my_allowances, 2},
    {:list_my_allowances!, 0},
    {:list_my_allowances!, 1},
    {:list_my_allowances!, 2},
    {:query_to_list_my_allowances, 0},
    {:query_to_list_my_allowances, 1},
    {:query_to_list_my_allowances, 2},
    {:use_free_claim, 1},
    {:use_free_claim, 2},
    {:use_free_claim, 3},
    {:use_free_claim!, 1},
    {:use_free_claim!, 2},
    {:use_free_claim!, 3}
  ])

  delegate_interface(Regents.Account.Names.PaymentCredit, [
    {:can_list_my_payment_credits, 1},
    {:can_list_my_payment_credits, 2},
    {:can_list_my_payment_credits, 3},
    {:can_list_my_payment_credits?, 1},
    {:can_list_my_payment_credits?, 2},
    {:can_list_my_payment_credits?, 3},
    {:list_my_payment_credits, 0},
    {:list_my_payment_credits, 1},
    {:list_my_payment_credits, 2},
    {:list_my_payment_credits!, 0},
    {:list_my_payment_credits!, 1},
    {:list_my_payment_credits!, 2},
    {:query_to_list_my_payment_credits, 0},
    {:query_to_list_my_payment_credits, 1},
    {:query_to_list_my_payment_credits, 2}
  ])
end
