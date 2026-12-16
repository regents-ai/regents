defmodule Regents.Techtree.Factory.Order.DeliverPackage do
  @moduledoc """
  Verifies an uploaded `uplift-package/1` or `uplift-package/2` archive outside
  the database transaction (single SHA-256 hash, single-pass zero-copy tar
  verification, strict `manifest["line"] == order.lane` check), then acquires a
  row-level `FOR UPDATE` lock inside the transaction before creating the
  customer's `Regents.Techtree.Projects.Project` and marking the order
  `:delivered`.
  """

  use Ash.Resource.Change

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory.{Order, SkillsPromo}
  alias Regents.Techtree.Projects
  alias Regents.Techtree.Projects.Package

  @impl true
  def change(changeset, _opts, _context) do
    order = changeset.data
    bytes = Ash.Changeset.get_argument(changeset, :package_bytes)
    expected_sha = Ash.Changeset.get_argument(changeset, :expected_sha256)
    job_id = Ash.Changeset.get_argument(changeset, :external_job_id)

    with :ok <- require_owner(order),
         {:ok, verified} <-
           Package.read(bytes,
             expected_sha256: expected_sha,
             expected_line: order.lane,
             skills_pilot?: Order.skills_pilot?(order),
             expected_order_id: if(Order.managed_pilot?(order), do: order.id),
             managed_lane?: Order.managed_pilot?(order) and order.lane != :skills
           ),
         :ok <- check_job(order, verified, job_id) do
      changeset
      |> Ash.Changeset.before_action(fn changeset ->
        deliver_locked(changeset, verified, job_id)
      end)
      |> maybe_ingest_trace_autofa(order, bytes)
    else
      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :package_bytes, message: message)
    end
  end

  defp check_job(order, verified, job_id) do
    if order.state == :review and
         order.staged_sha256 == verified.sha256 and order.external_job_id == job_id and
         verified.manifest["job_id"] == job_id,
       do: :ok,
       else: {:error, "The package must match the staged factory job."}
  end

  defp deliver_locked(changeset, verified, job_id) do
    with {:ok, locked} <-
           lock_deliverable_order(
             changeset.domain,
             changeset.data.id,
             verified.line
           ),
         {:ok, delivered_project_id, verdict} <- deliver_or_keep_wallet_package(locked, verified) do
      changeset
      |> record_pilot_amount(locked, verdict)
      |> Ash.Changeset.force_change_attribute(:delivered_at, DateTime.utc_now())
      |> Ash.Changeset.force_change_attribute(:external_job_id, job_id)
      |> maybe_put_delivered_project_id(delivered_project_id)
    else
      {:conflict, field, message} ->
        Ash.Changeset.add_error(changeset, field: field, message: message)

      {:error, error} ->
        Ash.Changeset.add_error(changeset,
          field: :package_bytes,
          message: Order.format_error(error, "Package could not be verified and saved.")
        )
    end
  end

  defp maybe_put_delivered_project_id(changeset, nil), do: changeset

  defp maybe_put_delivered_project_id(changeset, project_id) do
    Ash.Changeset.force_change_attribute(changeset, :delivered_project_id, project_id)
  end

  defp record_pilot_amount(changeset, order, verdict) do
    if Order.pilot?(order) do
      price = min(final_price(changeset, order, verdict), order.accepted_max_cents)
      refund = order.accepted_max_cents - price
      refund_state = if refund > 0, do: :refund_due, else: :not_due

      changeset
      |> Ash.Changeset.force_change_attribute(:amount_due_cents, price)
      |> Ash.Changeset.force_change_attribute(:refund_cents, refund)
      |> Ash.Changeset.force_change_attribute(:refund_state, refund_state)
    else
      changeset
    end
  end

  defp final_price(changeset, order, verdict) do
    cond do
      Order.skills_promo?(order) ->
        cost = Ash.Changeset.get_argument(changeset, :actual_cost_cents)
        SkillsPromo.final_price(order, verdict, cost)

      Regents.Techtree.Factory.Offer.accepted?(order.lane, verdict) ->
        order.accepted_max_cents

      true ->
        order.diagnostic_fee_cents || 2000
    end
  end

  defp lock_deliverable_order(domain, order_id, expected_line) do
    case Order.lock_for_update!(domain, order_id) do
      %{state: :review, delivered_project_id: nil, lane: ^expected_line} = locked ->
        {:ok, locked}

      %{state: :delivered} ->
        {:conflict, :state, "Order has already been delivered."}

      %{state: :review, lane: lane} when lane != expected_line ->
        {:conflict, :package_bytes,
         "Delivered package line (#{expected_line}) does not match the ordered lane (#{lane})."}

      %{state: state} ->
        {:conflict, :state, "Order is in state #{state} and cannot accept a delivery."}

      _other ->
        {:conflict, :id, "Order no longer exists."}
    end
  end

  defp require_owner(%{human_account_id: id}) when is_integer(id), do: :ok

  defp require_owner(order) do
    if Order.self_serve?(order),
      do: :ok,
      else: {:error, "This order has no linked human_account_id to deliver a project to."}
  end

  defp deliver_or_keep_wallet_package(%{human_account_id: id} = order, verified)
       when is_integer(id) do
    with {:ok, project} <- deliver_project(order, verified) do
      {:ok, project.id, project.verdict}
    end
  end

  defp deliver_or_keep_wallet_package(order, verified) do
    if Order.self_serve?(order) do
      verdict = parse_verdict_atom(verified.manifest["verdict"])
      {:ok, nil, verdict}
    else
      {:error, "This order has no linked human_account_id to deliver a project to."}
    end
  end

  @doc """
  Materializes a customer `Project` when a signed-in user claims an already
  `:delivered` permissionless self-serve order whose `delivered_project_id` is nil.
  """
  @spec deliver_claimed_project(Order.t(), integer(), binary()) ::
          {:ok, Ecto.UUID.t()} | {:error, term()}
  def deliver_claimed_project(%Order{} = order, human_account_id, bytes)
      when is_integer(human_account_id) and is_binary(bytes) do
    with {:ok, verified} <-
           Package.read(bytes,
             expected_sha256: order.staged_sha256,
             expected_line: order.lane,
             skills_pilot?: Order.skills_pilot?(order),
             expected_order_id: if(Order.managed_pilot?(order), do: order.id),
             managed_lane?: Order.managed_pilot?(order) and order.lane != :skills
           ),
         {:ok, project} <-
           deliver_project(%{order | human_account_id: human_account_id}, verified) do
      {:ok, project.id}
    end
  end

  defp parse_verdict_atom("improved"), do: :improved
  defp parse_verdict_atom("inconclusive"), do: :inconclusive
  defp parse_verdict_atom("not_improved"), do: :not_improved
  defp parse_verdict_atom("pass_bar_met"), do: :pass_bar_met
  defp parse_verdict_atom("pass_bar_not_met"), do: :pass_bar_not_met
  defp parse_verdict_atom("completed"), do: :completed
  defp parse_verdict_atom("insufficient_tasks"), do: :insufficient_tasks
  defp parse_verdict_atom(_), do: :inconclusive

  defp maybe_ingest_trace_autofa(changeset, %Order{offer: "trace-autofa-v1"}, bytes)
       when is_binary(bytes) do
    Ash.Changeset.after_action(changeset, fn _cs, delivered ->
      safe_ingest_trace_autofa(delivered, bytes)
      {:ok, delivered}
    end)
  end

  defp maybe_ingest_trace_autofa(changeset, _order, _bytes), do: changeset

  defp safe_ingest_trace_autofa(order, bytes) do
    case :erl_tar.extract({:binary, bytes}, [:compressed, :memory]) do
      {:ok, entries} ->
        files = Map.new(entries, fn {path, content} -> {to_string(path), content} end)
        _ = Regents.Techtree.Diagnostics.Ingest.ingest_from_package(order, files)
        :ok

      _ ->
        :ok
    end
  rescue
    _ -> :ok
  end

  defp deliver_project(order, verified) do
    customer_name =
      order.customer_contact_name ||
        order.customer_company ||
        order.agent_wallet ||
        "Techtree Customer"

    Projects.deliver_project(
      %{
        human_account_id: order.human_account_id,
        customer_name: String.slice(customer_name, 0, 200),
        delivered_by_name: "Uplift Factory",
        verified_package: verified,
        expected_sha256: verified.sha256,
        expected_line: order.lane
      },
      actor: %SystemActor{}
    )
  end
end
