defmodule Regents.Autolaunch.LabProjection do
  @moduledoc false
  require Ash.Query
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{Auction, Bid, LaunchJob, Subject, Token}

  @actor %System{}
  @domain Regents.Autolaunch
  @id_pattern ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/

  def id_constraints, do: [min_length: 1, max_length: 128, trim?: false, match: @id_pattern]

  def project_launch(
        %{review: %{"chain" => %{"chain_id" => cid}, "signer" => signer, "facts" => f}} = op,
        res
      )
      when is_map(res) do
    transaction(fn ->
      base_launch_auction(op, cid, signer, f, %{
        quote_token_symbol: "REGENT",
        quote_token_decimals: 18,
        auction_address: res["auction"],
        token_address: res["subject"],
        contracts_version: Regents.Autolaunch.Lab.current!().version,
        quote_token_address: f["regent"],
        required_currency_raised: f["terms"]["required_regent_raised"],
        treasury_address: res["treasury"],
        treasury_security_report_id: f["treasury_security"]["report_id"]
      })
      |> Regents.Autolaunch.record_launch_auction(actor: @actor, return_notifications?: true)
      |> project_launch_records(cid, signer, f, res)
    end)
  end

  def project_stocks_launch(
        %{review: %{"chain" => %{"chain_id" => cid}, "signer" => signer, "facts" => f}} = op,
        res
      )
      when is_map(res) do
    base_launch_auction(op, cid, signer, f, %{
      kind: :stocks,
      auction_address: res["auction"],
      contracts_version: Regents.Autolaunch.Stocks.Lab.current!().version,
      token_address: res["new_token"],
      quote_token_address: f["stock"],
      quote_token_symbol: f["stock_symbol"],
      quote_token_decimals: String.to_integer(f["stock_decimals"]),
      required_currency_raised: f["required_stock_raised"],
      treasury_address: f["launchpad"]
    })
    |> Regents.Autolaunch.record_launch_auction(actor: @actor, return_notifications?: true)
    |> case do
      {:ok, %Auction{__metadata__: %{upsert_skipped: true}}, _} -> {:ok, []}
      {:ok, _, notes} -> {:ok, notes}
      err -> err
    end
  end

  defp base_launch_auction(op, cid, signer, f, extra) do
    Map.merge(
      %{
        title: f["name"],
        summary: f["description"],
        token_symbol: f["symbol"],
        website: f["website"],
        telegram: f["telegram"],
        discord: f["discord"],
        links: f["links"],
        image: f["image"],
        featured: false,
        current_clearing_price: "0",
        chain_id: cid,
        origin: :site,
        creator_human_account_id: op.human_account_id,
        creator_address: String.downcase(signer),
        state: :created
      },
      extra
    )
  end

  def project_bid(ctx, res) when is_map(res) do
    transact(fn ->
      create(Bid, :record_from_chain, %{
        bid_id: bid_identity(ctx.auction_address, res["onchain_bid_id"]),
        auction_id: ctx.auction_id,
        owner_address: ctx.signer,
        amount: res["amount"],
        max_price: ctx.max_price,
        auction_address: ctx.auction_address,
        onchain_bid_id: res["onchain_bid_id"]
      })
    end)
  end

  def project_settlement(ctx, step, res) when step in ["exit", "claim"] and is_map(res) do
    transact(fn ->
      with {:ok, cur} <- read_bid_for_projection(ctx.bid_id),
           do: create(Bid, :project_lab, settlement_attrs(cur, step, res, ctx.claim_next?))
    end)
  end

  defp settlement_attrs(cur, step, res, claim_next?) do
    next = settled_status(step, res, claim_next?)

    cur
    |> Map.take(~w(bid_id auction_id owner_address amount max_price current_clearing_price
      estimated_tokens_if_end_now auction_address onchain_bid_id)a)
    |> Map.merge(%{
      status: if(Bid.forward?(cur.status, next), do: next, else: cur.status),
      exited_at: cur.exited_at || DateTime.utc_now(),
      claimed_at: cur.claimed_at || if(step == "claim", do: DateTime.utc_now()),
      currency_refunded: res["currency_refunded_units"] || cur.currency_refunded,
      tokens_filled: res["tokens_filled_units"] || cur.tokens_filled,
      tokens_claimed: res["tokens_claimed_units"] || cur.tokens_claimed
    })
  end

  def project_graduated_token(%Auction{state: :graduated} = a) do
    with {:ok, sid} <- token_subject(a),
         {:ok, tok} <- Regents.Autolaunch.get_token_for_projection(a.id, actor: @actor),
         {:ok, _} <-
           create(Token, :project_lab, %{
             auction_id: a.id,
             subject_id: sid,
             name: a.title,
             symbol: a.token_symbol,
             summary: a.summary,
             graduated_at: if(tok, do: tok.graduated_at, else: DateTime.utc_now()),
             treasury_address: a.treasury_address
           }),
         do: :ok
  end

  def project_graduated_token(_), do: :ok
  def project_token_price(_, nil), do: {:ok, false}

  def project_token_price(auction_id, pq) when is_binary(pq) do
    case Regents.Autolaunch.get_token_for_projection(auction_id, actor: @actor) do
      {:ok, %Token{price_quote: ^pq}} ->
        {:ok, false}

      {:ok, %Token{} = tok} ->
        case Regents.Autolaunch.set_subject_token_price(tok, pq, "pool", DateTime.utc_now(),
               actor: @actor
             ) do
          {:ok, _} -> {:ok, true}
          err -> err
        end

      {:ok, nil} ->
        {:ok, false}

      err ->
        err
    end
  end

  def subject_identity(addr) when is_binary(addr),
    do: "lab:" <> (addr |> String.downcase() |> String.trim_leading("0x"))

  def launch_identity(id), do: "lab:#{id}"
  def bid_identity(addr, bid_id), do: "#{subject_identity(addr)}:#{bid_id}"
  defp token_subject(%Auction{kind: :stocks}), do: {:ok, nil}

  defp token_subject(%Auction{kind: :agent, id: id}) do
    LaunchJob
    |> Ash.Query.for_read(:read, %{}, domain: @domain, actor: @actor)
    |> Ash.Query.filter(auction_id == ^id)
    |> Ash.read_one()
    |> present(:launch_not_found)
    |> case do
      {:ok, l} -> {:ok, l.agent_id}
      err -> err
    end
  end

  defp read_bid_for_projection(bid_id) do
    Bid
    # System projection of a verified lab result; no actor.
    |> Ash.Query.for_read(:mine, %{}, domain: @domain, authorize?: false)
    |> Ash.Query.filter(bid_id == ^bid_id)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one()
    |> present(:bid_not_found)
  end

  defp create(res, act, attrs, opts \\ []),
    do:
      res
      |> Ash.Changeset.for_create(act, attrs, domain: @domain, actor: @actor)
      |> Ash.create(opts)

  defp transact(w) do
    case transaction(w) do
      {:ok, _} -> :ok
      err -> err
    end
  end

  defp transaction(w) do
    Ash.transaction(Auction, fn ->
      case w.() do
        {:ok, v} -> v
        {:error, r} -> Ash.DataLayer.rollback(Auction, r)
      end
    end)
  end

  defp project_launch_records(
         {:ok, %Auction{__metadata__: %{upsert_skipped: true}}, _},
         _,
         _,
         _,
         _
       ),
       do: {:ok, []}

  defp project_launch_records({:ok, auction, n1}, cid, signer, f, res) do
    sid = subject_identity(res["subject"])

    with {:ok, _, n2} <-
           create(
             Subject,
             :project_lab,
             %{
               subject_id: sid,
               subject_kind: "regent",
               chain_id: cid,
               token_address: res["subject"],
               ingress_address: res["escrow"],
               treasury_address: res["treasury"],
               factory_address: f["factory"],
               creator_address: signer
             },
             return_notifications?: true
           ),
         {:ok, _, n3} <-
           create(
             LaunchJob,
             :project_lab,
             %{
               job_id: launch_identity(res["launch_id"]),
               agent_id: sid,
               agent_name: f["name"],
               token_name: f["name"],
               token_symbol: f["symbol"],
               chain_id: cid,
               auction_id: auction.id,
               agent_safe_address: res["treasury"],
               auction_address: res["auction"],
               token_address: res["subject"],
               hook_address: f["hook"],
               treasury_address: res["treasury"]
             },
             return_notifications?: true
           ),
         do: {:ok, n1 ++ n2 ++ n3}
  end

  defp project_launch_records(err, _, _, _, _), do: err
  defp settled_status("claim", _, _), do: :claimed
  defp settled_status("exit", %{"tokens_filled" => "0"}, _), do: :returned
  defp settled_status("exit", _, true), do: :claimable
  defp settled_status("exit", _, false), do: :awaiting_claim
  defp present({:ok, nil}, r), do: {:error, r}
  defp present(res, _), do: res
end

defmodule Regents.Autolaunch.BidIdentity do
  @moduledoc false
  defdelegate constraints, to: Regents.Autolaunch.LabProjection, as: :id_constraints
end

defmodule Regents.Autolaunch.LaunchIdentity do
  @moduledoc false
  defdelegate constraints, to: Regents.Autolaunch.LabProjection, as: :id_constraints
end

defmodule Regents.Autolaunch.SubjectIdentity do
  @moduledoc false
  defdelegate constraints, to: Regents.Autolaunch.LabProjection, as: :id_constraints
end
