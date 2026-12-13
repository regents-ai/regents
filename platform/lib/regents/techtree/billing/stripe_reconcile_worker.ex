defmodule Regents.Techtree.Billing.StripeReconcileWorker do
  @moduledoc """
  Reconciles an unpaid `:awaiting_payment` Stripe Checkout order against Stripe's
  Checkout Session API (catching missed webhooks and releasing expired slots),
  modeled on `SiwaServer.Billing.ReconcileWorker`.
  """

  use Oban.Worker,
    queue: :techtree_stripe,
    max_attempts: 10,
    unique: [
      keys: [:order_id],
      period: :infinity,
      states: [:available, :scheduled, :executing, :retryable]
    ]

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Billing.{Stripe, StripeConfig, StripeSync}
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @sys %SystemActor{}

  @doc "Enqueues a Checkout reconciliation job for `order_id`."
  @spec enqueue(Ecto.UUID.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(order_id) when is_binary(order_id),
    do: %{order_id: order_id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => order_id}}) when is_binary(order_id) do
    if StripeConfig.configured?() do
      reconcile_order(order_id)
    else
      {:cancel, :billing_not_configured}
    end
  end

  def perform(%Oban.Job{}), do: {:cancel, :invalid_args}

  defp reconcile_order(order_id) do
    case Factory.get_bridge_order(order_id, actor: @sys) do
      {:ok, %Order{stripe_checkout_session_id: session_id} = order}
      when is_binary(session_id) and session_id != "" ->
        maybe_expire_and_sync(order, session_id)

      {:ok, _other} ->
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp maybe_expire_and_sync(order, session_id) do
    now = DateTime.utc_now()

    expired_locally? =
      order.state == :awaiting_payment and is_nil(order.paid_at) and
        match?(%DateTime{}, order.stripe_expires_at) and
        DateTime.compare(order.stripe_expires_at, now) != :gt

    if expired_locally? do
      # Best-effort expire at Stripe first so Stripe cannot accept a race click,
      # then pull-sync the authoritative Checkout Session (handles already-paid safely).
      _ = Stripe.expire_checkout_session(session_id)
    end

    case StripeSync.sync_checkout_session(session_id) do
      {:ok, _outcome} -> :ok
      {:error, :billing_not_configured} -> {:cancel, :billing_not_configured}
      {:error, {404, msg}} -> {:cancel, {404, msg}}
      {:error, reason} -> {:error, reason}
    end
  end
end
