defmodule Regents.Autolaunch.LaunchActions do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.{Lab, LabRpc, LaunchDraft, LaunchLinks, LaunchOperation}
  alias Regents.Autolaunch.{ReadFailure, TreasurySecurity}
  alias Regents.Autolaunch.Stocks.{Amounts, LaunchOperations}

  @factory_abi Application.app_dir(
                 :regents,
                 "priv/autolaunch/abi/regents-autolaunch-factory-v3.json"
               )
  @strategy_abi Application.app_dir(:regents, "priv/autolaunch/abi/regent-lbp-strategy-v3.json")
  @external_resource @factory_abi
  @external_resource @strategy_abi
  @created_sig "LaunchCreated(uint256,address,address,address,address,address,uint64,uint64)"
  @created_topic "0x98bf615dd919b6d317dc5bb1beac4c0f8b834256c7076d92cabb8a7e32136ce8"
  @term_sigs [
    start_delay_blocks: "START_DELAY_BLOCKS()",
    auction_duration_blocks: "AUCTION_DURATION_BLOCKS()",
    claim_delay_blocks: "CLAIM_DELAY_BLOCKS()",
    migration_delay_blocks: "MIGRATION_DELAY_BLOCKS()",
    auction_allocation: "AUCTION_ALLOCATION()",
    reserve_allocation: "RESERVE_ALLOCATION()",
    pending_allocation: "PENDING_ALLOCATION()",
    floor_price_q96: "FLOOR_PRICE_Q96()",
    bid_tick_q96: "BID_TICK_SPACING_Q96()",
    required_regent_raised: "REQUIRED_REGENT_RAISED()",
    pool_fee: "POOL_FEE()",
    pool_tick_spacing: "POOL_TICK_SPACING()"
  ]
  @term_keys Keyword.keys(@term_sigs)
  @metadata [name: 64, symbol: 16, description: 512, website: 256]
  @frozen_refused_treasuries [
    "0x498581fF718922c3f8e6A244956aF099B2652b2b",
    "0x7C5f5A4bBd8fD63184577525326123B519429bDc",
    "0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5"
  ]
  @floor_price_q96 4_294_967_300
  @decimals 18
  @total_supply 100_000_000_000

  @after_compile __MODULE__
  # sobelow_skip ["Traversal.FileModule"]
  def __after_compile__(_env, _bc) do
    fac = @factory_abi |> File.read!() |> Jason.decode!()
    str = @strategy_abi |> File.read!() |> Jason.decode!()
    Abi.declared!(fac, "event", @created_sig)

    for s <- ["factory()", "hook()", "lpLocker()" | Keyword.values(@term_sigs)],
        do: Abi.declared!(str, "function", s)
  end

  def launch_created_topic, do: @created_topic

  def prepare(draft_id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer, lease: lease}} <-
           LaunchOperations.signed_in_wallet(addr, opts, LaunchOperation),
         {:ok, draft} <- owned_draft(draft_id, actor),
         {:ok, rev} <- draft |> review(signer) |> unread_logged(),
         {:ok, op} <- open(lease, draft, signer, rev),
         do: {:ok, reviewed(op)}
  end

  defp unread_logged({:error, %{errors: _} = err} = unread) do
    ReadFailure.log("launch review read", err)
    unread
  end

  defp unread_logged(ans), do: ans

  def review(draft, signer) do
    with {:ok, fields} <- launchable(draft),
         {:ok, snap} <- snapshot(),
         :ok <- reviewable(fields, snap),
         {:ok, rep} <- review_treasury(draft),
         do: {:ok, saved_review(draft, fields, signer, snap, rep)}
  end

  def current(%{facts: facts}, opts) do
    with %Human{} = actor <- Keyword.get(opts, :actor),
         {:ok, draft} <- owned_draft(facts["draft_id"], actor),
         {:ok, snap} <- snapshot() do
      if standing?(snap, facts) and treasury_standing?(draft, facts), do: :current, else: :changed
    else
      _ -> :unread
    end
  end

  defp standing?(s, f) do
    not s.paused and Address.equal?(s.strategy_factory, s.factory) and
      Address.equal?(s.factory, f["factory"]) and Address.equal?(s.strategy, f["strategy"]) and
      Address.equal?(s.hook, f["hook"])
  end

  defp treasury_standing?(draft, facts) do
    case review_treasury(draft) do
      {:ok, rep} -> stored(treasury_binding(rep)) == facts["treasury_security"]
      {:error, _} -> false
    end
  end

  def launches_paused do
    case chain_snapshot() do
      {:ok, %{paused: p}} -> {:ok, p}
      err -> err
    end
  end

  def verify_launch(%{"signer" => signer, "step" => step, "facts" => facts}, hash) do
    with {:ok, c} <- Lab.current(),
         {:ok, out} <- LabRpc.outcome(LabRpc.opts(c), signer, step, hash),
         do: settled(out, signer, facts, c)
  end

  defdelegate reviewed(op), to: LaunchOperations
  def terms, do: Enum.map(@term_keys, &Atom.to_string/1)
  def schedule(:v2), do: %{opens: 300, length: 86_401, claim: 64, pool: 128}
  def schedule(:v3), do: %{opens: 3_000, length: 864_001, claim: 640, pool: 1_280}
  def schedule, do: schedule(Lab.current!().version)

  def opening do
    p = Amounts.format_cca_price(@floor_price_q96, @decimals, @decimals)
    %{price: p, fdv: p |> Decimal.new(max_digits: :infinity) |> Decimal.mult(@total_supply)}
  end

  defp saved_review(draft, f, signer, snap, rep) do
    c = Lab.current!()
    args = [[f.name, f.symbol, f.description, f.website, f.image, f.treasury]]

    step =
      LabRpc.abi_step(
        "launch",
        snap.factory,
        Lab.abi!(c, :factory),
        "launch((string,string,string,string,string,address))",
        args
      )

    %{
      "chain" => Client.chain(c),
      "signer" => signer,
      "step" => step,
      "facts" => %{
        "draft_id" => draft.id,
        "name" => f.name,
        "symbol" => f.symbol,
        "description" => f.description,
        "website" => f.website,
        "telegram" => f.telegram,
        "discord" => f.discord,
        "links" => f.links,
        "image" => f.image,
        "treasury" => f.treasury,
        "treasury_path" => "#{draft.treasury_path}",
        "agent_set_fields" => Enum.map(draft.agent_set_fields, &Atom.to_string/1),
        "treasury_security" => treasury_binding(rep),
        "required_regent_raised" =>
          Rpc.format_units(snap.terms.required_regent_raised + 1, @decimals),
        "regent" => snap.regent,
        "factory" => snap.factory,
        "strategy" => snap.strategy,
        "hook" => snap.hook,
        "block_number" => snap.block.number,
        "block_hash" => snap.block.hash,
        "terms" => Map.new(snap.terms, fn {id, v} -> {"#{id}", "#{v}"} end),
        "risk" => risk_copy()
      }
    }
    |> stored()
  end

  defp stored(v), do: v |> Jason.encode!() |> Jason.decode!()

  defp risk_copy do
    if Lab.test_chain?(),
      do:
        "Your wallet creates this launch on a Base fork with test assets and no mainnet value. There is no launch fee.",
      else:
        "Your wallet creates this launch on Base. There is no launch fee, so no REGENT moves. A launch cannot be undone."
  end

  defp owned_draft(id, actor) do
    case Regents.Autolaunch.get_my_launch_draft(id, actor: actor) do
      {:ok, nil} -> unavailable(:launch_draft_not_found)
      {:ok, d} -> {:ok, d}
      {:error, _} -> unavailable(:launch_draft_unavailable)
    end
  end

  defp launchable(d) do
    f = %{
      name: d.name,
      symbol: d.symbol,
      description: d.description,
      website: LaunchDraft.onchain_website(d)
    }

    with :ok <- metadata(d, f),
         :ok <-
           if(LaunchDraft.treasury_confirmation_needed?(d),
             do: unavailable(:agent_treasury_unconfirmed),
             else: :ok
           ),
         true <- LaunchDraft.treasury_complete?(d),
         {:ok, tr} <- Address.normalize(d.treasury) do
      {:ok,
       Map.merge(f, %{
         telegram: d.telegram,
         discord: d.discord,
         links: LaunchLinks.others(d),
         image: d.image,
         treasury: tr
       })}
    else
      v when v in [false, :error] -> unavailable(:launch_treasury_invalid)
      err -> err
    end
  end

  defp metadata(d, f) do
    if LaunchDraft.token_details_complete?(d) and
         Enum.all?(@metadata, fn {k, lim} -> within?(Map.fetch!(f, k), lim) end),
       do: :ok,
       else: unavailable(:launch_metadata_incomplete)
  end

  defp within?(v, lim), do: is_binary(v) and v != "" and String.valid?(v) and byte_size(v) <= lim

  defp snapshot do
    case chain_snapshot() do
      {:ok, s} -> complete(s)
      err -> LaunchOperations.chain(err, LaunchOperation)
    end
  end

  defp complete(
         %{
           factory: f,
           strategy: st,
           strategy_factory: b,
           hook: h,
           lp_locker: lp,
           paused: p,
           terms: ts,
           block: %{number: n, hash: _}
         } = s
       ) do
    ok? =
      is_boolean(p) and is_integer(n) and
        Enum.all?([f, st, b, h, lp], &match?({:ok, _}, Address.normalize(&1))) and
        Enum.sort(Map.keys(ts)) == Enum.sort(@term_keys) and
        Enum.all?(Map.values(ts), &is_integer/1)

    if ok?, do: {:ok, s}, else: unavailable(:launch_snapshot_incomplete)
  end

  defp complete(_), do: unavailable(:launch_snapshot_incomplete)

  defp reviewable(f, s) do
    refused = [s.factory, s.strategy, s.hook, s.lp_locker | @frozen_refused_treasuries]

    cond do
      not match?(%{regent: r} when is_binary(r), s) or
          not Address.equal?(s.regent, Abi.regent_address()) ->
        unavailable(:regent_address_mismatch)

      s.paused ->
        unavailable(:launches_paused)

      Enum.any?(refused, &Address.equal?(f.treasury, &1)) ->
        unavailable(:launch_treasury_refused)

      not Address.equal?(s.strategy_factory, s.factory) ->
        unavailable(:strategy_not_bound)

      true ->
        :ok
    end
  end

  defp open(lease, draft, signer, rev) do
    LaunchOperations.transact(
      lease,
      fn acct ->
        case LaunchOperations.signer_matches(acct, signer, LaunchOperation) do
          :ok ->
            LaunchOperation.prepare(
              %{
                action_id: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower),
                human_account_id: acct.id,
                launch_draft_id: draft.id,
                review: rev,
                signer: signer,
                step: :launch
              },
              actor: %System{}
            )

          err ->
            err
        end
      end,
      LaunchOperation
    )
  end

  defp review_treasury(d) do
    if Lab.test_chain?(),
      do:
        {:ok, %{"mode" => "local_lab", "address" => d.treasury, "path" => "#{d.treasury_path}"}},
      else: production_treasury(d)
  end

  defp production_treasury(d) do
    req = if d.treasury_path == :safe, do: :verified, else: :observed

    case Regents.Autolaunch.current_treasury_security(d.treasury, actor: nil) do
      {:ok, nil} ->
        unavailable(:treasury_report_missing)

      :error ->
        unavailable(:launch_treasury_invalid)

      {:ok, rep} ->
        with {:ok, rep} <- TreasurySecurity.revalidate_bound(rep, req),
             true <- Address.equal?(d.treasury, rep.address),
             true <- custody_matches?(d.treasury_path, rep.classification) do
          {:ok, rep}
        else
          false -> unavailable(:treasury_security_changed)
          err -> err
        end

      err ->
        err
    end
  end

  defp custody_matches?(:safe, :supported_safe), do: true
  defp custody_matches?(:eoa, :eoa), do: true

  defp custody_matches?(:contract, c)
       when c in [:delegated_eoa, :unknown_contract, :safe_1_of_1, :split, :unsupported], do: true

  defp custody_matches?(_, _), do: false
  defp treasury_binding(%{"mode" => "local_lab"} = b), do: b

  defp treasury_binding(r) do
    %{
      "report_id" => r.id,
      "address" => r.address,
      "configuration_fingerprint" => r.configuration_fingerprint,
      "source_block_hash" => r.source_block_hash,
      "source_block_number" => r.source_block_number,
      "classification" => "#{r.classification}",
      "verification_state" => "#{r.verification_state}",
      "evidence" => %{
        "usdc" => r.usdc_evidence,
        "regent" => r.regent_evidence,
        "outbound" => r.outbound_evidence
      }
    }
  end

  defp chain_snapshot do
    with {:ok, c, b, o} <- LabRpc.current([:factory, :strategy, :regent]),
         {:ok, paused} <- LabRpc.bool(c, :factory, "launchesPaused()", [], b, o),
         {:ok, st} <- LabRpc.address(c, :factory, "strategy()", [], b, o),
         true <- Address.equal?(st, Lab.address!(c, :strategy)),
         {:ok, sf} <- LabRpc.address(c, :strategy, "factory()", [], b, o),
         {:ok, h} <- LabRpc.address(c, :strategy, "hook()", [], b, o),
         true <- Address.equal?(h, Lab.address!(c, :hook)),
         {:ok, lp} <- LabRpc.address(c, :strategy, "lpLocker()", [], b, o),
         true <- Address.equal?(lp, Lab.address!(c, :lp_locker)),
         {:ok, ts} <- read_terms(c, b, o) do
      {:ok,
       %{
         factory: Lab.address!(c, :factory),
         strategy: st,
         strategy_factory: sf,
         hook: h,
         lp_locker: lp,
         paused: paused,
         terms: ts,
         block: b,
         regent: Lab.address!(c, :regent)
       }}
    else
      false -> {:error, :lab_contract_mismatch}
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp read_terms(c, b, o) do
    Enum.reduce_while(@term_sigs, {:ok, %{}}, fn {k, sig}, {:ok, acc} ->
      case LabRpc.uint(c, :strategy, sig, [], b, o) do
        {:ok, v} -> {:cont, {:ok, Map.put(acc, k, v)}}
        err -> {:halt, err}
      end
    end)
  end

  defp launch_created(logs, factory) do
    with {:ok, {[lid, lw, sw], [aw, ew, tw, s, e]}} when lid > 0 <-
           Abi.one_event(logs, @created_topic, factory, 3, 5),
         {:ok, launcher} <- Abi.word_address(lw),
         {:ok, subject} <- Abi.word_address(sw),
         {:ok, auction} <- Abi.word_address(aw),
         {:ok, escrow} <- Abi.word_address(ew),
         {:ok, treasury} <- Abi.word_address(tw) do
      {:ok,
       %{
         launch_id: lid,
         launcher: launcher,
         subject: subject,
         auction: auction,
         escrow: escrow,
         treasury: treasury,
         start_block: s,
         end_block: e
       }}
    else
      _ -> :error
    end
  end

  defp settled(st, _, _, _) when st in [:pending, :reverted], do: {:ok, %{outcome: st}}

  defp settled({:success, logs}, signer, facts, c) do
    o = LabRpc.opts(c)

    with {:ok, blk} <- LabRpc.block_from_logs(logs),
         {:ok, ev} <- launch_created(logs, Lab.address!(c, :factory)),
         true <-
           Address.equal?(ev.launcher, signer) and Address.equal?(ev.treasury, facts["treasury"]),
         {:ok, ws} <- LabRpc.words(c, :factory, "launches(uint256)", [ev.launch_id], 5, blk, o),
         {:ok, lid} <-
           LabRpc.uint(c, :factory, "launchIdOfSubject(address)", [ev.subject], blk, o),
         true <- lid == ev.launch_id and record_matches?(ws, ev) do
      {:ok,
       %{
         outcome: :confirmed,
         result: %{
           "launch_id" => "#{ev.launch_id}",
           "subject" => ev.subject,
           "auction" => ev.auction,
           "escrow" => ev.escrow,
           "treasury" => ev.treasury,
           "start_block" => "#{ev.start_block}",
           "end_block" => "#{ev.end_block}",
           "local_block_hash" => blk.hash
         }
       }}
    else
      {:error, r} -> {:error, r}
      _ -> {:ok, %{outcome: :unverified}}
    end
  end

  defp record_matches?([_, _, _, _, _] = ws, ev) do
    Enum.zip(ws, [ev.launcher, ev.subject, ev.auction, ev.escrow, ev.treasury])
    |> Enum.all?(fn {w, tgt} ->
      match?({:ok, a} when is_binary(a), Abi.word_address(w)) and
        Address.equal?(elem(Abi.word_address(w), 1), tgt)
    end)
  end

  defp record_matches?(_, _), do: false
  defp unavailable(r), do: LaunchOperations.unavailable(r, LaunchOperation)
end
