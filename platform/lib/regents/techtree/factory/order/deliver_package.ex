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

  @deliverable_states [:paid, :running, :awaiting_decision]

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
         :ok <- check_job(changeset.action.name, order, verified, job_id) do
      Ash.Changeset.before_action(changeset, fn changeset ->
        deliver_locked(changeset, verified, job_id)
      end)
    else
      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :package_bytes, message: message)
    end
  end

  defp check_job(:release_pilot, order, verified, job_id) do
    if order.state == :review and
         order.staged_sha256 == verified.sha256 and order.external_job_id == job_id and
         verified.manifest["job_id"] == job_id,
       do: :ok,
       else: {:error, "The package must match the staged factory job."}
  end

  defp check_job(:deliver, _order, _verified, _job_id),
    do: {:error, "Stage the factory result for founder review."}

  defp deliver_locked(changeset, verified, job_id) do
    with {:ok, locked} <-
           lock_deliverable_order(
             changeset.domain,
             changeset.data.id,
             verified.line,
             changeset.action.name
           ),
         {:ok, project} <- deliver_project(locked, verified) do
      changeset
      |> record_pilot_amount(locked, project)
      |> Ash.Changeset.force_change_attribute(:delivered_at, DateTime.utc_now())
      |> Ash.Changeset.force_change_attribute(:external_job_id, job_id)
      |> Ash.Changeset.force_change_attribute(:delivered_project_id, project.id)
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

  defp record_pilot_amount(changeset, order, project) do
    if Order.pilot?(order) do
      price = min(final_price(changeset, order, project.verdict), order.accepted_max_cents)

      changeset
      |> Ash.Changeset.force_change_attribute(:amount_due_cents, price)
      |> Ash.Changeset.force_change_attribute(:refund_cents, order.accepted_max_cents - price)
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

  defp lock_deliverable_order(domain, order_id, expected_line, action) do
    states = if action == :release_pilot, do: [:review], else: @deliverable_states

    case Order.lock_for_update!(domain, order_id) do
      %{state: state, delivered_project_id: nil, lane: ^expected_line} = locked
      when state in [:paid, :running, :awaiting_decision, :review] ->
        if state in states,
          do: {:ok, locked},
          else: {:conflict, :state, "Order cannot accept this delivery."}

      %{state: :delivered} ->
        {:conflict, :state, "Order has already been delivered."}

      %{state: state} when state not in @deliverable_states ->
        {:conflict, :state, "Order is in state #{state} and cannot accept a delivery."}

      %{lane: lane} when lane != expected_line ->
        {:conflict, :package_bytes,
         "Delivered package line (#{expected_line}) does not match the ordered lane (#{lane})."}

      _other ->
        {:conflict, :id, "Order no longer exists."}
    end
  end

  defp require_owner(%{human_account_id: id}) when is_integer(id), do: :ok

  defp require_owner(_order),
    do: {:error, "This order has no linked human_account_id to deliver a project to."}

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
