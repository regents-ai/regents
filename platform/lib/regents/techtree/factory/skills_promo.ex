defmodule Regents.Techtree.Factory.SkillsPromo do
  @moduledoc false

  alias Ash.Changeset
  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Projects.Package

  @terms "Pay the quoted maximum by card. You get a report you can rerun. The final price covers our costs up to your quote. A valid diagnostic costs at most $20. If we cannot deliver a valid report, you get a full refund."

  @doc "The card promotion's terms, as each order records them."
  @spec terms() :: String.t()
  def terms, do: @terms

  def prepare(changeset, %{actor: actor}) when is_map(actor) do
    bytes = Changeset.get_argument(changeset, :material_archive)

    with {:ok, owner_id, wallet} <- promo_requester(actor),
         {:ok, %{sha256: sha, size: size}} <- Package.check_intake_archive(bytes, :skills_pilot) do
      changeset
      |> Changeset.force_change_attribute(:human_account_id, owner_id)
      |> maybe_put_agent_wallet(wallet)
      |> Changeset.force_change_attribute(:material_archive, bytes)
      |> Changeset.force_change_attribute(:material_sha256, sha)
      |> Changeset.force_change_attribute(:material_size, size)
      |> Changeset.force_change_attribute(:commercial_terms, @terms)
    else
      :unauthenticated ->
        Changeset.add_error(changeset,
          field: :material_archive,
          message: "Sign in to upload a Skill."
        )

      {:error, problem} ->
        Changeset.add_error(changeset, field: :material_archive, message: problem)
    end
  end

  def prepare(changeset, _),
    do:
      Changeset.add_error(changeset,
        field: :material_archive,
        message: "Sign in to upload a Skill."
      )

  defp promo_requester(%Human{human_account_id: owner_id}) when is_integer(owner_id),
    do: {:ok, owner_id, nil}

  defp promo_requester(%{role: :agent, human_account_id: owner_id, wallet_address: wallet})
       when is_integer(owner_id) and is_binary(wallet),
       do: {:ok, owner_id, String.downcase(wallet)}

  defp promo_requester(_), do: :unauthenticated

  defp maybe_put_agent_wallet(changeset, nil), do: changeset

  defp maybe_put_agent_wallet(changeset, wallet),
    do: Changeset.force_change_attribute(changeset, :agent_wallet, wallet)

  def quote(changeset, _) do
    case quote_attributes(changeset) do
      {:ok, attrs} ->
        Enum.reduce(attrs, changeset, fn {key, value}, acc ->
          Changeset.force_change_attribute(acc, key, value)
        end)

      {:error, field, message} ->
        Changeset.add_error(changeset, field: field, message: message)
    end
  end

  def quote_attributes(changeset) do
    amount = Changeset.get_argument(changeset, :amount_cents)
    link = Changeset.get_argument(changeset, :stripe_payment_link)

    with true <- is_integer(amount) and amount > 0,
         {:ok, normalized} <- payment_link(link) do
      {:ok,
       %{
         stripe_payment_link: normalized,
         accepted_max_cents: amount,
         diagnostic_fee_cents: min(amount, 2000),
         cogs_limit_cents: min(amount, Order.pilot_cogs_max_cents())
       }}
    else
      false ->
        {:error, :amount_cents, "Enter a positive USD price."}

      :error ->
        {:error, :stripe_payment_link, "Paste a Stripe Payment Link from buy.stripe.com."}
    end
  end

  def record_payment(changeset, _) do
    order = changeset.data
    checkout_id = Changeset.get_argument(changeset, :receipt_reference)
    reference = Changeset.get_argument(changeset, :client_reference_id)
    amount = Changeset.get_argument(changeset, :amount_cents)
    currency = Changeset.get_argument(changeset, :currency)

    if order.state in [:awaiting_payment, :cancelled] and is_binary(order.stripe_payment_link) and
         receipt_matches?(checkout_id, reference, amount, currency, order) do
      changeset =
        changeset
        |> Changeset.force_change_attribute(:legacy_receipt_ref, checkout_id)
        |> Changeset.force_change_attribute(:paid_at, DateTime.utc_now())

      if order.state == :cancelled do
        changeset
        |> Changeset.force_change_attribute(:amount_due_cents, 0)
        |> Changeset.force_change_attribute(:refund_cents, amount)
      else
        changeset
      end
    else
      Changeset.add_error(changeset,
        field: :receipt_reference,
        message: "Use a paid Stripe Checkout receipt in USD for this order and exact quote."
      )
    end
  end

  def receipt_matches?(receipt, reference, amount, currency, order) do
    reference == order.id and currency == "usd" and amount == order.accepted_max_cents and
      is_integer(amount) and amount > 0 and is_binary(receipt) and
      Regex.match?(~r/\Acs_(?:test|live)_[a-zA-Z0-9_]{1,225}\z/, receipt) and
      checkout_mode_matches?(receipt, order.stripe_payment_link)
  end

  defp checkout_mode_matches?("cs_test_" <> _, "https://buy.stripe.com/test_" <> _), do: true
  defp checkout_mode_matches?("cs_live_" <> _, "https://buy.stripe.com/test_" <> _), do: false
  defp checkout_mode_matches?("cs_live_" <> _, "https://buy.stripe.com/" <> _), do: true
  defp checkout_mode_matches?(_, _), do: false

  def record_refund(changeset, _) do
    reference = Changeset.get_argument(changeset, :refund_reference)
    amount = Changeset.get_argument(changeset, :amount_cents)

    if refund_matches?(reference, amount, changeset.data) do
      changeset
      |> Changeset.force_change_attribute(:stripe_refund_reference, reference)
      |> Changeset.force_change_attribute(:refunded_at, DateTime.utc_now())
    else
      Changeset.add_error(changeset,
        field: :refund_reference,
        message: "Use the Stripe refund ID and the full refund amount due on this order."
      )
    end
  end

  def refund_matches?(reference, amount, order) do
    amount == order.refund_cents and is_integer(amount) and amount > 0 and
      is_binary(reference) and Regex.match?(~r/\Are_[a-zA-Z0-9_]{1,237}\z/, reference)
  end

  def validate_handoff(changeset, _) do
    if Order.skills_promo?(changeset.data) do
      cost = Changeset.get_argument(changeset, :actual_cost_cents)

      cond do
        Changeset.get_attribute(changeset, :include_trace) ->
          {:error, field: :include_trace, message: "Internal cost traces are private."}

        not is_integer(cost) or cost < 0 ->
          {:error, field: :actual_cost_cents, message: "Enter the actual cost before delivery."}

        true ->
          :ok
      end
    else
      :ok
    end
  end

  def final_price(order, verdict, cost) do
    ceiling =
      if Regents.Techtree.Factory.Offer.accepted?(:skills, verdict),
        do: order.accepted_max_cents,
        else: order.diagnostic_fee_cents

    min(cost, ceiling)
  end

  def checkout_url(link, order_id) do
    case payment_link(link) do
      {:ok, normalized} ->
        normalized <> "?" <> URI.encode_query(%{"client_reference_id" => order_id})

      :error ->
        nil
    end
  end

  defp payment_link(link) when is_binary(link) do
    with {:ok,
          %URI{
            scheme: "https",
            host: "buy.stripe.com",
            port: 443,
            userinfo: nil,
            path: path,
            query: nil,
            fragment: nil
          }} <- URI.new(String.trim(link)),
         true <- is_binary(path) and Regex.match?(~r/\A\/[a-zA-Z0-9_]{1,64}\z/, path) do
      {:ok, "https://buy.stripe.com" <> path}
    else
      _ -> :error
    end
  end

  defp payment_link(_), do: :error
end
