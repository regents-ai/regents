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
  @press_copy %{
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again."
  }

  def init(s),
    do:
      assign(s,
        presses: Presses.new(),
        review: nil,
        press_note: nil,
        active: nil,
        approved: [],
        approves: nil
      )

  @mount_defaults [
    signer: nil,
    mismatch: nil,
    notice: nil,
    prepared: nil,
    reviewed: nil,
    landed: MapSet.new(),
    openings: 0,
    reviews: %{},
    wallet: nil,
    scope: nil,
    revision: 0
  ]

  def mount(s, on_account, extra \\ []),
    do:
      {:ok,
       s
       |> Session.check_component_lease(on_account)
       |> init()
       |> assign(@mount_defaults ++ extra)}

  def defaults(s, pairs),
    do: Enum.reduce(pairs, s, fn {k, v}, acc -> assign_new(acc, k, fn -> v end) end)

  def auth_defaults(s, extra \\ []),
    do: defaults(s, [authenticated: false, current_human_id: nil, session_lease: nil] ++ extra)

  def form_event(rev, s, fun),
    do: {:noreply, if(rev == Integer.to_string(s.assigns.revision), do: fun.(s), else: s)}

  def apply_quote(s, req, sig, {:ok, p}), do: assign(s, quote: {req, sig, p}, refusal: nil)
  def apply_quote(s, _, _, {:error, r}), do: assign(s, quote: nil, refusal: r)

  def unwrap_prepare({:ok, p}, _), do: {:ok, p}
  def unwrap_prepare({:error, err}, reason_fn), do: {:error, reason_fn.(err)}

  def adopt(%{assigns: a} = s) do
    lease = {a[:session_lease], a[:current_human_id]}
    if Map.get(a, :linked_for) == lease, do: s, else: adopt(s, lease, leased_account(a))
  end

  defp adopt(s, lease, {:ok, acct}), do: s |> assign(linked_for: lease) |> assign_wallets(acct)

  defp adopt(s, _lease, {:error, err}) do
    unless ReadFailure.lost_connection?(err), do: raise(ReadFailedError)
    s |> assign(linked: :unread) |> assign_new(:signed_in, fn -> nil end)
  end

  def take_account(s, acct, follow) do
    before = Map.take(s.assigns, [:linked, :signed_in])
    s = assign_wallets(s, acct)
    if Map.take(s.assigns, [:linked, :signed_in]) == before, do: s, else: follow.(s)
  end

  defp leased_account(a) do
    with %{lineage: lin, account_id: id} <- a[:session_lease],
         true <- a[:current_human_id] == id do
      case SessionAuthority.leased_account(lin, id) do
        {:ok, _} = ok -> ok
        {:error, _} = err -> err
        acct -> {:ok, acct}
      end
    else
      _ -> {:ok, nil}
    end
  end

  defp assign_wallets(s, %{wallet_addresses: ws, wallet_address: primary}) do
    linked = ws |> Enum.flat_map(&normalized/1) |> Enum.uniq()
    assign(s, linked: linked, signed_in: primary |> normalized() |> List.first())
  end

  defp assign_wallets(s, nil), do: assign(s, linked: nil, signed_in: nil)

  defp normalized(w) do
    case Address.normalize(w) do
      {:ok, addr} -> [addr]
      :error -> []
    end
  end

  def signer(%{assigns: %{linked: l, active: a}}), do: signer(l, a)
  def signer(s, _) when s in [nil, :unread], do: nil
  def signer(_, nil), do: nil

  def signer(linked, active) do
    active = String.downcase(active)
    if active in Enum.map(linked, &String.downcase/1), do: active
  end

  def direct_signer(%{assigns: %{linked: l, active: a}})
      when l in [nil, []] and is_binary(a),
      do: String.downcase(a)

  def direct_signer(s), do: signer(s)

  def direct_wallet(%{linked: l, signed_in: own, active: a}), do: shown_wallet(l, own, a)

  def direct_actor(%{assigns: %{current_human_id: id}}) when is_integer(id),
    do: %Human{human_account_id: id}

  def direct_actor(_), do: %{role: :public}

  def shown_wallet(%{linked: l, signed_in: own, active: a}), do: shown_wallet(l, own, a)
  def shown_wallet(l, _own, active) when l in [nil, []], do: active
  def shown_wallet(:unread, own, _active), do: own
  def shown_wallet(linked, own, active), do: signer(linked, active) || own

  def linked_wallet(%{linked: l, signed_in: own, active: a}) when is_list(l),
    do: shown_wallet(l, own, a)

  def linked_wallet(_), do: nil

  def active_wallet(%{"address" => addr}) do
    case Address.normalize(addr) do
      {:ok, active} -> active
      :error -> nil
    end
  end

  def active_wallet(_), do: nil

  def take_active(s, params) do
    active = active_wallet(params)
    if active == s.assigns.active, do: s, else: assign(s, active: active, press_note: nil)
  end

  def assign_mismatch(s),
    do: assign(s, mismatch: mismatch_note(s.assigns.linked, s.assigns.active))

  def follow_signer(s, close) do
    signer = signer(s)

    {signer,
     s |> assign(signer: signer) |> assign_mismatch() |> reviewed_for_signer(signer, close)}
  end

  def follow_wallet(s, close, on_change) do
    {signer, s} = follow_signer(s, close)
    w = signer || s.assigns.signed_in
    if w == s.assigns.wallet, do: s, else: on_change.(s, w)
  end

  def base_fork_copy(default, reason \\ :chain_unavailable) do
    if Lab.test_chain?() do
      if reason == :launch_snapshot_incomplete,
        do: "The Base fork returned an incomplete answer. Check that it is still running.",
        else: "The Base fork could not be read just now. Check that it is still running."
    else
      default
    end
  end

  def press_copy, do: @press_copy
  def press_refusal(r, overrides \\ %{}), do: copy(r, Map.merge(@press_copy, overrides))
  def reviewed_for_signer(%{assigns: %{review: %{signer: sig}}} = s, sig, _), do: s
  def reviewed_for_signer(%{assigns: %{review: nil}} = s, _, _), do: s
  def reviewed_for_signer(s, _, close), do: close.(s)
  def opts(s), do: [actor: actor(s), context: %{session_lease: s.assigns.session_lease}]

  def actor(%{assigns: %{current_human_id: id}}) when is_integer(id),
    do: %Human{human_account_id: id}

  def actor(_), do: nil
  def refusal(%{errors: es}), do: Enum.find_value(es, :unavailable, &unavailable/1)
  def refusal(%Ash.Error.Invalid.Unavailable{reason: r}), do: r
  def refusal(r) when is_atom(r), do: r
  def refusal(_), do: :unavailable
  defp unavailable(%Ash.Error.Invalid.Unavailable{reason: r}), do: r
  defp unavailable(_), do: nil

  def copy(reason, overrides \\ %{}),
    do: Map.get_lazy(overrides, reason, fn -> Map.get(@shared_copy, reason, @generic) end)

  def refusal_copy(err, overrides \\ %{}), do: copy(refusal(err), overrides)

  def start_review(s, signer, prepared, extra \\ []) do
    openings = s.assigns.openings + 1

    review =
      Review.new(s.assigns.id, signer, prepared.chain, prepared.steps, %{
        "opening" => Integer.to_string(openings)
      })

    s
    |> assign(
      [reviewed: prepared, landed: MapSet.new(), openings: openings, notice: nil, press_note: nil] ++
        extra
    )
    |> put_review(review)
  end

  def close_review(s, extra \\ []),
    do:
      s
      |> assign([reviewed: nil, landed: MapSet.new(), press_note: nil] ++ extra)
      |> put_review(nil)

  def close_with_revision(s, extra \\ []),
    do:
      s
      |> assign([prepared: nil, press_note: nil, revision: s.assigns.revision + 1] ++ extra)
      |> put_review(nil)

  def entered_amount(s, p, extra \\ []) do
    amt = p |> Map.get("amount", s.assigns.amount) |> limited()
    assign(s, [amount: amt, error: decimal_error(amt), notice: nil] ++ extra)
  end

  def prepare_review(%{assigns: %{signer: nil}} = s, _, o) do
    auth = Keyword.get(o, :auth_copy, copy(:authentication_required))

    {:error,
     assign(s, notice: no_signer(s.assigns, auth, Keyword.get(o, :network, "this network")))}
  end

  def prepare_review(%{assigns: %{signer: sig}} = s, prep_fn, o) do
    case prep_fn.(sig) do
      {:ok, p} ->
        {steps, s} = if a = o[:approves], do: with_approved(s, a, p.steps), else: {p.steps, s}
        r = Review.new(s.assigns.id, sig, p.chain, steps)
        s = assign(s, [notice: nil, press_note: o[:note]] ++ Keyword.get(o, :extra, []))

        s =
          if o[:track], do: track_review(s, r, p), else: s |> assign(prepared: p) |> put_review(r)

        {:ok, if(o[:refresh], do: refresh_later(s), else: s)}

      {:error, err} ->
        msg =
          if f = o[:error_copy], do: f.(err), else: refusal_copy(err, Keyword.get(o, :copy, %{}))

        {:error, assign(s, notice: msg)}
    end
  end

  def open_quoted_review(s, o) do
    signer_fn = Keyword.get(o, :signer_fn, &signer/1)

    case {signer_fn.(s), o[:request].(s.assigns)} do
      {nil, _} ->
        assign(s,
          notice: no_signer(s.assigns, "Connect a wallet or sign in to continue.", o[:network])
        )

      {_, {:error, e}} ->
        assign(s, notice: o[:invalid].(e))

      {sig, {:ok, req}} ->
        finish_quoted_review(s, sig, req, o)
    end
  end

  defp finish_quoted_review(s, sig, req, o) do
    case o[:prepare].(req, sig) do
      {:ok, %{blocked: b} = p} ->
        if b in Keyword.get(o, :ok_blocked, [nil]),
          do: start_review(s, sig, p, quote: {req, sig, p}),
          else: assign(s, quote: {req, sig, p}, notice: o[:blocked].(b) <> ".")

      {:error, r} ->
        assign(s, notice: o[:refused].(r))
    end
  end

  def steps_with_approved(%{review: %{} = r, prepared: p, presses: ps} = a, label_fn) do
    Enum.map(r.steps, fn %{step: n} ->
      st = step(ps, r, n, label_fn.(n, p))
      if approved?(a, n), do: %{st | state: :done}, else: st
    end)
  end

  def steps_with_approved(_, _), do: []

  def approval_confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e, rebuild),
    do: s |> approval_landed(e) |> rebuild.()

  def approval_confirmed(s, e, rebuild),
    do: if(asked_again?(s.assigns, e), do: rebuild.(s), else: s)

  def land_step(s, review_id, name, steps_fn, finished_fn) do
    case s.assigns.review do
      %{id: ^review_id} ->
        s = assign(s, landed: MapSet.put(s.assigns.landed, name))
        if Enum.all?(steps_fn.(s.assigns), &(&1.state == :done)), do: finished_fn.(s), else: s

      _ ->
        s
    end
  end

  def current_quote(assigns, request, signer_fn \\ &signer/1)

  def current_quote(%{quote: {req, sig, prep}} = a, {:ok, req}, signer_fn),
    do: if(sig == signer_fn.(%{assigns: a}), do: prep)

  def current_quote(_, _, _), do: nil

  def review_assigns(a, opts) do
    %{
      id: Keyword.get(opts, :id, "#{a.id}-review-panel"),
      open: !!a.review,
      title: opts[:title],
      facts: Keyword.get(opts, :facts, []),
      steps: opts[:steps] || a[:steps] || [],
      next_step: Keyword.get_lazy(opts, :next_step, fn -> a[:next_step] end),
      notice: a.press_note,
      target: a.myself,
      signer: a.review && a.review.signer,
      chain_name: a.review && a.review.chain.name,
      mismatch: a.mismatch,
      bundle: Keyword.get(opts, :bundle, false),
      reverted: opts[:reverted],
      tickers: opts[:tickers],
      focus: Keyword.get(opts, :focus, true)
    }
  end

  def wallet_step_assigns(a, opts) do
    %{
      id: Keyword.get(opts, :id, a.id <> "-sender"),
      next_step: opts[:next_step],
      steps: opts[:steps] || a[:steps] || [],
      reverted: opts[:reverted],
      signer: a.review && a.review.signer,
      chain_name: Keyword.get_lazy(opts, :chain_name, fn -> a.review && a.review.chain.name end),
      mismatch: a.mismatch,
      bundle: Keyword.get(opts, :bundle, false),
      blocked: opts[:blocked],
      check_event: Keyword.get(opts, :check_event, "check_again"),
      target: Keyword.get_lazy(opts, :target, fn -> a.myself end)
    }
  end

  def step_event("onchain_active_wallet", p, s, opts),
    do: {:noreply, s |> take_active(p) |> then(Keyword.fetch!(opts, :on_active))}

  def step_event("step_sent", p, s, opts) do
    s =
      cond do
        opts[:sent_if_new] -> sent_if_new(s, p, opts[:clear_notice] || false)
        opts[:clear_notice] -> s |> sent(p) |> assign(notice: nil)
        true -> sent(s, p)
      end

    {:noreply, s}
  end

  def step_event("step_failed", p, s, opts),
    do: {:noreply, failed(s, p, opts[:flow], Keyword.get(opts, :network, "this network"))}

  def step_event("check_again", p, s, opts) do
    if opts[:stalled_only] do
      {:noreply, check_if_stalled(s, p)}
    else
      case p do
        %{"hash" => h} when is_binary(h) -> {:noreply, check_again(s, h)}
        _ -> {:noreply, s}
      end
    end
  end

  def step_event("close_review", _, s, opts),
    do: {:noreply, Keyword.get(opts, :on_close, &close_review(&1, notice: nil)).(s)}

  def handle_wallet_read(result, socket, key, opts \\ [])

  def handle_wallet_read({:ok, {w, read}}, %{assigns: %{wallet: w}} = s, key, opts) do
    put = Keyword.get(opts, :put, &assign(&1, [{key, &2}]))
    unwrap = Keyword.get(opts, :unwrap, & &1)

    case {read, Map.get(s.assigns, key)} do
      {{:ok, val}, _} -> put.(s, unwrap.(val))
      {{:error, _}, %{}} -> s
      {{:error, err}, _} -> Keyword.get(opts, :on_error, fn s, _ -> put.(s, :unread) end).(s, err)
    end
  end

  def handle_wallet_read({:ok, _}, s, _, _), do: s

  def handle_wallet_read({:exit, _}, s, key, opts) do
    put = Keyword.get(opts, :put, &assign(&1, [{key, &2}]))
    if is_map(Map.get(s.assigns, key)), do: s, else: put.(s, :unread)
  end

  def put_review(s, review) do
    if review_id(review) == review_id(s.assigns.review) do
      s
    else
      presses =
        if review, do: Presses.remember(s.assigns.presses, review), else: s.assigns.presses

      s
      |> assign(review: review, presses: presses)
      |> then(&if(review, do: &1, else: assign(&1, approved: [], approves: nil)))
      |> push_event("onchain-steps:review", %{component_id: s.assigns.id, review: review})
    end
  end

  def track_review(s, review, prepared, track? \\ true) do
    s = s |> assign(prepared: prepared) |> put_review(review)

    if track? do
      followed =
        for %{review: %{id: id}} <- Presses.shown(s.assigns.presses), into: MapSet.new(), do: id

      reviews =
        s.assigns.reviews
        |> Map.filter(fn {id, _} -> MapSet.member?(followed, id) end)
        |> then(&if(review, do: Map.put(&1, review.id, prepared), else: &1))

      assign(s, reviews: reviews)
    else
      s
    end
  end

  def with_approved(s, approves, steps) do
    %{approved: approved, approves: before} = s.assigns
    names = MapSet.new(steps, & &1.step)

    kept =
      if approves == before, do: Enum.reject(approved, &MapSet.member?(names, &1.step)), else: []

    {kept ++ steps, assign(s, approved: kept, approves: approves)}
  end

  def approval_landed(%{assigns: %{approved: app}} = s, %{step: %{step: name} = step}),
    do: if(approved?(s.assigns, name), do: s, else: assign(s, approved: app ++ [step]))

  def approved?(%{approved: app}, name), do: Enum.any?(app, &(&1.step == name))

  def asked_again?(%{review: %{signer: sig} = r} = a, %{name: name, review: %{signer: sig}}),
    do: Review.find(r, name) != nil and not approved?(a, name)

  def asked_again?(_, _), do: false

  def first_built(a, %{steps: steps}) do
    %{step: name} = Enum.find(steps, &(not approved?(a, &1.step)))
    name
  end

  def sent(s, params) do
    case Presses.sent(s.assigns.presses, params) do
      {:ok, entry, presses} -> s |> assign(presses: presses, press_note: nil) |> check(entry)
      :error -> s
    end
  end

  def sent_if_new(s, params, clear_notice? \\ false) do
    if followed?(s.assigns.presses, params["transaction_hash"]) do
      s
    else
      s = sent(s, params)
      if clear_notice?, do: assign(s, notice: nil), else: s
    end
  end

  def failed(s, params, flow, network) do
    case Presses.failed(params) do
      {:ok, _, reason} ->
        if flow, do: RegentsWeb.Telemetry.wallet_failed(flow, reason)
        assign(s, press_note: failure_note(s.assigns, reason, network))

      :error ->
        s
    end
  end

  def find_press(presses, hash), do: Enum.find(Presses.shown(presses), &(&1.hash == hash))

  def followed?(presses, hash) when is_binary(hash),
    do: Enum.any?(Presses.shown(presses), &(&1.hash == String.downcase(hash)))

  def followed?(_, _), do: false

  def stalled?(presses, hash) when is_binary(hash),
    do: Enum.any?(Presses.shown(presses), &(&1.hash == hash and Presses.stalled?(&1)))

  def stalled?(_, _), do: false

  def check_if_stalled(s, %{"hash" => h}),
    do: if(stalled?(s.assigns.presses, h), do: check_again(s, h), else: s)

  def check_if_stalled(s, _), do: s

  def entry(presses, %{id: id}, name),
    do: Enum.find(Presses.shown(presses), &(&1.name == name and match?(%{id: ^id}, &1.review)))

  def step(presses, review, name, label) do
    e = entry(presses, review, name)
    %{name: name, label: label, state: step_state(e), entry: e}
  end

  def step_state(nil), do: :ready
  def step_state(%{outcome: :pending} = e), do: if(Presses.stalled?(e), do: :stalled, else: :sent)
  def step_state(%{outcome: :confirmed}), do: :done
  def step_state(%{outcome: :reverted}), do: :reverted
  def step_state(_), do: :other

  def next_step(steps) when is_list(steps),
    do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))

  def started?(presses, review), do: Enum.any?(review.steps, &entry(presses, review, &1.step))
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

  def step_progress(steps, chain, on_active, on_idle \\ fn -> nil end) do
    case steps |> Enum.filter(&(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{chain} has not confirmed this yet. Check again, or look in your wallet activity."

      %{} = step ->
        on_active.(step)

      nil ->
        on_idle.()
    end
  end

  def tracked_steps(%{review: nil}, _, _), do: []

  def tracked_steps(%{review: r, reviewed: p, presses: ps, landed: landed}, approvals, label_fn) do
    Enum.map(r.steps, fn %{step: name} ->
      e = entry(ps, r, name)
      base = step_state(e)

      state =
        cond do
          MapSet.member?(landed, name) -> :done
          base == :ready and name in approvals and p.approved -> :done
          true -> base
        end

      %{name: name, label: label_fn.(name), state: state, entry: e}
    end)
  end

  def pending?(presses, %{steps: steps} = r),
    do: Enum.any?(steps, &((e = entry(presses, r, &1.step)) != nil and Presses.reading?(e)))

  def refresh_later(s, ms \\ @stale_ms)

  def refresh_later(%{assigns: %{review: %{id: id}, myself: myself}} = s, ms) do
    send_update_after(self(), myself, %{refresh_review: id}, ms)
    s
  end

  def refresh_later(s, _), do: s

  def check_again(s, hash) do
    case Presses.check_again(s.assigns.presses, hash) do
      {nil, _} -> s
      {entry, presses} -> s |> assign(presses: presses) |> check(entry)
    end
  end

  def checked(s, hash, res, confirmed \\ fn s, _ -> s end, reverted \\ fn s, _ -> s end) do
    ans = if match?({:ok, _}, res), do: elem(res, 1), else: :unanswered

    case Presses.checked(s.assigns.presses, hash, ans) do
      {nil, _} -> s
      {entry, presses} -> handle_checked(assign(s, presses: presses), entry, confirmed, reverted)
    end
  end

  defp handle_checked(s, e, confirmed, reverted) do
    cond do
      Presses.reading?(e) -> check(s, e)
      e.outcome == :confirmed -> s |> refresh_chain(e) |> confirmed.(e)
      e.outcome == :reverted -> reverted.(s, e)
      true -> s
    end
  end

  def rebuild_reverted(
        %{assigns: %{review: %{id: id} = r}} = s,
        %{review: %{id: id}},
        note,
        rebuild
      ) do
    s = assign(s, press_note: note)
    if pending?(s.assigns.presses, r), do: s, else: rebuild.(s)
  end

  def rebuild_reverted(s, _, _, _), do: s

  def reverted_rebuild(s, e, note, close_fn, review_fn),
    do: rebuild_reverted(s, e, note, &(&1 |> close_fn.() |> review_fn.() |> rebuilt(note)))

  def rebuilt_words(note),
    do: note <> " This review now uses the latest figures: press again to send it."

  def rebuilt(%{assigns: %{review: %{}}} = s, note),
    do: assign(s, press_note: rebuilt_words(note))

  def rebuilt(%{assigns: %{notice: n}} = s, note), do: assign(s, notice: "#{note} #{n}")

  def refresh_chain(s, %{review: %{chain: %{chain_id: cid}}}) do
    Regents.Chain.Refresh.request(:autolaunch, cid)
    s
  end

  def read_receipt(s, %{hash: h, review: r}),
    do: start_async(s, {:result, h}, fn -> Client.receipt(r.chain, h) end)

  def receipt_logs({:ok, {:ok, %{"logs" => logs}}}) when is_list(logs), do: logs
  def receipt_logs(_), do: nil
  def limited(v) when is_binary(v), do: String.slice(v, 0, 256)
  def limited(_), do: ""

  def decimal_error(amt),
    do:
      unless(Regex.match?(~r/\A[0-9]*\.?[0-9]*\z/, amt),
        do: "Enter an amount using digits and a decimal point."
      )

  def no_signer(%{linked: nil}, auth_copy, _), do: auth_copy
  def no_signer(a, _, net), do: failure_note(a, "wallet_unavailable", net)
  def unsent_note, do: "That did not go through. Nothing was sent. Try again in a moment."

  def failure_note(r, :unread, _, _) when r in ~w(step_unknown wallet_unavailable),
    do: unsent_note()

  def failure_note(r, nil, _, _) when r in ~w(step_unknown wallet_unavailable),
    do: "Sign in to send this. Nothing was sent."

  def failure_note(r, [], nil, _) when r in ~w(step_unknown wallet_unavailable),
    do:
      "Connect a wallet on your Account page or in your wallet app to send this. Nothing was sent."

  def failure_note(r, [], a, _) when r in ~w(step_unknown wallet_unavailable) and is_binary(a),
    do: "Link a wallet on your Account page to send this. Nothing was sent."

  def failure_note(r, l, nil, _) when r in ~w(step_unknown wallet_unavailable),
    do:
      "You're signed in with #{wallets(l, " and ")}, but your wallet app has no wallet open. Open #{wallets(l, " or ")} there, then press again. Nothing was sent."

  def failure_note(r, l, a, c) when r in ~w(step_unknown wallet_unavailable) do
    cond do
      signer(l, a) == nil ->
        "#{mismatch_note(l, a)} Nothing was sent."

      r == "step_unknown" ->
        "This can't be sent as it stands. Check the details above, then press again. Nothing was sent."

      true ->
        failure_note(r, l, nil, c)
    end
  end

  def failure_note("switch_declined", _, _, c),
    do: "Press again to switch your wallet to #{c}. Nothing was sent."

  def failure_note("network_mismatch", _, _, c),
    do: "Switch your wallet to #{c}, then press again. Nothing was sent."

  def failure_note("wallet_declined", _, _, _), do: "Your wallet declined this. Nothing was sent."

  def failure_note("insufficient_funds", _, _, c),
    do: "Your wallet doesn't have enough on #{c} to pay the network fee. Nothing was sent."

  def failure_note("send_unconfirmed", _, _, _),
    do: "Your wallet may have sent this. Check your wallet activity."

  def failure_note("sign_unconfirmed", _, _, _),
    do: "Your wallet may have signed this. Check your wallet before pressing again."

  def failure_note(%{review: r, linked: l, active: a}, reason, net),
    do: failure_note(reason, l, a, if(r, do: r.chain.name, else: net))

  def mismatch_note([], a) when is_binary(a),
    do:
      "Your account has no linked wallet yet. Connect a wallet on your Account page to continue."

  def mismatch_note(l, a) when is_list(l) and is_binary(a) do
    if signer(l, a) == nil,
      do:
        "Your wallet is on #{short(a)}, which isn't linked to this account. Switch to #{wallets(l, " or ")}."
  end

  def mismatch_note(_, _), do: nil

  def describe(e, chain) do
    state = if Presses.stalled?(e), do: :stalled, else: e.outcome
    %{hash: e.hash, state: state, words: words(state, chain)}
  end

  defp words(:pending, c), do: "Sent. Waiting for #{c}."

  defp words(:stalled, c),
    do: "#{c} has not confirmed this yet. Check again, or look in your wallet activity."

  defp words(:confirmed, _), do: "Done."
  defp words(:reverted, _), do: "This did not go through and nothing moved."

  defp words(_, _),
    do:
      "This transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

  def recheck(s, hash) do
    case Enum.find(
           s.assigns.presses.sent,
           &(&1.hash == hash and &1.outcome == :pending and not is_nil(&1.step))
         ) do
      nil -> s
      press -> ReceiptCheck.run(s, Client, press)
    end
  end

  defp check(s, %{step: nil}), do: s
  defp check(s, press), do: ReceiptCheck.start(s, Client, press)
  defp review_id(nil), do: nil
  defp review_id(%{id: id}), do: id
  defp wallets(l, joiner), do: Enum.map_join(l, joiner, &short/1)
  defp short(addr), do: RegentFormat.short_address(addr)
end
