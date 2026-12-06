defmodule RegentsWeb.Autolaunch.OnchainSteps do
  @moduledoc false

  import Phoenix.Component, only: [assign: 2, assign_new: 3]
  import Phoenix.LiveView, only: [push_event: 3, send_update_after: 4, start_async: 3]

  alias RegentChain.{Address, Presses, Review}
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Chain.Client
  alias Regents.Autolaunch.{Lab, ReadFailedError, ReadFailure}
  alias RegentsWeb.Chain.ReceiptCheck
  alias RegentsWeb.Live.Session

  @stale_ms 10 * 60_000
  @generic "That did not go through. Try again in a moment."
  @shared_copy %{
    authentication_required: "Sign in to use your wallet here.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the review, so nothing was prepared. Review again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then review again.",
    lab_config_changed: "The network changed while this was prepared. Try again.",
    amount_required: "Enter an amount above zero.",
    invalid_amount: "Enter an amount above zero.",
    invalid_decimal: "Enter an amount above zero.",
    amount_not_representable: "That amount has more decimal places than this token supports.",
    amount_too_large: "That amount is too large to move at once."
  }

  def init(socket) do
    assign(socket,
      presses: Presses.new(),
      review: nil,
      press_note: nil,
      active: nil,
      approved: [],
      approves: nil
    )
  end

  def mount(socket, on_account, extra \\ []) do
    {:ok, socket |> Session.check_component_lease(on_account) |> init() |> assign(extra)}
  end

  def defaults(socket, pairs) do
    Enum.reduce(pairs, socket, fn {key, value}, acc -> assign_new(acc, key, fn -> value end) end)
  end

  def adopt(%{assigns: assigns} = socket) do
    lease = {assigns[:session_lease], assigns[:current_human_id]}

    if Map.get(assigns, :linked_for) == lease,
      do: socket,
      else: adopt(socket, lease, leased_account(assigns))
  end

  defp adopt(socket, lease, {:ok, account}),
    do: socket |> assign(linked_for: lease) |> assign_wallets(account)

  defp adopt(socket, _lease, {:error, error}) do
    unless ReadFailure.lost_connection?(error), do: raise(ReadFailedError)
    socket |> assign(linked: :unread) |> assign_new(:signed_in, fn -> nil end)
  end

  def take_account(socket, account, follow) do
    before = Map.take(socket.assigns, [:linked, :signed_in])
    socket = assign_wallets(socket, account)

    if Map.take(socket.assigns, [:linked, :signed_in]) == before,
      do: socket,
      else: follow.(socket)
  end

  defp leased_account(assigns) do
    with %{lineage: lineage, account_id: id} <- assigns[:session_lease],
         true <- assigns[:current_human_id] == id do
      case SessionAuthority.leased_account(lineage, id) do
        {:ok, _} = ok -> ok
        {:error, _} = error -> error
        account -> {:ok, account}
      end
    else
      _signed_out -> {:ok, nil}
    end
  end

  defp assign_wallets(socket, %{wallet_addresses: wallets, wallet_address: primary}) do
    linked = wallets |> Enum.flat_map(&normalized/1) |> Enum.uniq()
    assign(socket, linked: linked, signed_in: primary |> normalized() |> List.first())
  end

  defp assign_wallets(socket, nil), do: assign(socket, linked: nil, signed_in: nil)

  defp normalized(wallet) do
    case Address.normalize(wallet) do
      {:ok, address} -> [address]
      :error -> []
    end
  end

  def signer(%{assigns: %{linked: l, active: a}}), do: signer(l, a)
  def signer(s, _active) when s in [nil, :unread], do: nil
  def signer(_linked, nil), do: nil

  def signer(linked, active) do
    active = String.downcase(active)
    if active in Enum.map(linked, &String.downcase/1), do: active
  end

  def shown_wallet(%{linked: l, signed_in: own, active: a}), do: shown_wallet(l, own, a)
  def shown_wallet(nil, _own, active), do: active
  def shown_wallet(:unread, own, _active), do: own
  def shown_wallet(linked, own, active), do: signer(linked, active) || own

  def linked_wallet(%{linked: linked, signed_in: own, active: active}) when is_list(linked),
    do: shown_wallet(linked, own, active)

  def linked_wallet(_assigns), do: nil

  def active_wallet(%{"address" => address}) do
    case Address.normalize(address) do
      {:ok, active} -> active
      :error -> nil
    end
  end

  def active_wallet(_params), do: nil

  def take_active(socket, params) do
    active = active_wallet(params)

    if active == socket.assigns.active,
      do: socket,
      else: assign(socket, active: active, press_note: nil)
  end

  def assign_mismatch(socket),
    do: assign(socket, mismatch: mismatch_note(socket.assigns.linked, socket.assigns.active))

  def follow_signer(socket, close) do
    signer = signer(socket)

    socket =
      socket
      |> assign(signer: signer)
      |> assign_mismatch()
      |> reviewed_for_signer(signer, close)

    {signer, socket}
  end

  def follow_wallet(socket, close, on_change) do
    {signer, socket} = follow_signer(socket, close)
    wallet = signer || socket.assigns.signed_in
    if wallet == socket.assigns.wallet, do: socket, else: on_change.(socket, wallet)
  end

  def base_fork_copy(default, reason \\ :chain_unavailable) do
    if Lab.test_chain?() do
      case reason do
        :launch_snapshot_incomplete ->
          "The Base fork returned an incomplete answer. Check that it is still running."

        _ ->
          "The Base fork could not be read just now. Check that it is still running."
      end
    else
      default
    end
  end

  def reviewed_for_signer(%{assigns: %{review: %{signer: signer}}} = socket, signer, _close),
    do: socket

  def reviewed_for_signer(%{assigns: %{review: nil}} = socket, _signer, _close), do: socket
  def reviewed_for_signer(socket, _signer, close), do: close.(socket)

  def opts(socket),
    do: [actor: actor(socket), context: %{session_lease: socket.assigns.session_lease}]

  def actor(%{assigns: %{current_human_id: id}}) when is_integer(id),
    do: %Human{human_account_id: id}

  def actor(_socket), do: nil

  def refusal(%{errors: errors}), do: Enum.find_value(errors, :unavailable, &unavailable/1)
  def refusal(%Ash.Error.Invalid.Unavailable{reason: reason}), do: reason
  def refusal(reason) when is_atom(reason), do: reason
  def refusal(_other), do: :unavailable

  defp unavailable(%Ash.Error.Invalid.Unavailable{reason: reason}), do: reason
  defp unavailable(_other), do: nil

  def copy(reason, overrides \\ %{}) do
    Map.get_lazy(overrides, reason, fn -> Map.get(@shared_copy, reason, @generic) end)
  end

  def refusal_copy(error, overrides \\ %{}), do: copy(refusal(error), overrides)

  def start_review(socket, signer, prepared, extra \\ []) do
    openings = socket.assigns.openings + 1

    review =
      Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps, %{
        "opening" => Integer.to_string(openings)
      })

    socket
    |> assign(
      [reviewed: prepared, landed: MapSet.new(), openings: openings, notice: nil, press_note: nil] ++
        extra
    )
    |> put_review(review)
  end

  def close_review(socket, extra \\ []) do
    socket
    |> assign([reviewed: nil, landed: MapSet.new(), press_note: nil] ++ extra)
    |> put_review(nil)
  end

  def land_step(socket, review_id, name, steps_fn, finished_fn) do
    case socket.assigns.review do
      %{id: ^review_id} ->
        socket = assign(socket, landed: MapSet.put(socket.assigns.landed, name))

        if Enum.all?(steps_fn.(socket.assigns), &(&1.state == :done)),
          do: finished_fn.(socket),
          else: socket

      _other ->
        socket
    end
  end

  def current_quote(%{quote: {request, signer, prepared}, linked: l, active: a}, {:ok, request}),
    do: if(signer == signer(l, a), do: prepared)

  def current_quote(_assigns, _request), do: nil

  def put_review(socket, review) do
    if review_id(review) == review_id(socket.assigns.review) do
      socket
    else
      presses =
        if review,
          do: Presses.remember(socket.assigns.presses, review),
          else: socket.assigns.presses

      socket
      |> assign(review: review, presses: presses)
      |> then(&if review, do: &1, else: assign(&1, approved: [], approves: nil))
      |> push_event("onchain-steps:review", %{component_id: socket.assigns.id, review: review})
    end
  end

  def track_review(socket, review, prepared, track? \\ true) do
    socket = socket |> assign(prepared: prepared) |> put_review(review)

    if track? do
      followed =
        for %{review: %{id: id}} <- Presses.shown(socket.assigns.presses),
            into: MapSet.new(),
            do: id

      reviews =
        socket.assigns.reviews
        |> Map.filter(fn {id, _} -> MapSet.member?(followed, id) end)
        |> then(&if(review, do: Map.put(&1, review.id, prepared), else: &1))

      assign(socket, reviews: reviews)
    else
      socket
    end
  end

  def with_approved(socket, approves, steps) do
    %{approved: approved, approves: before} = socket.assigns
    names = MapSet.new(steps, & &1.step)

    kept =
      if approves == before, do: Enum.reject(approved, &MapSet.member?(names, &1.step)), else: []

    {kept ++ steps, assign(socket, approved: kept, approves: approves)}
  end

  def approval_landed(%{assigns: %{approved: approved}} = socket, %{step: %{step: name} = step}) do
    if approved?(socket.assigns, name),
      do: socket,
      else: assign(socket, approved: approved ++ [step])
  end

  def approved?(%{approved: approved}, name), do: Enum.any?(approved, &(&1.step == name))

  def asked_again?(%{review: %{signer: signer} = review} = assigns, %{
        name: name,
        review: %{signer: signer}
      }),
      do: Review.find(review, name) != nil and not approved?(assigns, name)

  def asked_again?(_assigns, _other), do: false

  def first_built(assigns, %{steps: steps}) do
    %{step: name} = Enum.find(steps, &(not approved?(assigns, &1.step)))
    name
  end

  def sent(socket, params) do
    case Presses.sent(socket.assigns.presses, params) do
      {:ok, entry, presses} -> socket |> assign(presses: presses, press_note: nil) |> check(entry)
      :error -> socket
    end
  end

  def sent_if_new(socket, params, clear_notice? \\ false) do
    if followed?(socket.assigns.presses, params["transaction_hash"]) do
      socket
    else
      socket = sent(socket, params)
      if clear_notice?, do: assign(socket, notice: nil), else: socket
    end
  end

  def failed(socket, params, flow, network) do
    case Presses.failed(params) do
      {:ok, _name, reason} ->
        if flow, do: RegentsWeb.Telemetry.wallet_failed(flow, reason)
        assign(socket, press_note: failure_note(socket.assigns, reason, network))

      :error ->
        socket
    end
  end

  def find_press(presses, hash), do: Enum.find(Presses.shown(presses), &(&1.hash == hash))

  def followed?(presses, hash) when is_binary(hash),
    do: Enum.any?(Presses.shown(presses), &(&1.hash == String.downcase(hash)))

  def followed?(_presses, _hash), do: false

  def stalled?(presses, hash) when is_binary(hash),
    do: Enum.any?(Presses.shown(presses), &(&1.hash == hash and Presses.stalled?(&1)))

  def stalled?(_presses, _hash), do: false

  def check_if_stalled(socket, %{"hash" => hash}),
    do: if(stalled?(socket.assigns.presses, hash), do: check_again(socket, hash), else: socket)

  def check_if_stalled(socket, _params), do: socket

  def entry(presses, %{id: id}, name),
    do: Enum.find(Presses.shown(presses), &(&1.name == name and match?(%{id: ^id}, &1.review)))

  def step(presses, review, name, label) do
    entry = entry(presses, review, name)
    %{name: name, label: label, state: step_state(entry), entry: entry}
  end

  def step_state(nil), do: :ready

  def step_state(%{outcome: :pending} = entry),
    do: if(Presses.stalled?(entry), do: :stalled, else: :sent)

  def step_state(%{outcome: :confirmed}), do: :done
  def step_state(%{outcome: :reverted}), do: :reverted
  def step_state(_other), do: :other

  def next_step(steps) when is_list(steps),
    do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))

  def started?(presses, review),
    do: Enum.any?(review.steps, &entry(presses, review, &1.step))

  def finished?([]), do: false
  def finished?(steps), do: Enum.all?(steps, &(&1.state == :done))

  def chip(step, next \\ :any)
  def chip(%{state: :ready}, :any), do: "Ready"
  def chip(%{state: :ready, name: n}, %{name: n}), do: "Ready"
  def chip(%{state: :ready}, _), do: "Waiting"
  def chip(%{state: s}, _) when s in [:sent, :stalled], do: "Sent"
  def chip(%{state: :done}, _), do: "Confirmed"
  def chip(%{state: :reverted}, _), do: "Reverted"
  def chip(%{state: :other}, _), do: "Unresolved"

  def step_progress(steps, chain_name, on_active, on_idle \\ fn -> nil end) do
    case steps |> Enum.filter(&(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{chain_name} has not confirmed this yet. Check again, or look in your wallet activity."

      %{} = step ->
        on_active.(step)

      nil ->
        on_idle.()
    end
  end

  def tracked_steps(%{review: nil}, _approvals, _label_fn), do: []

  def tracked_steps(
        %{review: review, reviewed: prepared, presses: presses, landed: landed},
        approvals,
        label_fn
      ) do
    Enum.map(review.steps, fn %{step: name} ->
      entry = entry(presses, review, name)
      base = step_state(entry)

      state =
        cond do
          MapSet.member?(landed, name) -> :done
          base == :ready and name in approvals and prepared.approved -> :done
          true -> base
        end

      %{name: name, label: label_fn.(name), state: state, entry: entry}
    end)
  end

  def pending?(presses, %{steps: steps} = review) do
    Enum.any?(steps, fn %{step: name} ->
      entry = entry(presses, review, name)
      entry != nil and Presses.reading?(entry)
    end)
  end

  def refresh_later(%{assigns: %{review: %{id: review_id}, myself: myself}} = socket) do
    send_update_after(self(), myself, %{refresh_review: review_id}, @stale_ms)
    socket
  end

  def refresh_later(socket), do: socket

  def check_again(socket, hash) do
    case Presses.check_again(socket.assigns.presses, hash) do
      {nil, _presses} -> socket
      {entry, presses} -> socket |> assign(presses: presses) |> check(entry)
    end
  end

  def checked(socket, hash, result, confirmed \\ fn s, _ -> s end, reverted \\ fn s, _ -> s end) do
    answer = if match?({:ok, _}, result), do: elem(result, 1), else: :unanswered

    case Presses.checked(socket.assigns.presses, hash, answer) do
      {nil, _presses} ->
        socket

      {entry, presses} ->
        handle_checked(assign(socket, presses: presses), entry, confirmed, reverted)
    end
  end

  defp handle_checked(socket, entry, confirmed, reverted) do
    cond do
      Presses.reading?(entry) -> check(socket, entry)
      entry.outcome == :confirmed -> socket |> refresh_chain(entry) |> confirmed.(entry)
      entry.outcome == :reverted -> reverted.(socket, entry)
      true -> socket
    end
  end

  def rebuild_reverted(
        %{assigns: %{review: %{id: id} = review}} = socket,
        %{review: %{id: id}},
        note,
        rebuild
      ) do
    socket = assign(socket, press_note: note)
    if pending?(socket.assigns.presses, review), do: socket, else: rebuild.(socket)
  end

  def rebuild_reverted(socket, _earlier, _note, _rebuild), do: socket

  def rebuilt_words(note),
    do: note <> " This review now uses the latest figures: press again to send it."

  def rebuilt(%{assigns: %{review: %{}}} = socket, note),
    do: assign(socket, press_note: rebuilt_words(note))

  def rebuilt(%{assigns: %{notice: notice}} = socket, note),
    do: assign(socket, notice: "#{note} #{notice}")

  def refresh_chain(socket, %{review: %{chain: %{chain_id: chain_id}}}) do
    Regents.Chain.Refresh.request(:autolaunch, chain_id)
    socket
  end

  def read_receipt(socket, %{hash: hash, review: review}),
    do: start_async(socket, {:result, hash}, fn -> Client.receipt(review.chain, hash) end)

  def receipt_logs({:ok, {:ok, %{"logs" => logs}}}) when is_list(logs), do: logs
  def receipt_logs(_unread), do: nil

  def limited(value) when is_binary(value), do: String.slice(value, 0, 256)
  def limited(_value), do: ""

  def decimal_error(amount) do
    if Regex.match?(~r/\A[0-9]*\.?[0-9]*\z/, amount),
      do: nil,
      else: "Enter an amount using digits and a decimal point."
  end

  def no_signer(%{linked: nil}, auth_copy, _network), do: auth_copy

  def no_signer(assigns, _auth_copy, network),
    do: failure_note(assigns, "wallet_unavailable", network)

  def unsent_note, do: "That did not go through. Nothing was sent. Try again in a moment."

  def failure_note(reason, :unread, _active, _chain)
      when reason in ~w(step_unknown wallet_unavailable),
      do: unsent_note()

  def failure_note(reason, nil, _active, _chain)
      when reason in ~w(step_unknown wallet_unavailable),
      do: "Sign in to send this. Nothing was sent."

  def failure_note(reason, linked, nil, _chain)
      when reason in ~w(step_unknown wallet_unavailable),
      do:
        "You're signed in with #{wallets(linked, " and ")}, but your wallet app has no wallet open. Open #{wallets(linked, " or ")} there, then press again. Nothing was sent."

  def failure_note(reason, linked, active, chain)
      when reason in ~w(step_unknown wallet_unavailable) do
    cond do
      signer(linked, active) == nil ->
        "#{mismatch_note(linked, active)} Nothing was sent."

      reason == "step_unknown" ->
        "This can't be sent as it stands. Check the details above, then press again. Nothing was sent."

      true ->
        failure_note(reason, linked, nil, chain)
    end
  end

  def failure_note("switch_declined", _, _, chain),
    do: "Press again to switch your wallet to #{chain}. Nothing was sent."

  def failure_note("network_mismatch", _, _, chain),
    do: "Switch your wallet to #{chain}, then press again. Nothing was sent."

  def failure_note("wallet_declined", _, _, _), do: "Your wallet declined this. Nothing was sent."

  def failure_note("insufficient_funds", _, _, chain),
    do: "Your wallet doesn't have enough on #{chain} to pay the network fee. Nothing was sent."

  def failure_note("send_unconfirmed", _, _, _),
    do: "Your wallet may have sent this. Check your wallet activity."

  def failure_note("sign_unconfirmed", _, _, _),
    do: "Your wallet may have signed this. Check your wallet before pressing again."

  def failure_note(%{review: review, linked: linked, active: active}, reason, network),
    do: failure_note(reason, linked, active, if(review, do: review.chain.name, else: network))

  def mismatch_note(linked, active) when is_list(linked) and is_binary(active) do
    if signer(linked, active) == nil,
      do:
        "Your wallet is on #{short(active)}, which isn't linked to this account. Switch to #{wallets(linked, " or ")}."
  end

  def mismatch_note(_linked, _active), do: nil

  def describe(entry, chain_name) do
    state = if Presses.stalled?(entry), do: :stalled, else: entry.outcome
    %{hash: entry.hash, state: state, words: words(state, chain_name)}
  end

  defp words(:pending, chain), do: "Sent. Waiting for #{chain}."

  defp words(:stalled, chain),
    do: "#{chain} has not confirmed this yet. Check again, or look in your wallet activity."

  defp words(:confirmed, _), do: "Done."
  defp words(:reverted, _), do: "This did not go through and nothing moved."

  defp words(_, _),
    do:
      "This transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

  def recheck(socket, hash) do
    case Enum.find(
           socket.assigns.presses.sent,
           &(&1.hash == hash and &1.outcome == :pending and not is_nil(&1.step))
         ) do
      nil -> socket
      press -> ReceiptCheck.run(socket, Client, press)
    end
  end

  defp check(socket, %{step: nil}), do: socket
  defp check(socket, press), do: ReceiptCheck.start(socket, Client, press)
  defp review_id(nil), do: nil
  defp review_id(%{id: id}), do: id
  defp wallets(linked, joiner), do: Enum.map_join(linked, joiner, &short/1)
  defp short(address), do: RegentFormat.short_address(address)
end
