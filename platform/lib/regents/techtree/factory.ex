defmodule Regents.Techtree.Factory do
  @moduledoc """
  Techtree Uplift Factory order intake, state machine, and `OrderBridge`
  operator domain (`techtree_app.job_orders`).

  All callers (controllers, LiveViews, MCP tools) interact exclusively through
  these Ash domain code interfaces rather than calling `Ash.*` or `Repo.*`
  directly.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshPhoenix]
  import Regents.AshDomain
  require Logger

  alias Regents.Account.Actors.Admin
  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Account.Agents

  alias Regents.Techtree.Billing.{
    FileversePublishWorker,
    SelfServe,
    StripeRefundWorker
  }

  alias Regents.Techtree.Factory.{
    Fileverse,
    LiveTelemetry,
    Order,
    PilotAttemptNotes,
    PilotInvoice,
    PilotTrace,
    SkillsPromo
  }

  alias Regents.Techtree.Factory.Order.DeliverPackage
  alias Regents.Techtree.Projects.{Package, SpecializationVerification}

  @max_intake_bytes 5_242_880
  @max_intake_base64 4 * div(@max_intake_bytes + 2, 3) + 64

  resources do
    register_resource(Regents.Techtree.Factory.Order)
    register_resource(Regents.Techtree.Factory.Outreach)
  end

  @doc "The card promotion's terms, as each of its orders records them."
  @spec skills_promo_terms() :: String.t()
  defdelegate skills_promo_terms, to: SkillsPromo, as: :terms

  @doc """
  Reads a call-less x402 Skills Uplift order by `id`, returning only customer-safe
  public fields (never `@staff_fields` or internal COGS keys).
  """
  @spec get_x402_skills_order(Ecto.UUID.t()) :: {:ok, Order.t() | nil} | {:error, term()}
  def get_x402_skills_order(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> read_x402_skills_order(uuid, actor: %SystemActor{})
      :error -> {:ok, nil}
    end
  end

  def get_x402_skills_order(_id), do: {:ok, nil}

  @doc "Returns live promo slot usage (`max_slots`, `slots_used`, `slots_remaining`, `open`), gated by both slot count and aggregate internal COGS ceiling."
  @spec x402_promo_slot_status() :: {:ok, map()} | {:error, term()}
  def x402_promo_slot_status, do: self_serve_slot_status(:skills)

  @doc "Returns live self-serve slot usage for `:skills`, `:environments`, `:evals`, `:trace_autofa`, or `:codebase_rl`."
  @spec self_serve_slot_status(:skills | :environments | :evals | :trace_autofa | :codebase_rl) ::
          {:ok, map()} | {:error, term()}
  def self_serve_slot_status(lane)
      when lane in [:skills, :environments, :evals, :trace_autofa, :codebase_rl] do
    offer = SelfServe.offer_for_lane(lane)

    case list_x402_promo_slots(%{offer: offer}, actor: %SystemActor{}) do
      {:ok, orders} ->
        committed_cogs =
          Enum.reduce(orders, 0, fn o, acc -> acc + (o.cogs_cap_cents || 0) end)

        budget_available? =
          committed_cogs + SelfServe.cogs_cap_cents(lane) <=
            SelfServe.campaign_cogs_ceiling_cents(lane)

        {:ok, SelfServe.slot_summary(lane, length(orders), budget_available?)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Reserves an `:awaiting_payment` self-serve Stripe Checkout order idempotently
  keyed on `request_id` (both signed-in and call-less).
  """
  @spec prepare_stripe_order(map()) ::
          {:ok, Order.t()} | {:existing, Order.t()} | {:error, :request_conflict | term()}
  def prepare_stripe_order(attrs) when is_map(attrs) do
    request_id = field(attrs, :request_id)
    account_id = field(attrs, :human_account_id)
    offer = field(attrs, :offer) || Order.skills_x402_offer()
    sha = field(attrs, :material_sha256)

    case find_existing_stripe_order(request_id, account_id) do
      {:ok, %Order{} = existing} ->
        classify_existing_stripe_order(existing, offer, sha)

      :none ->
        create_or_recover_stripe_order(attrs, request_id, account_id, offer, sha)
    end
  end

  defp create_or_recover_stripe_order(attrs, request_id, account_id, offer, sha) do
    case Order.prepare_stripe_order(attrs, actor: %SystemActor{}) do
      {:ok, order} ->
        {:ok, order}

      {:error, error} ->
        recover_existing_stripe_order(request_id, account_id, offer, sha, error)
    end
  end

  defp recover_existing_stripe_order(request_id, account_id, offer, sha, error) do
    case find_existing_stripe_order(request_id, account_id) do
      {:ok, %Order{} = existing} -> classify_existing_stripe_order(existing, offer, sha)
      :none -> {:error, error}
    end
  end

  defp find_existing_stripe_order(request_id, account_id)
       when is_binary(request_id) and request_id != "" do
    res =
      if is_integer(account_id) do
        Order.read_by_request_id_for_account(account_id, request_id, actor: %SystemActor{})
      else
        Order.read_by_callless_request_id(request_id, actor: %SystemActor{})
      end

    case res do
      {:ok, %Order{} = existing} -> {:ok, existing}
      _ -> :none
    end
  end

  defp find_existing_stripe_order(_, _), do: :none

  defp classify_existing_stripe_order(existing, offer, sha) do
    if existing.offer == offer and existing.material_sha256 == sha and
         Order.stripe_rail?(existing) do
      {:existing, existing}
    else
      {:error, :request_conflict}
    end
  end

  @doc "Looks up an active or paid x402/MPP order by its durable credential `request_digest`."
  @spec find_x402_order_by_request_digest(String.t()) :: {:ok, Order.t() | nil} | {:error, term()}
  def find_x402_order_by_request_digest(digest) when is_binary(digest) and digest != "" do
    Order.read_x402_skills_order_by_request_digest(digest, actor: %SystemActor{})
  end

  def find_x402_order_by_request_digest(_), do: {:ok, nil}

  @doc "Records a broadcast transaction hash on a reserved `:awaiting_payment` x402/MPP order for timeout reconciliation."
  @spec record_pending_x402_tx_hash(Order.t(), String.t(), String.t() | nil) ::
          {:ok, Order.t()} | {:error, term()}
  def record_pending_x402_tx_hash(%Order{} = order, tx_hash, pending_ref \\ nil)
      when is_binary(tx_hash) and tx_hash != "" do
    attrs =
      %{payment_transaction_hash: tx_hash}
      |> then(fn m ->
        if is_binary(pending_ref) and pending_ref != "",
          do: Map.put(m, :pending_settlement_ref, pending_ref),
          else: m
      end)

    Order.record_pending_x402_tx_hash(order, attrs, actor: %SystemActor{})
  end

  @doc "PubSub topic for founder admin order monitoring updates."
  def admin_orders_topic, do: "techtree:pilot_payments"

  @doc "PubSub topic for a single human account's live order updates."
  def account_orders_topic(human_account_id) when is_integer(human_account_id),
    do: "techtree:account_orders:#{human_account_id}"

  @doc "PubSub topic for a single order's live progress and status updates (used by `/techtree/track/:id` and SSE streams)."
  def order_topic(order_id) when is_binary(order_id),
    do: "techtree:order:#{order_id}"

  @doc "Broadcasts an order update to the admin desk, the owning Privy account, and per-order live subscribers."
  def broadcast_order_update(%Order{} = order) do
    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      admin_orders_topic(),
      {:pilot_order_updated, order.id}
    )

    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      order_topic(order.id),
      {:order_updated, order.id}
    )

    if is_integer(order.human_account_id) do
      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        account_orders_topic(order.human_account_id),
        {:account_order_updated, order.id}
      )
    end

    _ = Regents.Techtree.Factory.OrderWebhookWorker.enqueue_if_applicable(order)

    :ok
  end

  @doc """
  Creates an immediately `:paid` `skills-pilot-x402-v1` order, idempotently
  keyed on `payment_transaction_hash` (at `payment_log_index: 0`), broadcasting
  live updates to both the admin desk and owning human account.
  """
  @spec open_x402_skills_order(map()) :: {:ok, Order.t()} | {:error, term()}
  def open_x402_skills_order(attrs) when is_map(attrs) do
    tx_hash = downcase_field(attrs, :payment_transaction_hash)
    payer = downcase_field(attrs, :payer_wallet)
    sha = field(attrs, :material_sha256)
    log_index = field(attrs, :payment_log_index) || 0
    attrs = maybe_resolve_wallet_account(attrs, payer)

    case find_existing_x402_order(tx_hash, log_index, payer, sha) do
      {:ok, existing} ->
        {:ok, existing}

      :conflict ->
        {:error, "This payment transaction hash is already recorded for another order."}

      :none ->
        create_or_recover_x402_order(attrs, tx_hash, log_index, payer, sha)
    end
  end

  @doc """
  Persists an `:awaiting_payment` `skills-pilot-x402-v1` order row BEFORE calling
  the x402 facilitator's `/settle` endpoint so DB outages, duplicate `request_id`
  submissions, or cross-machine retries fail cleanly before any USDC moves.
  """
  @spec prepare_x402_skills_order(map()) ::
          {:ok, Order.t()}
          | {:already_paid, Order.t()}
          | {:error, :duplicate_request_id | :settlement_pending | :payment_conflict | term()}
  def prepare_x402_skills_order(attrs) when is_map(attrs) do
    payer = downcase_field(attrs, :payer_wallet)
    sha = field(attrs, :material_sha256)
    payment_ref = field(attrs, :payment_reference)
    req_digest = field(attrs, :request_digest)
    attrs = maybe_resolve_wallet_account(attrs, payer)

    case Order.prepare_x402_skills_order(attrs, actor: %SystemActor{}) do
      {:ok, order} ->
        {:ok, order}

      {:error, error} ->
        classify_prepare_x402_error(payment_ref, req_digest, payer, sha, error)
    end
  end

  @doc """
  Transitions a reserved `:awaiting_payment` x402 order to `:paid` once the
  facilitator confirms on-chain settlement, and broadcasts live updates.
  """
  @spec complete_x402_skills_order(Order.t(), map()) :: {:ok, Order.t()} | {:error, term()}
  def complete_x402_skills_order(%Order{} = order, attrs) when is_map(attrs) do
    tx_hash = downcase_field(attrs, :payment_transaction_hash)
    log_index = field(attrs, :payment_log_index) || 0
    payer = downcase_field(attrs, :payer_wallet) || order.payer_wallet

    attrs =
      if is_nil(order.human_account_id) and is_binary(payer) and
           payer != "0x" <> String.duplicate("0", 40) do
        maybe_resolve_wallet_account(attrs, payer)
      else
        attrs
      end

    case Order.complete_x402_skills_order(order, attrs, actor: %SystemActor{}) do
      {:ok, paid_order} ->
        broadcast_order_update(paid_order)
        {:ok, paid_order}

      {:error, _} = error ->
        recover_existing_x402_order(
          tx_hash,
          log_index,
          payer,
          order.material_sha256,
          error
        )
    end
  end

  @doc """
  Cancels a reserved `:awaiting_payment` x402 order after an explicit pre-charge
  facilitator refusal, clearing `request_id` so the buyer can retry cleanly.
  """
  @spec cancel_unsettled_x402_order(Order.t()) :: {:ok, Order.t()} | {:error, term()}
  def cancel_unsettled_x402_order(%Order{} = order) do
    Order.cancel_unsettled_x402_order(order, %{}, actor: %SystemActor{})
  end

  @doc "Reads a delivered x402/MPP order's verified staged package bytes for status-token download."
  @spec get_x402_delivered_package(Ecto.UUID.t()) :: {:ok, Order.t() | nil} | {:error, term()}
  def get_x402_delivered_package(id) when is_binary(id) do
    Order.read_x402_delivered_package(id, actor: %SystemActor{})
  end

  @doc """
  Lists all non-intake Techtree orders owned by `account`, including both
  account-bound orders (`human_account_id == account.id`) and unclaimed
  self-serve x402/MPP orders whose `payer_wallet` matches a verified wallet
  linked to `account`.
  """
  @spec list_account_orders(map() | nil) :: {:ok, [Order.t()]} | {:error, term()}
  def list_account_orders(%{id: account_id} = account) when is_integer(account_id) do
    Order.read_account_orders_with_wallets(account_id, account_wallets(account),
      actor: %SystemActor{}
    )
  end

  def list_account_orders(_), do: {:ok, []}

  @doc """
  Reads one Techtree order owned by `account` (directly via `human_account_id`
  or via a verified linked wallet on an unclaimed self-serve x402/MPP order).
  """
  @spec get_account_order(map() | nil, Ecto.UUID.t()) :: {:ok, Order.t() | nil} | {:error, term()}
  def get_account_order(%{id: account_id} = account, id)
      when is_integer(account_id) and is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} ->
        Order.read_account_order_with_wallets(uuid, account_id, account_wallets(account),
          actor: %SystemActor{}
        )

      :error ->
        {:ok, nil}
    end
  end

  def get_account_order(_, _), do: {:ok, nil}

  @doc """
  Returns true when `account` owns `order` directly (`human_account_id`) or via
  a verified linked wallet on an unclaimed self-serve order.
  """
  @spec account_owns_order?(map() | nil, Order.t() | nil) :: boolean()
  def account_owns_order?(%{id: account_id}, %Order{human_account_id: owner_id})
      when is_integer(account_id) and is_integer(owner_id),
      do: account_id == owner_id

  def account_owns_order?(
        %{id: account_id} = account,
        %Order{human_account_id: nil, payer_wallet: payer} = order
      )
      when is_integer(account_id) and is_binary(payer) and payer != "" do
    Order.self_serve?(order) and String.downcase(String.trim(payer)) in account_wallets(account)
  end

  def account_owns_order?(_, _), do: false

  @doc """
  Loads the verified downloadable `.tar.gz` package for an order owned by
  `account` (either from its materialized `Project` or from the delivered
  self-serve `staged_archive`).
  """
  @spec load_account_order_package(map(), Ecto.UUID.t()) ::
          {:ok, map()} | {:not_delivered, atom()} | :not_found | {:error, term()}
  def load_account_order_package(%{id: account_id} = account, id)
      when is_integer(account_id) and is_binary(id) do
    case get_account_order(account, id) do
      {:ok, nil} ->
        :not_found

      {:ok, %Order{state: :delivered} = order} ->
        load_delivered_package_for_order(account, order)

      {:ok, %Order{state: state}} ->
        {:not_delivered, state}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def load_account_order_package(_, _), do: :not_found

  defp load_delivered_package_for_order(
         %{id: account_id} = account,
         %Order{delivered_project_id: project_id, human_account_id: account_id} = order
       )
       when is_binary(project_id) do
    case Regents.Techtree.Projects.get_my_package!(project_id, actor: Human.for_account(account)) do
      %{package: bytes, package_sha256: sha} = project when is_binary(bytes) ->
        {:ok,
         %{
           id: order.id,
           title: project.title || order.title || "skill-uplift",
           package: bytes,
           package_sha256: sha || Package.sha256(bytes)
         }}

      _ ->
        load_staged_order_package(order)
    end
  end

  defp load_delivered_package_for_order(_account, %Order{} = order),
    do: load_staged_order_package(order)

  defp load_staged_order_package(%Order{id: order_id, title: title}) do
    case get_x402_delivered_package(order_id) do
      {:ok, %{staged_archive: bytes, staged_sha256: sha}}
      when is_binary(bytes) and is_binary(sha) ->
        {:ok,
         %{
           id: order_id,
           title: title || "skill-uplift",
           package: bytes,
           package_sha256: sha
         }}

      {:ok, _} ->
        :not_found

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp account_wallets(%{wallet_addresses: wallets}) when is_list(wallets) do
    wallets
    |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.uniq()
  end

  defp account_wallets(_), do: []

  @doc """
  Reads an order's intake and staged archives for server-side Skill diff,
  preflight case inspection, and delivered tracking views. Callers MUST verify
  ownership (human account or valid HMAC `status_token`) before exposing derived
  fields.
  """
  @spec get_order_artifacts_for_insight(Ecto.UUID.t()) ::
          {:ok, Order.t() | nil} | {:error, term()}
  def get_order_artifacts_for_insight(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Order.read_order_artifacts_for_insight(uuid, actor: %SystemActor{})
      :error -> {:ok, nil}
    end
  end

  def get_order_artifacts_for_insight(_), do: {:ok, nil}

  @doc """
  Claims an unclaimed self-serve (`skills-pilot-x402-v1` or `environments-uplift-v1`)
  order into a signed-in Privy user's Regents account once ownership has been proved
  via `status_token`.

  If the order is already `:delivered` without a `delivered_project_id`, atomically
  materializes the customer's `Project` under a `FOR UPDATE` row lock so the
  `/techtree/projects/:id` view and download link are immediately available.
  """
  @spec claim_x402_order_for_human(Order.t(), Human.t()) :: {:ok, Order.t()} | {:error, term()}
  def claim_x402_order_for_human(%Order{} = order, %Human{human_account_id: account_id})
      when is_integer(account_id) do
    result =
      Order
      |> Ash.transact(fn ->
        claim_locked_self_serve_order(order.id, account_id)
      end)
      |> unwrap_transact_result()

    case result do
      {:ok, %Order{} = updated} ->
        broadcast_order_update(updated)
        {:ok, updated}

      error ->
        error
    end
  end

  def claim_x402_order_for_human(_, _),
    do: {:error, "Sign in with a Regents account to claim this order."}

  defp claim_locked_self_serve_order(order_id, account_id) do
    case Order.lock_for_update!(__MODULE__, order_id) do
      nil ->
        {:error, "Order no longer exists."}

      %Order{human_account_id: ^account_id} = already_owned ->
        {:ok, already_owned}

      %Order{human_account_id: other} when is_integer(other) ->
        {:error, "This order is already linked to another Regents account."}

      %Order{} = locked ->
        with {:ok, project_id} <- maybe_materialize_claimed_project(locked, account_id) do
          attrs = maybe_put_delivered_project(%{human_account_id: account_id}, project_id)
          Order.claim_x402_owner(locked, attrs, actor: %SystemActor{})
        end
    end
  end

  defp maybe_put_delivered_project(attrs, project_id) when is_binary(project_id),
    do: Map.put(attrs, :delivered_project_id, project_id)

  defp maybe_put_delivered_project(attrs, _project_id), do: attrs

  defp maybe_materialize_claimed_project(
         %Order{state: :delivered, delivered_project_id: nil} = order,
         account_id
       ) do
    case Order.read_x402_delivered_package(order.id, actor: %SystemActor{}) do
      {:ok, %{staged_archive: bytes}} when is_binary(bytes) ->
        case DeliverPackage.deliver_claimed_project(order, account_id, bytes) do
          {:ok, project_id} ->
            {:ok, project_id}

          {:error, reason} ->
            Logger.warning(
              "claim project materialization skipped for order=#{order.id}: #{inspect(reason)}"
            )

            {:ok, nil}
        end

      _ ->
        {:ok, nil}
    end
  end

  defp maybe_materialize_claimed_project(_order, _account_id), do: {:ok, nil}

  @doc "Resolves paired agent display names for a list of lowercase agent wallet addresses."
  @spec paired_agent_names([String.t()]) :: %{
          optional(String.t()) => %{name: String.t(), harness: term()}
        }
  def paired_agent_names(wallets) when is_list(wallets) do
    normalized =
      wallets
      |> Enum.filter(&(is_binary(&1) and &1 != ""))
      |> Enum.map(&String.downcase/1)
      |> Enum.uniq()

    if normalized == [] do
      %{}
    else
      lookup_pairings_by_wallets(normalized)
    end
  end

  def paired_agent_names(_), do: %{}

  defp lookup_pairings_by_wallets(wallets) do
    case Agents.pairings_by_wallets(wallets, actor: %SystemActor{}) do
      {:ok, pairings} ->
        Map.new(pairings, fn p ->
          {String.downcase(p.wallet), %{name: p.name, harness: p.harness}}
        end)

      _ ->
        %{}
    end
  end

  defp maybe_resolve_wallet_account(attrs, payer) when is_binary(payer) and payer != "" do
    if is_integer(field(attrs, :human_account_id)) do
      attrs
    else
      normalized = String.downcase(payer)

      case Regents.Account.Accounts.accounts_holding_wallets([normalized], actor: %SystemActor{}) do
        {:ok, [%{id: account_id}]} when is_integer(account_id) ->
          Map.put(attrs, :human_account_id, account_id)

        _ ->
          resolve_paired_agent_owner(attrs, normalized)
      end
    end
  end

  defp maybe_resolve_wallet_account(attrs, _payer), do: attrs

  defp resolve_paired_agent_owner(attrs, wallet) do
    case Agents.paired_person_for_agent_wallet(wallet, actor: %SystemActor{}) do
      {:ok, [%{human_account_id: account_id} | _]} when is_integer(account_id) ->
        attrs
        |> Map.put(:human_account_id, account_id)
        |> maybe_put_default_agent_wallet(wallet)

      _ ->
        attrs
    end
  end

  defp maybe_put_default_agent_wallet(attrs, wallet) do
    case field(attrs, :agent_wallet) do
      existing when is_binary(existing) and existing != "" -> attrs
      _ -> Map.put(attrs, :agent_wallet, wallet)
    end
  end

  defp downcase_field(attrs, key) do
    case field(attrs, key) do
      val when is_binary(val) -> String.downcase(val)
      other -> other
    end
  end

  defp create_or_recover_x402_order(attrs, tx_hash, log_index, payer, sha) do
    case create_x402_skills_order(attrs, actor: %SystemActor{}) do
      {:ok, order} ->
        broadcast_order_update(order)
        {:ok, order}

      {:error, _} = error ->
        recover_existing_x402_order(tx_hash, log_index, payer, sha, error)
    end
  end

  defp recover_existing_x402_order(tx_hash, log_index, payer, sha, error) do
    case find_existing_x402_order(tx_hash, log_index, payer, sha) do
      {:ok, existing} -> {:ok, existing}
      _ -> error
    end
  end

  defp classify_prepare_x402_error(payment_ref, req_digest, payer, sha, error) do
    case find_existing_x402(payment_ref, req_digest) do
      {:ok, %Order{} = existing} -> classify_existing_x402(existing, payer, sha)
      :none -> classify_unmatched_x402_error(error)
    end
  end

  defp find_existing_x402(payment_ref, req_digest) do
    case find_existing_x402_by_payment_ref(payment_ref) do
      {:ok, %Order{}} = found -> found
      :none -> find_existing_x402_by_request_digest(req_digest)
    end
  end

  defp classify_existing_x402(%Order{paid_at: %DateTime{}} = existing, payer, sha) do
    if existing.payer_wallet == payer and existing.material_sha256 == sha,
      do: {:already_paid, existing},
      else: {:error, :payment_conflict}
  end

  defp classify_existing_x402(%Order{state: :awaiting_payment}, _payer, _sha),
    do: {:error, :settlement_pending}

  defp classify_existing_x402(%Order{}, _payer, _sha), do: {:error, :payment_conflict}

  defp classify_unmatched_x402_error(error) do
    if duplicate_request_id_error?(error),
      do: {:error, :duplicate_request_id},
      else: {:error, error}
  end

  defp find_existing_x402_by_request_digest(digest) when is_binary(digest) and digest != "" do
    case Order.read_x402_skills_order_by_request_digest(digest, actor: %SystemActor{}) do
      {:ok, %Order{} = existing} -> {:ok, existing}
      _ -> :none
    end
  end

  defp find_existing_x402_by_request_digest(_), do: :none

  defp find_existing_x402_by_payment_ref(ref) when is_binary(ref) and ref != "" do
    case Order.read_x402_skills_order_by_payment_reference(ref, actor: %SystemActor{}) do
      {:ok, %Order{} = existing} -> {:ok, existing}
      _ -> :none
    end
  end

  defp find_existing_x402_by_payment_ref(_), do: :none

  defp duplicate_request_id_error?(%{errors: errors}) when is_list(errors) do
    Enum.any?(errors, &duplicate_request_id_error?/1)
  end

  defp duplicate_request_id_error?(%{field: field, message: msg})
       when field in [:request_id, :human_account_id] and is_binary(msg) do
    String.contains?(String.downcase(msg), "already been taken") or
      String.contains?(String.downcase(msg), "unique_pilot_request")
  end

  defp duplicate_request_id_error?(%{fields: fields, message: msg})
       when is_list(fields) and is_binary(msg) do
    :request_id in fields and
      (String.contains?(String.downcase(msg), "already been taken") or
         String.contains?(String.downcase(msg), "unique_pilot_request"))
  end

  defp duplicate_request_id_error?(%{message: msg}) when is_binary(msg) do
    String.contains?(String.downcase(msg), "unique_pilot_request")
  end

  defp duplicate_request_id_error?(_), do: false

  @doc """
  Publishes an order's initial Skill bundle to Fileverse.io (when configured)
  and saves `input_fileverse_ddoc_id`, `input_fileverse_url`, and sync status.
  """
  @spec publish_initial_fileverse(Order.t(), map(), keyword()) ::
          {:ok, Order.t()} | {:error, term()}
  def publish_initial_fileverse(%Order{} = order, inspection, opts \\ [])
      when is_map(inspection) do
    actor = Keyword.get(opts, :actor, %SystemActor{})

    with {:ok, meta} <- Fileverse.publish_initial_input(order, inspection, opts),
         {:ok, updated} <-
           record_fileverse_links(
             order,
             %{
               input_fileverse_ddoc_id: meta.ddoc_id,
               input_fileverse_url: meta.url,
               input_fileverse_sync_status: meta.sync_status
             },
             actor: actor
           ) do
      broadcast_order_update(updated)
      {:ok, updated}
    end
  end

  @doc """
  Publishes an order's staged or delivered uplift report and final Skill package
  to Fileverse.io (when configured) and saves `output_fileverse_*`.
  """
  @spec publish_final_fileverse(Order.t(), map(), keyword()) ::
          {:ok, Order.t()} | {:error, term()}
  def publish_final_fileverse(%Order{} = order, verified_or_payload, opts \\ [])
      when is_map(verified_or_payload) do
    actor = Keyword.get(opts, :actor, %SystemActor{})

    with {:ok, meta} <- Fileverse.publish_final_output(order, verified_or_payload, opts),
         {:ok, updated} <-
           record_fileverse_links(
             order,
             %{
               output_fileverse_ddoc_id: meta.ddoc_id,
               output_fileverse_url: meta.url,
               output_fileverse_sync_status: meta.sync_status
             },
             actor: actor
           ) do
      broadcast_order_update(updated)
      {:ok, updated}
    end
  end

  @doc """
  Refreshes pending Fileverse dDoc sync status & live `ddocs.new` URLs for an
  order's initial input and/or final output, or publishes them if missing.
  """
  @spec sync_order_fileverse(Order.t(), keyword()) :: {:ok, Order.t()} | {:error, term()}
  def sync_order_fileverse(%Order{} = order, opts \\ []) do
    actor = Keyword.get(opts, :actor, %SystemActor{})

    if Fileverse.configured?() do
      updates =
        %{}
        |> maybe_refresh_fileverse_slot(
          :input,
          order.input_fileverse_ddoc_id,
          order.input_fileverse_url,
          order.input_fileverse_sync_status,
          opts
        )
        |> maybe_refresh_fileverse_slot(
          :output,
          order.output_fileverse_ddoc_id,
          order.output_fileverse_url,
          order.output_fileverse_sync_status,
          opts
        )

      maybe_publish_missing_fileverse(order, updates, actor, opts)
    else
      {:error, "Fileverse.io is not configured (set FILEVERSE_API_URL and FILEVERSE_API_KEY)."}
    end
  end

  defp maybe_refresh_fileverse_slot(acc, _slot, nil, _url, _status, _opts), do: acc
  defp maybe_refresh_fileverse_slot(acc, _slot, "", _url, _status, _opts), do: acc

  defp maybe_refresh_fileverse_slot(acc, _slot, _ddoc_id, url, "synced", _opts)
       when is_binary(url) and url != "",
       do: acc

  defp maybe_refresh_fileverse_slot(acc, :input, ddoc_id, _url, _status, opts) do
    case Fileverse.refresh_ddoc(ddoc_id, opts) do
      {:ok, meta} ->
        acc
        |> Map.put(:input_fileverse_url, meta.url)
        |> Map.put(:input_fileverse_sync_status, meta.sync_status)

      _ ->
        acc
    end
  end

  defp maybe_refresh_fileverse_slot(acc, :output, ddoc_id, _url, _status, opts) do
    case Fileverse.refresh_ddoc(ddoc_id, opts) do
      {:ok, meta} ->
        acc
        |> Map.put(:output_fileverse_url, meta.url)
        |> Map.put(:output_fileverse_sync_status, meta.sync_status)

      _ ->
        acc
    end
  end

  defp maybe_publish_missing_fileverse(order, updates, actor, opts) do
    with {:ok, order} <-
           if(map_size(updates) > 0,
             do: record_fileverse_links(order, updates, actor: actor),
             else: {:ok, order}
           ),
         {:ok, order} <- ensure_initial_fileverse(order, actor, opts),
         {:ok, order} <- ensure_final_fileverse(order, actor, opts) do
      broadcast_order_update(order)
      {:ok, order}
    end
  end

  defp ensure_initial_fileverse(%{input_fileverse_ddoc_id: id} = order, _actor, _opts)
       when is_binary(id) and id != "",
       do: {:ok, order}

  defp ensure_initial_fileverse(order, actor, opts) do
    with {:ok, bytes} when is_binary(bytes) <- read_materials_for_fileverse(order.id, actor),
         {:ok, inspection} <-
           Package.inspect_skills_intake(bytes,
             allow_synthesized_env: order_synthesized_env?(order)
           ),
         {:ok, updated} <-
           publish_initial_fileverse(order, inspection, Keyword.put(opts, :actor, actor)) do
      {:ok, updated}
    else
      _ -> {:ok, order}
    end
  end

  defp ensure_final_fileverse(%{output_fileverse_ddoc_id: id} = order, _actor, _opts)
       when is_binary(id) and id != "",
       do: {:ok, order}

  defp ensure_final_fileverse(%{state: state} = order, actor, opts)
       when state in [:review, :delivered] do
    with {:ok, bytes} when is_binary(bytes) <- read_stage_for_fileverse(order.id, actor),
         {:ok, verified} <- Package.read(bytes, expected_line: order.lane),
         {:ok, updated} <-
           publish_final_fileverse(
             order,
             verified_fileverse_payload(verified, verified.sha256, order.handoff_explanation),
             Keyword.put(opts, :actor, actor)
           ) do
      {:ok, updated}
    else
      _ -> {:ok, order}
    end
  end

  defp ensure_final_fileverse(order, _actor, _opts), do: {:ok, order}

  defp read_materials_for_fileverse(id, %Admin{} = admin),
    do: pilot_review_materials(id, actor: admin)

  defp read_materials_for_fileverse(id, actor) do
    case get_bridge_materials(id, actor: actor) do
      {:ok, %{material_archive: bytes}} when is_binary(bytes) -> {:ok, bytes}
      _ -> :error
    end
  end

  defp read_stage_for_fileverse(id, %Admin{} = admin), do: pilot_review_package(id, actor: admin)
  defp read_stage_for_fileverse(_id, _actor), do: :error

  @doc """
  Records a customer-safe live pipeline progress update from `uplift-factory`
  and broadcasts it immediately to the admin desk, owning Privy account, and
  per-order live subscribers.
  """
  @spec push_order_progress(Order.t(), map(), keyword()) :: {:ok, Order.t()} | {:error, term()}
  def push_order_progress(%Order{} = order, attrs, opts \\ []) when is_map(attrs) do
    actor = Keyword.get(opts, :actor, %SystemActor{})
    now_iso = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    progress = LiveTelemetry.merge(order.live_progress, attrs, order.state, now_iso)

    case record_order_progress(order, %{live_progress: progress}, actor: actor) do
      {:ok, updated} ->
        broadcast_order_update(updated)
        {:ok, updated}

      error ->
        error
    end
  end

  @doc """
  Founder-initiated manual refund (e.g. `$1.00` promo refund across Base x402,
  Arc x402/MPP, or Tempo MPP) submitted from the web admin UI when selecting a job.
  """
  @spec issue_manual_refund(Order.t(), map(), keyword()) :: {:ok, Order.t()} | {:error, term()}
  def issue_manual_refund(%Order{} = order, attrs, actor: %Admin{} = admin) when is_map(attrs) do
    case record_manual_refund(order, attrs, actor: admin) do
      {:ok, updated} ->
        broadcast_order_update(updated)
        {:ok, updated}

      error ->
        error
    end
  end

  def issue_manual_refund(_, _, _), do: {:error, "Founder access required."}

  @doc """
  Founder-initiated automated Stripe refund trigger. For an open paid Stripe
  order, atomically cancels the order and marks `refund_state = :refund_due`
  before enqueuing `StripeRefundWorker`. For an already-closed order with an
  unpaid `refund_cents > 0`, enqueues `StripeRefundWorker` directly.
  """
  @spec trigger_stripe_refund(Order.t(), keyword()) :: {:ok, Oban.Job.t()} | {:error, String.t()}
  def trigger_stripe_refund(%Order{} = order, actor: %Admin{} = admin) do
    with :ok <- validate_stripe_refund_actor_and_rail(order, admin),
         {:ok, closed_order} <- ensure_stripe_order_closed_for_refund(order),
         :ok <- validate_closed_stripe_refund_ready(closed_order) do
      StripeRefundWorker.enqueue(closed_order.id)
    end
  end

  def trigger_stripe_refund(_, _), do: {:error, "Founder access required."}

  defp validate_stripe_refund_actor_and_rail(order, admin) do
    cond do
      not Regents.pilot_founder?(admin) ->
        {:error, "Founder access required."}

      not Order.stripe_rail?(order) ->
        {:error, "Automated Stripe refunds apply only to Stripe Checkout orders."}

      is_nil(order.paid_at) ->
        {:error, "Order has not been paid."}

      not is_nil(order.refunded_at) or order.refund_state == :refunded ->
        {:error, "This order has already been refunded."}

      true ->
        :ok
    end
  end

  defp ensure_stripe_order_closed_for_refund(%Order{state: state} = order)
       when state in [:delivered, :failed, :cancelled],
       do: {:ok, order}

  defp ensure_stripe_order_closed_for_refund(%Order{state: state} = order)
       when state in [:awaiting_payment, :paid, :running, :awaiting_decision, :review] do
    case Order.cancel_stripe_order_for_refund(order, %{}, actor: %SystemActor{}) do
      {:ok, %Order{} = cancelled} ->
        broadcast_order_update(cancelled)
        {:ok, cancelled}

      {:error, reason} ->
        {:error, format_error(reason, "Could not cancel the open order for Stripe refund.")}
    end
  end

  defp ensure_stripe_order_closed_for_refund(_order),
    do: {:error, "Close or cancel the order before triggering a Stripe refund."}

  defp validate_closed_stripe_refund_ready(order) do
    cond do
      not is_integer(order.refund_cents) or order.refund_cents <= 0 ->
        {:error, "No refund balance is due on this order."}

      not is_binary(order.stripe_payment_intent_id) or order.stripe_payment_intent_id == "" ->
        {:error, "Missing Stripe PaymentIntent ID; reconcile the Checkout session first."}

      true ->
        :ok
    end
  end

  @doc """
  Enqueues an idempotent `StripeRefundWorker` job when a closed Stripe-paid order
  has an unpaid `refund_cents > 0`. Safe no-op for non-Stripe or zero-refund orders.
  """
  @spec enqueue_stripe_refund_if_due(Order.t()) :: :ok
  def enqueue_stripe_refund_if_due(%Order{} = order) do
    if Order.stripe_rail?(order) and
         order.state in [:delivered, :failed, :cancelled] and
         not is_nil(order.paid_at) and
         is_nil(order.refunded_at) and
         is_integer(order.refund_cents) and
         order.refund_cents > 0 and
         is_binary(order.stripe_payment_intent_id) and
         order.stripe_payment_intent_id != "" do
      _ = StripeRefundWorker.enqueue(order.id)
    end

    :ok
  end

  def enqueue_stripe_refund_if_due(_), do: :ok

  defp find_existing_x402_order(tx_hash, log_index, payer, sha) when is_binary(tx_hash) do
    case read_x402_skills_order_by_tx(tx_hash, %{payment_log_index: log_index},
           actor: %SystemActor{}
         ) do
      {:ok, %{__struct__: Order} = existing} ->
        if existing.payer_wallet == payer and existing.material_sha256 == sha,
          do: {:ok, existing},
          else: :conflict

      _ ->
        :none
    end
  end

  defp find_existing_x402_order(_tx_hash, _log_index, _payer, _sha), do: :none

  def open_skills_promo(input, actor: %{human_account_id: owner_id} = actor)
      when is_integer(owner_id) do
    case Regents.Limits.spend(:techtree_enquiries, {:skills_promo, owner_id}) do
      :ok ->
        case create_skills_promo(input, actor: actor) do
          {:ok, order} ->
            broadcast_order_update(order)
            {:ok, order}

          {:error, _} = error ->
            replay_skills_promo_request(input, actor, error)
        end

      :limited ->
        replay_skills_promo_request(input, actor, {:error, "Too many uploads. Try again later."})
    end
  end

  def open_skills_promo(_, _), do: {:error, "Sign in to submit your Skill."}

  defp replay_skills_promo_request(input, actor, error) do
    with id when is_binary(id) <- field(input, :request_id),
         bytes when is_binary(bytes) and byte_size(bytes) <= @max_intake_bytes <-
           field(input, :material_archive),
         {:ok, %{__struct__: Order} = order} <- get_skills_promo_request(id, actor: actor),
         true <- order.material_sha256 == Package.sha256(bytes) do
      {:ok, order}
    else
      _ -> error
    end
  end

  def quote_skills_promo(order, attrs, opts) do
    with_locked_skills_promo(order, opts, fn current, actor ->
      if not is_nil(current.invoice_sent_at) and
           current.accepted_max_cents == field(attrs, :amount_cents) and
           SkillsPromo.checkout_url(current.stripe_payment_link, current.id) ==
             SkillsPromo.checkout_url(field(attrs, :stripe_payment_link), current.id) do
        {:ok, current}
      else
        save_skills_promo_quote(current, attrs, actor: actor)
      end
    end)
  end

  def confirm_skills_promo_payment(order, attrs, opts) do
    result = with_locked_skills_promo(order, opts, &confirm_payment(&1, attrs, &2))
    notify_verified(:charge, result)
  end

  defp confirm_payment(current, attrs, actor) do
    receipt = field(attrs, :receipt_reference)

    if not is_nil(current.paid_at) and current.legacy_receipt_ref == receipt and
         SkillsPromo.receipt_matches?(
           receipt,
           field(attrs, :client_reference_id),
           field(attrs, :amount_cents),
           field(attrs, :currency),
           current
         ) do
      {:ok, {:existing, current}}
    else
      with {:ok, updated} <- record_skills_promo_payment(current, attrs, actor: actor) do
        {:ok, {:recorded, updated}}
      end
    end
  end

  def confirm_skills_promo_refund(order, attrs, opts) do
    with_locked_skills_promo(order, opts, fn current, actor ->
      reference = field(attrs, :refund_reference)

      if not is_nil(current.refunded_at) and current.stripe_refund_reference == reference and
           SkillsPromo.refund_matches?(reference, field(attrs, :amount_cents), current) do
        {:ok, current}
      else
        record_skills_promo_refund(current, attrs, actor: actor)
      end
    end)
  end

  defp with_locked_skills_promo(%{__struct__: Order, id: id}, [actor: %Admin{} = actor], action) do
    if Regents.pilot_founder?(actor) do
      Order
      |> Ash.transact(fn -> locked_skills_promo(id, actor, action) end)
      |> unwrap_transact_result()
    else
      {:error, "Founder access required."}
    end
  end

  defp with_locked_skills_promo(_, _, _), do: {:error, "Founder access required."}

  defp unwrap_transact_result({:ok, {:ok, value}}), do: {:ok, value}
  defp unwrap_transact_result(other), do: other

  defp locked_skills_promo(id, actor, action) do
    with %{__struct__: Order} <- Order.lock_for_update!(__MODULE__, id),
         {:ok, %{__struct__: Order} = current} <- get_admin_pilot(id, actor: actor),
         true <- Order.skills_promo?(current) do
      action.(current, actor)
    else
      _ -> {:error, "Skills promo order unavailable."}
    end
  end

  defp field(attrs, name), do: Map.get(attrs, name, Map.get(attrs, Atom.to_string(name)))

  def open_pilot(input, opts) do
    case create_pilot(input, opts) do
      {:error, _} = error -> retry_open(input, opts, error)
      result -> result
    end
  end

  defp retry_open(input, opts, error) do
    params = Map.new(input, fn {key, value} -> {to_string(key), value} end)

    with {:ok, owner} <-
           Order.OpenPilot.owner(params["human_account_id"], params["payer_wallet"], opts[:actor]),
         {:ok, %{__struct__: Order, human_account_id: id} = existing} when id == owner.id <-
           prior_intake(params, owner.id, opts),
         true <- matching_intake?(existing, params) do
      {:ok, existing}
    else
      _ -> error
    end
  end

  defp prior_intake(%{"enquiry_id" => enquiry}, _, opts) when is_binary(enquiry),
    do: admin_pilot_by_enquiry(enquiry, opts)

  defp prior_intake(%{"request_id" => key}, id, opts) when is_binary(key),
    do: admin_pilot_by_key(id, key, opts)

  defp prior_intake(_, _, _), do: :error

  defp matching_intake?(order, params) do
    fields = [
      :title,
      :success,
      :enquiry_id,
      :customer_company,
      :customer_contact_name,
      :customer_contact_email
    ]

    matching_offer?(order, params) and
      Enum.all?(fields, &(Map.get(order, &1) == params[to_string(&1)])) and
      (is_nil(params["payer_wallet"]) or
         Regents.Chain.Address.equal?(order.payer_wallet, params["payer_wallet"]))
  end

  defp matching_offer?(order, params) do
    fee = params["diagnostic_fee_cents"] || if(order.lane == :skills, do: 2000)

    to_string(order.lane) == to_string(params["lane"] || "skills") and
      to_string(order.model_tier) == to_string(params["model_tier"]) and
      to_string(order.diagnostic_fee_cents) == to_string(fee)
  end

  def record_legacy_payment(order, attrs, opts) do
    case save_legacy_payment(order, attrs, opts) do
      {:error, _} = error -> replay_legacy_receipt(order.id, attrs, opts, error)
      result -> result
    end
  end

  defp replay_legacy_receipt(id, attrs, opts, error) do
    attrs = Map.new(attrs, fn {key, value} -> {to_string(key), value} end)

    with {:ok, %{__struct__: Order, offer: nil, paid_at: %DateTime{}} = paid} <-
           get_admin_pilot(id, opts),
         true <-
           paid.payment_reference == attrs["quote_payment_ref"],
         true <-
           paid.legacy_receipt_ref == attrs["receipt_reference"],
         true <- matching_receipt_time?(attrs["receipt_paid_at"], paid.paid_at) do
      {:ok, paid}
    else
      _ -> error
    end
  end

  defp matching_receipt_time?(nil, _), do: true
  defp matching_receipt_time?(%DateTime{} = time, paid), do: DateTime.compare(time, paid) == :eq

  defp matching_receipt_time?(time, paid) when is_binary(time) do
    case DateTime.from_iso8601(time) do
      {:ok, parsed, _} -> matching_receipt_time?(parsed, paid)
      _ -> false
    end
  end

  defp matching_receipt_time?(_, _), do: false

  def send_pilot_invoice(order, opts) do
    case record_pilot_invoice(order, opts) do
      {:error, _} = error ->
        case get_admin_pilot(order.id, opts) do
          {:ok, %{__struct__: Order, invoice_sent_at: %DateTime{}} = issued} -> {:ok, issued}
          _ -> error
        end

      result ->
        result
    end
  end

  def start_pilot(order, input, opts) do
    case record_start(order, input, opts) do
      {:error, _} = error ->
        with {:ok, %{__struct__: Order, started_at: %DateTime{}} = started} <-
               get_admin_pilot(order.id, opts),
             cap = Map.get(input, :cogs_cap_cents, input["cogs_cap_cents"]),
             true <- to_string(started.cogs_cap_cents) == to_string(cap) do
          {:ok, started}
        else
          _ -> error
        end

      result ->
        result
    end
  end

  def end_prepaid_pilot(order, opts) do
    case record_prestart_cancellation(order, opts) do
      {:ok, closed} ->
        enqueue_stripe_refund_if_due(closed)
        {:ok, closed}

      {:error, _} = error ->
        case get_admin_pilot(order.id, opts) do
          {:ok,
           %{
             __struct__: Order,
             state: :cancelled,
             started_at: nil,
             amount_due_cents: 0,
             refund_cents: refund,
             accepted_max_cents: refund
           } = closed}
          when is_integer(refund) ->
            enqueue_stripe_refund_if_due(closed)
            {:ok, closed}

          _ ->
            error
        end
    end
  end

  def approve_pilot_materials(order, opts) do
    with {:ok, bytes} <- pilot_review_materials(order.id, opts),
         {:ok, material} <- Package.check_intake_archive(bytes, intake_mode(order)),
         true <- material.sha256 == order.material_sha256 do
      approve_material_digest(order, %{reviewed_sha256: material.sha256}, opts)
    else
      false -> {:error, "Materials changed. Review the current upload."}
      error -> error
    end
  end

  def submit_pilot_materials(id, encoded, actor: actor) do
    with {:ok, %{__struct__: Order} = order} <- read_invoice(id, actor),
         true <- Order.pilot?(order) or not is_nil(order.quote_amount),
         true <- is_binary(encoded) and byte_size(encoded) <= @max_intake_base64,
         {:ok, bytes} <- Base.decode64(encoded),
         {:ok, material} <- Package.check_intake_archive(bytes, intake_mode(order)),
         {:ok, _} <- Ash.transact(Order, fn -> replace_materials(order.id, bytes, material) end) do
      read_invoice(id, actor)
    else
      {:error, error} -> {:error, error}
      _ -> {:error, "The order or material archive is unavailable."}
    end
  end

  defp intake_mode(%{offer: nil}), do: :intake

  defp intake_mode(%{lane: :skills} = order) do
    if order_synthesized_env?(order), do: :skills_pilot_synthesized, else: :skills_pilot
  end

  defp intake_mode(%{lane: lane}), do: lane

  defp order_synthesized_env?(%{runbook: %{env_mode: "synthesized_skill2env"}}), do: true
  defp order_synthesized_env?(%{runbook: %{"env_mode" => "synthesized_skill2env"}}), do: true
  defp order_synthesized_env?(_), do: false

  defp replace_materials(id, bytes, material) do
    case Order.lock_for_update!(__MODULE__, id) do
      %{state: state, started_at: nil} = order
      when state in [:awaiting_payment, :paid, :quoted] ->
        if order.material_sha256 == material.sha256,
          do: {:ok, order},
          else:
            save_pilot_materials(
              order,
              %{
                material_archive: bytes,
                material_sha256: material.sha256,
                material_size: material.size
              },
              actor: %SystemActor{}
            )

      _ ->
        {:error, "This pilot no longer accepts materials."}
    end
  end

  def pilot_review_materials(id, opts),
    do: file_bytes(read_pilot_materials(id, opts), :material_archive)

  def pilot_review_package(id, opts), do: file_bytes(read_pilot_stage(id, opts), :staged_archive)
  def pilot_review_trace(id, opts), do: file_bytes(read_founder_trace(id, opts), :staged_trace)

  def get_released_trace(id, opts),
    do: file_bytes(read_released_trace(id, opts), :staged_trace)

  def pilot_review_notes(%{__struct__: Order, trace_sha256: sha} = order, opts)
      when is_binary(sha) do
    case pilot_review_trace(order.id, opts) do
      {:ok, bytes} -> PilotAttemptNotes.for_review(bytes, order)
      _ -> []
    end
  end

  def pilot_review_notes(_, _), do: []

  defp file_bytes({:ok, %{__struct__: Order} = row}, field) do
    case Map.get(row, field) do
      bytes when is_binary(bytes) -> {:ok, bytes}
      _ -> {:error, "File unavailable."}
    end
  end

  defp file_bytes(_, _), do: {:error, "File unavailable."}

  def stage_pilot(order, %{job_id: job, sha256: sha, bytes: bytes} = payload,
        actor: %SystemActor{} = actor
      ) do
    with {:ok, verified} <-
           Package.read(bytes,
             expected_sha256: sha,
             expected_line: order.lane,
             skills_pilot?: Order.skills_pilot?(order),
             expected_order_id: if(Order.managed_pilot?(order), do: order.id),
             managed_lane?: Order.managed_pilot?(order) and order.lane != :skills
           ),
         true <- verified.manifest["job_id"] == job,
         {:ok, accounting} <- PilotTrace.failure(payload[:run_status], order),
         :ok <- PilotTrace.availability(payload[:trace], payload[:trace_unavailable]),
         {:ok, trace, trace_sha} <- PilotTrace.validate(payload[:trace], order, job) do
      case store_pilot_stage(
             order,
             %{
               external_job_id: job,
               staged_archive: bytes,
               staged_sha256: sha,
               staged_report: verified.report,
               staged_verdict: verified.manifest["verdict"],
               staged_trace: trace,
               trace_unavailable: payload[:trace_unavailable],
               trace_sha256: trace_sha,
               failure_accounting: accounting
             },
             actor: actor
           ) do
        {:ok, staged} ->
          staged =
            staged
            |> maybe_record_specialization_progress(verified.specialization_verification, actor)
            |> maybe_record_adoption_gate_progress(verified.adoption_gate, actor)
            |> maybe_publish_staged_fileverse(verified, sha, actor)

          final = maybe_auto_release_x402(staged, verified, bytes, sha, job, actor)
          broadcast_order_update(final)
          {:ok, final}

        error ->
          error
      end
    else
      false -> {:error, "The report belongs to a different factory job."}
      error -> error
    end
  end

  defp maybe_record_specialization_progress(order, nil, _actor), do: order

  defp maybe_record_specialization_progress(order, spec_verif, %SystemActor{} = actor) do
    summary = SpecializationVerification.public_summary(spec_verif) || %{}
    vetoed? = SpecializationVerification.hard_vetoed?(spec_verif)

    msg =
      cond do
        vetoed? ->
          reason = summary["veto_reason"] || "Methodological flaw flagged by independent auditor."
          "Independent auditor held package for review: #{reason}"

        summary["baseline_retained"] == true ->
          "Independent auditor passed: untuned baseline retained (#{summary["retention_reason"]})."

        true ->
          "Independent auditor passed (strategy: #{summary["strategy_class"]}, 0 flaws)."
      end

    attrs = %{
      stage: if(vetoed?, do: "review", else: "auditor"),
      message: msg,
      specialization_verification: spec_verif
    }

    case push_order_progress(order, attrs, actor: actor) do
      {:ok, updated} -> updated
      _ -> order
    end
  end

  defp maybe_record_adoption_gate_progress(order, nil, _actor), do: order

  defp maybe_record_adoption_gate_progress(order, %{} = gate, %SystemActor{} = actor) do
    label = gate["verdict_label"] || gate["verdict"] || "Verified"
    model = gate["target_model"]
    harness = gate["target_harness"]

    attrs = %{
      stage: "packaging",
      message: "Adoption Gate verified: #{label} on #{model} (#{harness}).",
      adoption_gate_v1: gate,
      target_harness: harness,
      skill_mode: "adoption_gate"
    }

    case push_order_progress(order, attrs, actor: actor) do
      {:ok, updated} -> updated
      _ -> order
    end
  end

  defp maybe_auto_release_x402(staged, verified, bytes, sha, job, %SystemActor{} = actor) do
    cond do
      SpecializationVerification.hard_vetoed?(verified.specialization_verification) ->
        Logger.warning(
          "self-serve auto-release blocked by independent auditor hard_veto for order_id=#{staged.id} offer=#{staged.offer}; leaving in :review."
        )

        staged

      Order.self_serve?(staged) and SelfServe.auto_release_enabled?(staged.offer) and
          is_nil(staged.disputed_at) ->
        verdict = verified.manifest["verdict"]

        baseline_retained? =
          SpecializationVerification.baseline_retained?(verified.specialization_verification)

        explanation = auto_release_explanation(verdict, baseline_retained?)

        input = %{
          handoff_explanation: explanation,
          include_trace: false,
          package_bytes: bytes,
          expected_sha256: sha,
          external_job_id: job
        }

        case release_pilot(staged, input, actor: actor) do
          {:ok, delivered} ->
            enqueue_stripe_refund_if_due(delivered)

            delivered
            |> maybe_publish_delivered_fileverse(bytes, actor)
            |> maybe_record_delivered_progress(verdict, actor)

          {:error, reason} ->
            Logger.warning(
              "self-serve auto-release failed for order_id=#{staged.id} offer=#{staged.offer}; leaving in :review for founder handoff. reason=#{inspect(reason)}"
            )

            staged
        end

      true ->
        staged
    end
  end

  defp maybe_record_delivered_progress(delivered, verdict, actor) do
    msg =
      case verdict do
        "improved" ->
          "Verified Skill Uplift package delivered (verdict: improved). Ready for download."

        other when is_binary(other) and other != "" ->
          "Verified Skill Uplift report delivered (verdict: #{other}). Ready for download."

        _ ->
          "Verified Skill Uplift package delivered. Ready for download."
      end

    case push_order_progress(delivered, %{stage: "delivered", message: msg}, actor: actor) do
      {:ok, updated} -> updated
      _ -> delivered
    end
  end

  defp auto_release_explanation(_verdict, true),
    do:
      "Automated verification complete: tuning did not beat the held-out baseline, so the untuned baseline was explicitly retained. Full manual refund eligibility applies under the promo terms."

  defp auto_release_explanation("improved", false),
    do:
      "Automated verification passed: the revised Skill improved held-out accuracy and passed package integrity checks."

  defp auto_release_explanation("not_improved", false),
    do:
      "Automated verification complete: the held-out comparison did not confirm an improvement over your original Skill. Full manual refund eligibility applies under the promo terms."

  defp auto_release_explanation("inconclusive", false),
    do:
      "Automated verification complete: the held-out comparison was statistically inconclusive. Full manual refund eligibility applies under the promo terms."

  defp auto_release_explanation(_, false),
    do:
      "Automated verification complete: your verified Skill Uplift package and report are ready."

  def handoff_pilot(order, attrs, actor: %Admin{} = admin) do
    case get_admin_pilot(order.id, actor: admin) do
      {:ok, %{__struct__: Order} = current} -> release_staged(current, attrs, admin)
      _ -> {:error, "Order unavailable."}
    end
  end

  def handoff_pilot(_, _, _), do: {:error, "Founder access required."}

  defp release_staged(%{state: :delivered} = order, attrs, _) do
    if Map.get(attrs, :handoff_explanation, attrs["handoff_explanation"]) ==
         order.handoff_explanation and
         (Map.get(attrs, :include_trace, attrs["include_trace"]) || false) in [
           order.include_trace,
           to_string(order.include_trace)
         ] do
      {:ok, order}
    else
      {:error, "This handoff has already been delivered."}
    end
  end

  defp release_staged(%{state: :review} = order, attrs, admin) do
    with {:ok, bytes} <- pilot_review_package(order.id, actor: admin) do
      input = %{
        handoff_explanation: Map.get(attrs, :handoff_explanation, attrs["handoff_explanation"]),
        include_trace: Map.get(attrs, :include_trace, attrs["include_trace"]) || false,
        actual_cost_cents: field(attrs, :actual_cost_cents),
        package_bytes: bytes,
        expected_sha256: order.staged_sha256,
        external_job_id: order.external_job_id
      }

      case release_pilot(order, input, actor: admin) do
        {:ok, delivered} ->
          enqueue_stripe_refund_if_due(delivered)
          delivered = maybe_publish_delivered_fileverse(delivered, bytes, admin)
          broadcast_order_update(delivered)
          {:ok, delivered}

        {:error, _} = original ->
          retry_handoff(order.id, attrs, admin, original)
      end
    end
  end

  defp release_staged(_, _, _), do: {:error, "Only a staged report can be released."}

  defp maybe_publish_staged_fileverse(staged, verified, sha, actor) do
    if Fileverse.configured?() do
      payload = verified_fileverse_payload(verified, sha, nil)
      publish_final_fileverse_or_keep(staged, payload, actor)
    else
      staged
    end
  end

  defp maybe_publish_delivered_fileverse(delivered, bytes, admin) do
    if Fileverse.configured?() and is_nil(delivered.output_fileverse_ddoc_id) do
      publish_delivered_bytes_to_fileverse(delivered, bytes, admin)
    else
      delivered
    end
  end

  defp publish_delivered_bytes_to_fileverse(delivered, bytes, admin) do
    case Package.read(bytes, expected_line: delivered.lane) do
      {:ok, verified} ->
        payload =
          verified_fileverse_payload(verified, verified.sha256, delivered.handoff_explanation)

        publish_final_fileverse_or_keep(delivered, payload, admin)

      _ ->
        delivered
    end
  end

  defp verified_fileverse_payload(verified, sha, handoff_explanation) do
    env = if is_map(verified.env_evolution), do: verified.env_evolution, else: nil

    files =
      %{}
      |> maybe_put_file("selected/SKILL.md", verified.selected_skill_md)
      |> maybe_put_file("SKILL.md.patch", verified.skill_patch)
      |> maybe_put_file(
        "env/initial/env_manifest.json",
        if(env && is_map(env["initial"]), do: Jason.encode!(env["initial"], pretty: true))
      )
      |> maybe_put_file(
        "env/final/env_manifest.json",
        if(env && is_map(env["final"]), do: Jason.encode!(env["final"], pretty: true))
      )
      |> maybe_put_file(
        "rerun/test.json",
        if(is_map(verified.rerun_test), do: Jason.encode!(verified.rerun_test, pretty: true))
      )

    %{
      verdict: verified.manifest["verdict"],
      sha256: sha,
      report: verified.report,
      files: files,
      env_evolution: env,
      handoff_explanation: handoff_explanation
    }
  end

  defp maybe_put_file(map, _path, nil), do: map
  defp maybe_put_file(map, _path, ""), do: map
  defp maybe_put_file(map, path, content) when is_binary(content), do: Map.put(map, path, content)

  defp publish_final_fileverse_or_keep(order, payload, actor) do
    case publish_final_fileverse(order, payload, actor: actor) do
      {:ok, linked} ->
        linked

      _ ->
        _ = FileversePublishWorker.enqueue(order.id, "final")
        order
    end
  end

  defp retry_handoff(id, attrs, admin, original) do
    case get_admin_pilot(id, actor: admin) do
      {:ok, %{state: :delivered} = delivered} -> release_staged(delivered, attrs, admin)
      _ -> original
    end
  end

  def authorize_pilot_payment(id, signature, expires, actor: actor) do
    with {:ok, %{__struct__: Order, state: :awaiting_payment, paid_at: nil} = order} <-
           get_my_order(id, actor: actor),
         {:ok, sealed} <- PilotInvoice.sealed_charge(order, signature, expires),
         {:ok, _} <- Ash.transact(Order, fn -> save_and_watch_payment(order, sealed) end) do
      get_my_order(id, actor: actor)
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _ -> {:error, "This order cannot accept a payment authorization."}
    end
  end

  defp save_and_watch_payment(order, sealed) do
    with {:ok, _} <-
           store_charge_authorization(order, %{payment_authorization: sealed},
             actor: %SystemActor{}
           ) do
      Regents.Techtree.Factory.PilotPaymentWatch.enqueue(order.id)
    end
  end

  def pilot_charge_authorization(id, actor: operator) do
    with {:ok, %{__struct__: Order} = order} <- authorization_order(id, actor: operator),
         %{} = invoice <- PilotInvoice.details(order) do
      authorization = PilotInvoice.open_charge(order)

      invoice =
        if authorization, do: %{invoice | typed_data: authorization.typed_data}, else: invoice

      {:ok, %{invoice: invoice, authorization: authorization}}
    else
      _ -> {:error, "Order unavailable."}
    end
  end

  def pilot_failure_payload(params, order, job) do
    with {:ok, status} <- PilotTrace.failure(params["run_status"], order),
         :ok <- PilotTrace.availability(params["trace"], params["trace_unavailable"]),
         {:ok, trace, sha} <- PilotTrace.validate(params["trace"], order, job) do
      {:ok,
       %{
         external_job_id: job,
         failure_accounting: status,
         staged_trace: trace,
         trace_sha256: sha,
         trace_unavailable: params["trace_unavailable"]
       }}
    end
  end

  def pilot_run_status(status, order), do: PilotTrace.failure(status, order)

  def pilot_refund(order), do: PilotInvoice.refund(order)

  def confirm_pilot_payment(id, hash, actor: actor), do: confirm(id, hash, actor, :charge)

  def confirm_pilot_refund(id, hash, actor: %SystemActor{} = actor),
    do: confirm(id, hash, actor, :refund)

  def confirm_pilot_refund(id, hash, actor: %Admin{} = actor),
    do: confirm(id, hash, actor, :refund)

  def confirm_pilot_refund(_, _, _), do: {:error, "Operator access required."}

  defp confirm(id, hash, actor, direction) do
    with {:ok, normalized} <- RegentChain.Abi.hash(hash),
         {:ok, %{__struct__: Order} = order} <- read_invoice(id, actor) do
      if recorded_hash(order, direction) == normalized,
        do: {:ok, order},
        else: verify_and_record(order, actor, direction, normalized)
    else
      _ -> {:error, "Order or transaction unavailable."}
    end
  end

  defp verify_and_record(order, actor, direction, hash) do
    with :ok <- admit_verification(actor),
         {:ok, receipt} <- PilotInvoice.verify(terms(order, direction), hash),
         {:ok, result} <-
           Ash.transact(Order, fn -> record_locked(order.id, direction, receipt) end) do
      notify_verified(direction, result)
    end
  end

  defp notify_verified(:charge, {:ok, {:recorded, order}}) do
    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      "techtree:pilot_payments",
      {:pilot_payment_verified, order.id}
    )

    {:ok, order}
  end

  defp notify_verified(_, {:ok, {_status, order}}), do: {:ok, order}
  defp notify_verified(_, result), do: result

  defp record_locked(id, direction, receipt) do
    order = Order.lock_for_update!(__MODULE__, id)

    if recorded_hash(order, direction) == receipt.hash do
      {:ok, {:existing, order}}
    else
      with {:ok, updated} <- record(order, direction, receipt), do: {:ok, {:recorded, updated}}
    end
  end

  defp read_invoice(id, %SystemActor{} = actor), do: get_bridge_order(id, actor: actor)
  defp read_invoice(id, %Admin{} = actor), do: get_admin_pilot(id, actor: actor)
  defp read_invoice(id, actor), do: get_my_order(id, actor: actor)

  defp admit_verification(%SystemActor{}), do: :ok

  defp admit_verification(%Admin{}), do: :ok

  defp admit_verification(actor) do
    case Regents.Limits.spend(:techtree_project_reads, "skills-payment:#{actor.human_account_id}") do
      :ok -> :ok
      _ -> {:error, "Too many verification requests. Try again in a moment."}
    end
  end

  defp terms(order, :charge), do: PilotInvoice.details(order)
  defp terms(order, :refund), do: PilotInvoice.refund(order)
  defp recorded_hash(order, :charge), do: order.payment_transaction_hash
  defp recorded_hash(order, :refund), do: order.refund_transaction_hash

  defp record(order, :charge, receipt) do
    attrs = %{payment_transaction_hash: receipt.hash, payment_log_index: receipt.log_index}

    case order.state do
      :awaiting_payment -> record_pilot_receipt(order, attrs, actor: %SystemActor{})
      :cancelled -> record_cancelled_payment(order, attrs, actor: %SystemActor{})
      _ -> {:error, "This order cannot accept another payment."}
    end
  end

  defp record(order, :refund, receipt) do
    record_pilot_refund(
      order,
      %{refund_transaction_hash: receipt.hash, refund_log_index: receipt.log_index},
      actor: %SystemActor{}
    )
  end

  @doc """
  Checks an HTTP `authorization` header list against the configured
  `:techtree_factory_operator_token` in constant time.
  """
  @spec authorize_operator_headers([String.t()]) ::
          :ok | {:error, :unconfigured | :unauthorized}
  def authorize_operator_headers(headers) do
    case {configured_operator_token(), bearer_token(headers)} do
      {nil, _provided} ->
        {:error, :unconfigured}

      {expected, provided} when is_binary(provided) ->
        if Plug.Crypto.secure_compare(provided, expected),
          do: :ok,
          else: {:error, :unauthorized}

      {_expected, nil} ->
        {:error, :unauthorized}
    end
  end

  @doc "Whether `headers` carry a valid factory operator Bearer token."
  @spec valid_operator_headers?([String.t()]) :: boolean()
  def valid_operator_headers?(headers), do: authorize_operator_headers(headers) == :ok

  defp configured_operator_token do
    case Application.get_env(:regents, :techtree_factory_operator_token) do
      token when is_binary(token) and byte_size(token) > 0 -> token
      _other -> nil
    end
  end

  defp bearer_token(["Bearer " <> token]), do: String.trim(token)
  defp bearer_token(_headers), do: nil

  @doc """
  Flattens an Ash error into a clean, user-safe message string with zero
  stacktraces or Ash Bread Crumbs.
  """
  @spec format_error(term(), String.t()) :: String.t()
  def format_error(error, fallback),
    do: Regents.Techtree.Factory.Order.format_error(error, fallback)

  delegate_interface(Regents.Techtree.Factory.Order, [
    {0..1,
     [
       :form_to_admin_pilot_by_enquiry,
       :form_to_admin_pilot_by_key,
       :form_to_authorization_order,
       :form_to_create_pilot,
       :form_to_create_skills_promo,
       :form_to_create_x402_skills_order,
       :form_to_get_admin_pilot,
       :form_to_get_bridge_materials,
       :form_to_get_bridge_order,
       :form_to_get_my_order,
       :form_to_get_order_for_project,
       :form_to_get_skills_promo_request,
       :form_to_list_admin_pilots,
       :form_to_list_bridge_orders,
       :form_to_list_my_orders,
       :form_to_list_pilot_refunds,
       :form_to_list_x402_promo_slots,
       :form_to_lock_order,
       :form_to_read_founder_trace,
       :form_to_read_pilot_materials,
       :form_to_read_pilot_stage,
       :form_to_read_released_trace,
       :form_to_read_x402_skills_order,
       :form_to_read_x402_skills_order_by_tx,
       :form_to_request_order
     ]},
    {0..2,
     [
       :changeset_to_create_pilot,
       :changeset_to_create_skills_promo,
       :changeset_to_create_x402_skills_order,
       :changeset_to_request_order,
       :create_pilot,
       :create_pilot!,
       :create_skills_promo,
       :create_skills_promo!,
       :create_x402_skills_order,
       :create_x402_skills_order!,
       :list_admin_pilots,
       :list_admin_pilots!,
       :list_bridge_orders,
       :list_bridge_orders!,
       :list_my_orders,
       :list_my_orders!,
       :list_pilot_refunds,
       :list_pilot_refunds!,
       :list_x402_promo_slots,
       :list_x402_promo_slots!,
       :query_to_list_admin_pilots,
       :query_to_list_bridge_orders,
       :query_to_list_my_orders,
       :query_to_list_pilot_refunds,
       :query_to_list_x402_promo_slots,
       :request_order,
       :request_order!
     ]},
    {1..2,
     [
       :form_to_adopt_pilot,
       :form_to_approve_material_digest,
       :form_to_approve_pilot_payment,
       :form_to_cancel_order,
       :form_to_check_order,
       :form_to_claim_order,
       :form_to_expire_order,
       :form_to_fail_order,
       :form_to_log_pilot_call,
       :form_to_mark_order_paid,
       :form_to_plan_adoption,
       :form_to_quote_order,
       :form_to_record_cancelled_payment,
       :form_to_record_fileverse_links,
       :form_to_record_handling,
       :form_to_record_manual_refund,
       :form_to_record_order_progress,
       :form_to_record_pilot_invoice,
       :form_to_record_pilot_receipt,
       :form_to_record_pilot_refund,
       :form_to_record_prestart_cancellation,
       :form_to_record_skills_promo_payment,
       :form_to_record_skills_promo_refund,
       :form_to_record_start,
       :form_to_refuse_order,
       :form_to_release_pilot,
       :form_to_report_adoption,
       :form_to_save_legacy_payment,
       :form_to_save_pilot_materials,
       :form_to_save_skills_promo_quote,
       :form_to_store_charge_authorization,
       :form_to_store_pilot_stage
     ]},
    {1..3,
     [
       :admin_pilot_by_enquiry,
       :admin_pilot_by_enquiry!,
       :adopt_pilot,
       :adopt_pilot!,
       :approve_material_digest,
       :approve_material_digest!,
       :approve_pilot_payment,
       :approve_pilot_payment!,
       :authorization_order,
       :authorization_order!,
       :can_create_pilot,
       :can_create_pilot?,
       :can_create_skills_promo,
       :can_create_skills_promo?,
       :can_create_x402_skills_order,
       :can_create_x402_skills_order?,
       :can_list_admin_pilots,
       :can_list_admin_pilots?,
       :can_list_bridge_orders,
       :can_list_bridge_orders?,
       :can_list_my_orders,
       :can_list_my_orders?,
       :can_list_pilot_refunds,
       :can_list_pilot_refunds?,
       :can_list_x402_promo_slots,
       :can_list_x402_promo_slots?,
       :can_request_order,
       :can_request_order?,
       :cancel_order,
       :cancel_order!,
       :changeset_to_adopt_pilot,
       :changeset_to_approve_material_digest,
       :changeset_to_approve_pilot_payment,
       :changeset_to_cancel_order,
       :changeset_to_check_order,
       :changeset_to_claim_order,
       :changeset_to_expire_order,
       :changeset_to_fail_order,
       :changeset_to_log_pilot_call,
       :changeset_to_mark_order_paid,
       :changeset_to_plan_adoption,
       :changeset_to_quote_order,
       :changeset_to_record_cancelled_payment,
       :changeset_to_record_fileverse_links,
       :changeset_to_record_handling,
       :changeset_to_record_manual_refund,
       :changeset_to_record_order_progress,
       :changeset_to_record_pilot_invoice,
       :changeset_to_record_pilot_receipt,
       :changeset_to_record_pilot_refund,
       :changeset_to_record_prestart_cancellation,
       :changeset_to_record_skills_promo_payment,
       :changeset_to_record_skills_promo_refund,
       :changeset_to_record_start,
       :changeset_to_refuse_order,
       :changeset_to_release_pilot,
       :changeset_to_report_adoption,
       :changeset_to_save_legacy_payment,
       :changeset_to_save_pilot_materials,
       :changeset_to_save_skills_promo_quote,
       :changeset_to_store_charge_authorization,
       :changeset_to_store_pilot_stage,
       :check_order,
       :check_order!,
       :claim_order,
       :claim_order!,
       :expire_order,
       :expire_order!,
       :fail_order,
       :fail_order!,
       :get_admin_pilot,
       :get_admin_pilot!,
       :get_bridge_materials,
       :get_bridge_materials!,
       :get_bridge_order,
       :get_bridge_order!,
       :get_my_order,
       :get_my_order!,
       :get_order_for_project,
       :get_order_for_project!,
       :get_skills_promo_request,
       :get_skills_promo_request!,
       :lock_order,
       :lock_order!,
       :log_pilot_call,
       :log_pilot_call!,
       :mark_order_paid,
       :mark_order_paid!,
       :plan_adoption,
       :plan_adoption!,
       :query_to_admin_pilot_by_enquiry,
       :query_to_authorization_order,
       :query_to_get_admin_pilot,
       :query_to_get_bridge_materials,
       :query_to_get_bridge_order,
       :query_to_get_my_order,
       :query_to_get_order_for_project,
       :query_to_get_skills_promo_request,
       :query_to_lock_order,
       :query_to_read_founder_trace,
       :query_to_read_pilot_materials,
       :query_to_read_pilot_stage,
       :query_to_read_released_trace,
       :query_to_read_x402_skills_order,
       :query_to_read_x402_skills_order_by_tx,
       :quote_order,
       :quote_order!,
       :read_founder_trace,
       :read_founder_trace!,
       :read_pilot_materials,
       :read_pilot_materials!,
       :read_pilot_stage,
       :read_pilot_stage!,
       :read_released_trace,
       :read_released_trace!,
       :read_x402_skills_order,
       :read_x402_skills_order!,
       :read_x402_skills_order_by_tx,
       :read_x402_skills_order_by_tx!,
       :record_cancelled_payment,
       :record_cancelled_payment!,
       :record_fileverse_links,
       :record_fileverse_links!,
       :record_handling,
       :record_handling!,
       :record_manual_refund,
       :record_manual_refund!,
       :record_order_progress,
       :record_order_progress!,
       :record_pilot_invoice,
       :record_pilot_invoice!,
       :record_pilot_receipt,
       :record_pilot_receipt!,
       :record_pilot_refund,
       :record_pilot_refund!,
       :record_prestart_cancellation,
       :record_prestart_cancellation!,
       :record_skills_promo_payment,
       :record_skills_promo_payment!,
       :record_skills_promo_refund,
       :record_skills_promo_refund!,
       :record_start,
       :record_start!,
       :refuse_order,
       :refuse_order!,
       :release_pilot,
       :release_pilot!,
       :report_adoption,
       :report_adoption!,
       :save_legacy_payment,
       :save_legacy_payment!,
       :save_pilot_materials,
       :save_pilot_materials!,
       :save_skills_promo_quote,
       :save_skills_promo_quote!,
       :store_charge_authorization,
       :store_charge_authorization!,
       :store_pilot_stage,
       :store_pilot_stage!
     ]},
    {2..4,
     [
       :admin_pilot_by_key,
       :admin_pilot_by_key!,
       :can_admin_pilot_by_enquiry,
       :can_admin_pilot_by_enquiry?,
       :can_adopt_pilot,
       :can_adopt_pilot?,
       :can_approve_material_digest,
       :can_approve_material_digest?,
       :can_approve_pilot_payment,
       :can_approve_pilot_payment?,
       :can_authorization_order,
       :can_authorization_order?,
       :can_cancel_order,
       :can_cancel_order?,
       :can_check_order,
       :can_check_order?,
       :can_claim_order,
       :can_claim_order?,
       :can_expire_order,
       :can_expire_order?,
       :can_fail_order,
       :can_fail_order?,
       :can_get_admin_pilot,
       :can_get_admin_pilot?,
       :can_get_bridge_materials,
       :can_get_bridge_materials?,
       :can_get_bridge_order,
       :can_get_bridge_order?,
       :can_get_my_order,
       :can_get_my_order?,
       :can_get_order_for_project,
       :can_get_order_for_project?,
       :can_get_skills_promo_request,
       :can_get_skills_promo_request?,
       :can_lock_order,
       :can_lock_order?,
       :can_log_pilot_call,
       :can_log_pilot_call?,
       :can_mark_order_paid,
       :can_mark_order_paid?,
       :can_plan_adoption,
       :can_plan_adoption?,
       :can_quote_order,
       :can_quote_order?,
       :can_read_founder_trace,
       :can_read_founder_trace?,
       :can_read_pilot_materials,
       :can_read_pilot_materials?,
       :can_read_pilot_stage,
       :can_read_pilot_stage?,
       :can_read_released_trace,
       :can_read_released_trace?,
       :can_read_x402_skills_order,
       :can_read_x402_skills_order?,
       :can_read_x402_skills_order_by_tx,
       :can_read_x402_skills_order_by_tx?,
       :can_record_cancelled_payment,
       :can_record_cancelled_payment?,
       :can_record_fileverse_links,
       :can_record_fileverse_links?,
       :can_record_handling,
       :can_record_handling?,
       :can_record_manual_refund,
       :can_record_manual_refund?,
       :can_record_order_progress,
       :can_record_order_progress?,
       :can_record_pilot_invoice,
       :can_record_pilot_invoice?,
       :can_record_pilot_receipt,
       :can_record_pilot_receipt?,
       :can_record_pilot_refund,
       :can_record_pilot_refund?,
       :can_record_prestart_cancellation,
       :can_record_prestart_cancellation?,
       :can_record_skills_promo_payment,
       :can_record_skills_promo_payment?,
       :can_record_skills_promo_refund,
       :can_record_skills_promo_refund?,
       :can_record_start,
       :can_record_start?,
       :can_refuse_order,
       :can_refuse_order?,
       :can_release_pilot,
       :can_release_pilot?,
       :can_report_adoption,
       :can_report_adoption?,
       :can_save_legacy_payment,
       :can_save_legacy_payment?,
       :can_save_pilot_materials,
       :can_save_pilot_materials?,
       :can_save_skills_promo_quote,
       :can_save_skills_promo_quote?,
       :can_store_charge_authorization,
       :can_store_charge_authorization?,
       :can_store_pilot_stage,
       :can_store_pilot_stage?,
       :query_to_admin_pilot_by_key
     ]},
    {3..5, [:can_admin_pilot_by_key, :can_admin_pilot_by_key?]}
  ])

  delegate_interface(Regents.Techtree.Factory.Outreach, [
    {0..1,
     [
       :form_to_create_pilot_outreach,
       :form_to_get_pilot_outreach,
       :form_to_list_pilot_outreach
     ]},
    {0..2,
     [
       :changeset_to_create_pilot_outreach,
       :create_pilot_outreach,
       :create_pilot_outreach!,
       :list_pilot_outreach,
       :list_pilot_outreach!,
       :query_to_list_pilot_outreach
     ]},
    {1..2, [:form_to_update_pilot_outreach]},
    {1..3,
     [
       :can_create_pilot_outreach,
       :can_create_pilot_outreach?,
       :can_list_pilot_outreach,
       :can_list_pilot_outreach?,
       :changeset_to_update_pilot_outreach,
       :get_pilot_outreach,
       :get_pilot_outreach!,
       :query_to_get_pilot_outreach,
       :update_pilot_outreach,
       :update_pilot_outreach!
     ]},
    {2..4,
     [
       :can_get_pilot_outreach,
       :can_get_pilot_outreach?,
       :can_update_pilot_outreach,
       :can_update_pilot_outreach?
     ]}
  ])
end
