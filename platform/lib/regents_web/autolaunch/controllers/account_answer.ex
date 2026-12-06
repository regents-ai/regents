defmodule RegentsWeb.Autolaunch.AccountAnswer do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.VerifiedSession
  alias Regents.Account.Actors.{Agent, Human, System}
  alias Regents.Autolaunch.{AgentDrafts, AuctionBook, ReadFailure, TokenHoldings}
  alias Regents.Autolaunch.Robinhood.Positions, as: RobinhoodPositions
  alias RegentsWeb.Autolaunch.{BidSettlementComponent, Paths, PublicDocuments, Refusal}

  @read_ms 30_000

  def draft(kind, %Agent{} = actor) do
    case AgentDrafts.read(kind, actor) do
      {:ok, draft} -> {:ok, %{data: AgentDrafts.present(draft), kind: kind}}
      _ -> account_unavailable()
    end
  end

  def save_draft(kind, params, %Agent{} = actor) do
    case AgentDrafts.save(kind, params, actor) do
      {:ok, draft} ->
        {:ok, %{data: AgentDrafts.present(draft), kind: kind}}

      {:error, :invalid_image} ->
        {:error,
         Refusal.new(
           :unprocessable_entity,
           "invalid_image",
           "Send the picture as a PNG, JPEG or WebP file, base64 in image.data with its image.content_type."
         )}

      {:error, :image_too_large} ->
        {:error,
         Refusal.new(
           :unprocessable_entity,
           "image_too_large",
           "The picture is larger than 2 MB, or more than 4096 by 4096 pixels."
         )}

      {:error, _} ->
        invalid_draft()
    end
  end

  def invalid_draft,
    do:
      {:error,
       Refusal.new(
         :unprocessable_entity,
         "invalid_draft",
         "The draft was not saved. Send only the draft's own fields, each as text, and check your current pairing."
       )}

  def draft_params(args),
    do:
      Map.new(args, fn {k, v} ->
        {Atom.to_string(k), if(is_atom(v) and not is_nil(v), do: Atom.to_string(v), else: v)}
      end)

  def positions(%Agent{human_account_id: id} = actor) do
    case Accounts.points_account(id, actor: %System{}, not_found_error?: false) do
      {:ok, %{} = account} ->
        if VerifiedSession.current?(account),
          do: wallet_positions(actor, account),
          else:
            {:error,
             Refusal.new(
               :conflict,
               "wallet_required",
               "Your person's Regent account has no verified wallet to read."
             )}

      {:ok, nil} ->
        account_unavailable()

      {:error, error} ->
        ReadFailure.log("agent's person read", error)
        account_unavailable()
    end
  end

  def positions(%Human{} = actor, account), do: wallet_positions(actor, account)

  defp wallet_positions(actor, account) do
    case Address.normalize(account.wallet_address) do
      {:ok, wallet} ->
        read_wallet_positions(actor, wallet)

      :error ->
        {:error,
         Refusal.new(
           :conflict,
           "wallet_required",
           "Your Regent account has no verified wallet to read."
         )}
    end
  end

  defp read_wallet_positions(actor, wallet) do
    reads = [
      fn -> read_bids(actor, wallet) end,
      fn -> RobinhoodPositions.read_wallet(wallet) end,
      fn -> TokenHoldings.read_wallet(actor, wallet) end
    ]

    [base_res, rh_res, holdings_res] =
      Regents.Autolaunch.TaskSupervisor
      |> Task.Supervisor.async_stream_nolink(reads, & &1.(),
        timeout: @read_ms,
        on_timeout: :kill_task
      )
      |> Enum.to_list()

    combine_wallet_positions(base_res, rh_res, holdings_res)
  end

  @doc false
  def combine_wallet_positions(base_res, rh_res, holdings_res) do
    [base_s, rh_s, hold_s] = Enum.map([base_res, rh_res, holdings_res], &unpack/1)

    if base_s == :unavailable and rh_s == :unavailable and hold_s == :unavailable do
      {:error,
       Refusal.new(
         :service_unavailable,
         "chain_unavailable",
         "Your bids and tokens could not be read just now."
       )}
    else
      base = ok_list(base_s)
      books = if base == [], do: %{}, else: books(base)

      status = %{
        base: status_label(base_s),
        robinhood: status_label(rh_s),
        tokens: status_label(hold_s)
      }

      {:ok,
       %{
         data: %{
           bids:
             Enum.map(base, &base_bid(&1, books)) ++ Enum.map(ok_list(rh_s), &robinhood_bid/1),
           tokens: Enum.map(ok_list(hold_s), &token/1),
           chain_status: status,
           partial: Enum.any?(Map.values(status), &(&1 != "ok"))
         }
       }}
    end
  end

  defp unpack({:ok, {:ok, list}}) when is_list(list), do: {:ok, list}
  defp unpack(_), do: :unavailable
  defp ok_list({:ok, list}), do: list
  defp ok_list(:unavailable), do: []
  defp status_label({:ok, _}), do: "ok"
  defp status_label(:unavailable), do: "unavailable"

  defp account_unavailable,
    do:
      {:error,
       Refusal.new(
         :service_unavailable,
         "account_unavailable",
         "Account data is unavailable; nothing was changed."
       )}

  defp read_bids(%Agent{} = actor, wallet),
    do: Regents.Autolaunch.list_agent_wallet_bid_positions(wallet, actor: actor)

  defp read_bids(actor, wallet),
    do: Regents.Autolaunch.list_wallet_bid_positions([wallet], actor: actor)

  defp books(positions) do
    auctions =
      for %{status: :active, auction: %{state: :active} = a} <- positions, uniq: true, do: a

    for a <- auctions, {:ok, book} <- [AuctionBook.base(a)], into: %{}, do: {a.id, book}
  end

  defp base_bid(pos, books) do
    a = pos.auction
    {standing, can} = base_standing(pos, Map.get(books, a.id))

    %{
      bid: pos.bid_id,
      chain: "base",
      name: a.title,
      symbol: a.token_symbol,
      currency: a.quote_token_symbol,
      amount: pos.amount,
      max_price: pos.max_price,
      standing: standing,
      can: can,
      page: PublicDocuments.url(Paths.auction(a)),
      bid_page: PublicDocuments.url(Paths.bid(pos.bid_id))
    }
  end

  defp base_standing(%{status: :active, auction: %{state: :active}}, nil),
    do: {"bidding_open", nil}

  defp base_standing(%{status: :active, auction: %{state: :active} = a} = p, book),
    do: live_standing(AuctionBook.bid_standing(p, a, book))

  defp base_standing(%{status: :active}, _), do: {"bidding_ended", nil}

  defp base_standing(%{status: :returnable} = p, _),
    do:
      if(BidSettlementComponent.spent?(p),
        do: {"claim_ready", "claim"},
        else: {"withdraw_ready", "withdraw"}
      )

  defp base_standing(%{status: :claimable}, _), do: {"claim_ready", "claim"}
  defp base_standing(%{status: :awaiting_claim}, _), do: {"claim_later", nil}
  defp base_standing(_, _), do: {"done", nil}

  defp robinhood_bid(pos) do
    {standing, can} = rh_standing(pos.standing)
    bid = String.downcase("#{pos.auction}:#{pos.bid_id}")

    %{
      bid: bid,
      chain: "robinhood",
      name: pos.name,
      symbol: pos.symbol,
      currency: pos.stock_symbol,
      amount: pos.committed,
      max_price: pos.max_price,
      standing: standing,
      can: can,
      page: pos.listing && PublicDocuments.url(Paths.auction(pos.listing)),
      bid_page: PublicDocuments.url(Paths.bid(bid))
    }
  end

  defp rh_standing(s) when s in [:in, :sharing, :outbid], do: live_standing(s)
  defp rh_standing(:ended), do: {"bidding_ended", nil}
  defp rh_standing(s) when s in [:refundable, :graduated], do: {"withdraw_ready", "withdraw"}
  defp rh_standing(:filled), do: {"claim_later", nil}
  defp rh_standing(:claimable), do: {"claim_ready", "claim"}
  defp rh_standing(_), do: {"done", nil}

  defp live_standing(:in), do: {"buying", nil}
  defp live_standing(:sharing), do: {"sharing_price", "early_return"}
  defp live_standing(:outbid), do: {"outbid", "early_return"}

  defp token(h) do
    %{
      name: h.name,
      symbol: h.symbol,
      chain: Atom.to_string(h.chain),
      held: h.held,
      staked: h.staked,
      claimable: h.claimable,
      page: h.token && PublicDocuments.url(Paths.token(h.token.auction))
    }
  end
end
