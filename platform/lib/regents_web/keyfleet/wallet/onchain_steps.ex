defmodule RegentsWeb.Keyfleet.OnchainSteps do
  @moduledoc """
  The server half of a wallet-button component. The ash-template repository's
  `skills/onchain-buttons` has the rules; `RegentsWeb.Keyfleet.WalletPanel` uses every
  function here.

  The component builds a `RegentChain.Review` for the eligible signer and hands
  it to `put_review/2`, which remembers it and pushes it to the page before
  anyone presses; steps built for one press alone are only remembered
  (`remember/2`). The page reports each press against the review it sent from.
  Every sent step is then read at the latest block of the review's chain, every
  two seconds, until it lands or the page stops asking. Nothing is kept beyond
  the page. A step that lands asks Keyfleet's readers of its chain to read it again
  (`Regents.Chain.Refresh`), so the fleets' figures show what it changed.

  The only wallet that may act is Privy's active wallet when it is one of the
  signed-in account's own (`signer/2`). Reads that show another wallet never
  imply that wallet can send.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [push_event: 3]

  alias RegentChain.Presses
  alias Regents.Chain.Client, as: ChainClient
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias RegentsWeb.Chain.ReceiptCheck

  @address ~r/\A0x[0-9a-fA-F]{40}\z/

  @doc "The assigns a wallet-button component starts with."
  def init(socket), do: assign(socket, presses: Presses.new(), review: nil, press_note: nil)

  @doc """
  The wallet that may act: Privy's `active` wallet when the signed-in account
  links it, lowercased. Signed out (`linked` is `nil`), with no active wallet, or
  with one the account does not link, nothing may act.
  """
  def signer(nil, _active), do: nil
  def signer(_linked, nil), do: nil

  def signer(linked, active) do
    active = String.downcase(active)
    if active in Enum.map(linked, &String.downcase/1), do: active
  end

  @doc "Privy's active wallet as the page reported it, or `nil`."
  def active_wallet(%{"address" => address}) when is_binary(address) do
    if Regex.match?(@address, address), do: String.downcase(address)
  end

  def active_wallet(_params), do: nil

  @doc """
  Puts `review` (or none) on the page when it is not the one already there. A
  review is fixed once built, so a new signer, chain or figure is a new review,
  and the page drops the old one as soon as this arrives.
  """
  def put_review(socket, review) do
    if review_id(review) == review_id(socket.assigns.review) do
      socket
    else
      socket = if review, do: remember(socket, review), else: socket

      socket
      |> assign(review: review)
      |> push_event("onchain-steps:review", %{component_id: socket.assigns.id, review: review})
    end
  end

  @doc """
  Remembers `review` without putting it on the page, so a step sent from it
  is followed as one sent from the page's own: the steps built for one press
  alone, as a browser agent's.
  """
  def remember(socket, review),
    do: assign(socket, presses: Presses.remember(socket.assigns.presses, review))

  @doc """
  The wallet sent a step; it is read from now on against the review it was
  sent from, whoever pressed. The person's own send lets go of the note below
  the buttons, which spoke of an earlier press; the browser agent's, marked
  `"agent" => true`, leaves it.
  """
  def sent(socket, params) do
    case Presses.sent(socket.assigns.presses, params) do
      {:ok, entry, presses} ->
        socket |> assign(presses: presses) |> let_go_of_note(params) |> check(entry)

      :error ->
        socket
    end
  end

  defp let_go_of_note(socket, %{"agent" => true}), do: socket
  defp let_go_of_note(socket, _params), do: assign(socket, press_note: nil)

  @doc "Starts reading a step again after the page stopped on its own."
  def check_again(socket, hash) do
    case Presses.check_again(socket.assigns.presses, hash) do
      {nil, _presses} -> socket
      {entry, presses} -> socket |> assign(presses: presses) |> check(entry)
    end
  end

  @doc "One answer from `handle_async({:onchain_step, hash}, result, socket)`."
  def checked(socket, hash, result) do
    answer =
      case result do
        {:ok, answer} -> answer
        {:exit, _reason} -> :unanswered
      end

    case Presses.checked(socket.assigns.presses, hash, answer) do
      {nil, _presses} ->
        socket

      {entry, presses} ->
        socket = assign(socket, presses: presses)

        if entry.outcome == :confirmed,
          do: ChainRefresh.request(:keyfleet, entry.review.chain.chain_id)

        if Presses.reading?(entry), do: check(socket, entry), else: socket
    end
  end

  @doc """
  What to say when a press sent nothing, or may have sent something, in words
  for the person who pressed. `linked` and `active` are the account's wallets
  (`nil` signed out) and Privy's active wallet, as for `signer/2`.
  """
  def failure_note(reason, linked, active, chain_name)

  def failure_note(reason, nil, _active, _chain_name)
      when reason in ~w(step_unknown wallet_unavailable),
      do: "Sign in to send this. Nothing was sent."

  def failure_note(reason, [], nil, _chain_name)
      when reason in ~w(step_unknown wallet_unavailable),
      do:
        "This account has no linked wallet yet. Link a wallet on your account, then press again. Nothing was sent."

  def failure_note(reason, linked, nil, _chain_name)
      when reason in ~w(step_unknown wallet_unavailable),
      do:
        "You're signed in with #{wallets(linked, " and ")}, but your wallet app has no wallet open. Open #{wallets(linked, " or ")} there, then press again. Nothing was sent."

  def failure_note(reason, linked, active, _chain_name)
      when reason in ~w(step_unknown wallet_unavailable) do
    cond do
      signer(linked, active) == nil ->
        "#{mismatch_note(linked, active)} Nothing was sent."

      reason == "step_unknown" ->
        "This can't be sent as it stands. Check the details above, then press again. Nothing was sent."

      # No wallet answered the press: the wallet app is locked, or failed
      # before the send.
      reason == "wallet_unavailable" ->
        "Your wallet app didn't answer, so nothing was sent. Check it's unlocked, then press again."
    end
  end

  # The wallet declined or failed the switch; the next press asks again.
  def failure_note("switch_declined", _linked, _active, chain_name),
    do: "Press again to switch your wallet to #{chain_name}. Nothing was sent."

  def failure_note("network_mismatch", _linked, _active, chain_name),
    do:
      "Your wallet couldn't switch to #{chain_name}. Switch it in your wallet app, then press again. Nothing was sent."

  def failure_note("wallet_declined", _linked, _active, _chain_name),
    do: "Your wallet declined this. Nothing was sent."

  def failure_note("insufficient_funds", _linked, _active, chain_name),
    do:
      "Your wallet doesn't have enough on #{chain_name} to pay the network fee. Nothing was sent."

  def failure_note("send_unconfirmed", _linked, _active, _chain_name),
    do: "Your wallet may have sent this. Check your wallet activity."

  def failure_note("sign_unconfirmed", _linked, _active, _chain_name),
    do: "Your wallet may have signed this. Check your wallet before pressing again."

  @doc """
  The note beside the buttons while the wallet app has open a wallet the
  signed-in account does not link, naming both and asking the person to switch.
  """
  def mismatch_note([], active) when is_binary(active),
    do:
      "Your wallet is on #{short(active)}, which isn't linked to this account. Sign in with this wallet or link a wallet on your account."

  def mismatch_note(linked, active) when is_list(linked) and is_binary(active) do
    if signer(linked, active) == nil do
      "Your wallet is on #{short(active)}, which isn't linked to this account. Switch to #{wallets(linked, " or ")}."
    end
  end

  def mismatch_note(_linked, _active), do: nil

  @doc """
  One sent step as the page shows it: its state and generic words. A component
  names its steps and may say more about them.
  """
  def describe(entry, chain_name) do
    state = if Presses.stalled?(entry), do: :stalled, else: entry.outcome
    %{hash: entry.hash, state: state, words: words(state, chain_name)}
  end

  defp words(:pending, chain_name), do: "Sent. Waiting for #{chain_name}."

  defp words(:stalled, chain_name),
    do: "#{chain_name} has not confirmed this yet. Check again, or look in your wallet activity."

  defp words(:confirmed, _chain_name), do: "Done."
  defp words(:reverted, _chain_name), do: "This did not go through and nothing moved."

  defp words(_not_this_step, _chain_name),
    do:
      "This transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

  @doc "Runs a scheduled receipt recheck if `hash` is still pending."
  def recheck(socket, hash) do
    case Enum.find(
           socket.assigns.presses.sent,
           &(&1.hash == hash and &1.outcome == :pending and not is_nil(&1.step))
         ) do
      nil -> socket
      press -> ReceiptCheck.run(socket, ChainClient, press)
    end
  end

  defp check(socket, %{step: nil}), do: socket

  defp check(socket, press), do: ReceiptCheck.start(socket, ChainClient, press)

  defp review_id(nil), do: nil
  defp review_id(%{id: id}), do: id

  defp wallets(linked, joiner), do: Enum.map_join(linked, joiner, &short/1)

  defp short(address), do: RegentFormat.short_address(address)
end
