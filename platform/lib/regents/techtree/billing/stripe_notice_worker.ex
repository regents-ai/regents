defmodule Regents.Techtree.Billing.StripeNoticeWorker do
  @moduledoc """
  Oban worker processing verified Techtree Stripe webhook notices on the
  `:techtree_stripe` queue (modeled 1:1 on `SiwaServer.Billing.NoticeWorker`).

  Always pull-verifies the object from Stripe via `StripeSync` before mutating
  order state; transient Stripe/network errors are retried automatically by Oban.
  """

  use Oban.Worker, queue: :techtree_stripe, max_attempts: 10

  alias Regents.Techtree.Billing.{StripeConfig, StripeSync}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"kind" => kind, "object_id" => id}}) when is_binary(id) do
    if StripeConfig.configured?() do
      act(kind, id)
    else
      {:cancel, :billing_not_configured}
    end
  end

  def perform(%Oban.Job{}), do: {:cancel, :invalid_args}

  defp act("checkout_session", id), do: map_result(StripeSync.sync_checkout_session(id))
  defp act("charge_refund", id), do: map_result(StripeSync.sync_charge_refund(id))
  defp act("refund", id), do: map_result(StripeSync.sync_refund(id))
  defp act("dispute_created", id), do: map_result(StripeSync.sync_dispute(id, :created))
  defp act("dispute_closed", id), do: map_result(StripeSync.sync_dispute(id, :closed))
  defp act(_unknown, _id), do: {:cancel, :unsupported_notice_kind}

  defp map_result({:ok, _outcome}), do: :ok
  defp map_result({:error, :billing_not_configured}), do: {:cancel, :billing_not_configured}
  defp map_result({:error, {status, msg}}) when status in [400, 404], do: {:cancel, {status, msg}}
  defp map_result({:error, reason}), do: {:error, reason}
end
