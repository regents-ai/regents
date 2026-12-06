defmodule Regents.Autolaunch.Robinhood.StocksLaunchActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [chain: 1, unavailable: 1]
  alias RegentChain.Address
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.{Abi, Client, Lifecycle, Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.{Lab, StocksLaunchChainClient}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.{Amounts, LaunchActions, LaunchOperations}

  @new_decimals 18

  def prepare(draft_id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer}} <- LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, draft} <- LaunchActions.owned_draft(draft_id, actor, :robinhood),
         {:ok, rev} <- review(draft, signer),
         {:ok, _} <- keep(rev, actor),
         do: {:ok, rev}
  end

  def review(%{chain: :robinhood} = draft, signer) do
    with {:ok, f} <- LaunchActions.launchable(draft),
         {:ok, c} <- robinhood_lab(),
         {:ok, snap} <- chain(StocksLaunchChainClient.snapshot(%{stock: f.stock})),
         {:ok, ex} <- LaunchActions.executable(snap),
         do: {:ok, build(draft, f, ex, signer, snap, c)}
  end

  def kept(%{signer: signer, facts: f}) do
    %{
      chain_id: Lab.chain_id(),
      signer: signer,
      name: f["name"],
      symbol: f["symbol"],
      stock: f["stock"],
      telegram: f["telegram"],
      discord: f["discord"],
      links: f["links"]
    }
  end

  def current(%{facts: f}) do
    case chain(StocksLaunchChainClient.snapshot(%{stock: f["stock"]})) do
      {:ok, s} -> if LaunchActions.standing?(s, f), do: :current, else: :changed
      {:error, _} -> :unread
    end
  end

  defp keep(rev, %Human{human_account_id: id}),
    do:
      Regents.Autolaunch.record_robinhood_launch_review(Map.put(kept(rev), :human_account_id, id),
        actor: %System{}
      )

  def confirmed(%{signer: s, steps: [step], facts: f}, hash),
    do: chain(StocksLaunchChainClient.verify(s, step, f, hash))

  def launches(addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, c} <- robinhood_lab(),
         rpc = Lab.rpc_opts(c),
         {:ok, blk} <- chain(Rpc.latest_block(rpc)),
         {:ok, logs} <- launch_logs(s, blk, c, rpc),
         {:ok, ls} <- launch_records(logs, s, blk, c, rpc),
         do: {:ok, %{block: blk, launches: ls}}
  end

  defp build(draft, f, ex, signer, snap, c) do
    sched = LaunchActions.schedule(:robinhood)

    price =
      ex.floor_price_q96
      |> Amounts.format_cca_price(ex.stock_decimals, @new_decimals)
      |> Decimal.new(max_digits: :infinity)

    args = [[[f.name, f.symbol, f.description, f.website, f.image], f.stock]]

    step =
      LabRpc.abi_step(
        "launch",
        snap.launchpad,
        Lab.abi!(c, :stocks_launchpad),
        RobinhoodLabAbi.stocks_launch_signature(),
        args
      )

    %{
      signer: signer,
      chain: Client.chain(c),
      steps: [step],
      facts: LaunchActions.base_facts(:robinhood, draft, f, ex, sched, snap, risk_copy()),
      review: [
        ["Launch fee", "None"],
        [
          "Minimum raise",
          "#{RegentFormat.token_amount(LaunchActions.minimum_raise(), ex.stock_decimals)} #{f.stock_symbol}"
        ],
        [
          "Bidding opens",
          "#{LaunchActions.schedule_copy(:robinhood, sched.opens)} after the launch is created"
        ],
        ["Auction length", LaunchActions.schedule_copy(:robinhood, sched.length)],
        [
          "Starting price",
          "#{RegentFormat.amount(price)} #{f.stock_symbol} per token, the lowest the auction accepts"
        ]
      ]
    }
  end

  defp risk_copy do
    net =
      if Lab.test_chain?(),
        do: "the local Robinhood lab with test assets and no mainnet value",
        else: "Robinhood Chain (chain #{Lab.chain_id()})"

    "Your wallet creates this launch on #{net}. There is no launch fee."
  end

  defp launch_logs("0x" <> hex, blk, c, rpc) do
    filter = %{
      address: Lab.address!(c, :stocks_launchpad),
      fromBlock: "0x0",
      toBlock: "0x" <> Integer.to_string(blk.number, 16),
      topics: [
        LabAbi.topic(RobinhoodLabAbi.stock_launch_created_signature()),
        nil,
        "0x" <> String.pad_leading(hex, 64, "0")
      ]
    }

    case Rpc.request("eth_getLogs", [filter], rpc) do
      {:ok, logs} when is_list(logs) -> {:ok, logs}
      {:ok, _} -> unavailable(:invalid_chain_response)
      {:error, r} -> chain({:error, r})
    end
  end

  defp launch_records(logs, signer, blk, c, rpc) do
    {lp, abi} = {Lab.address!(c, :stocks_launchpad), Lab.abi!(c, :stocks_launchpad)}
    {sig, shape} = {RobinhoodLabAbi.stock_launch_created_signature(), RobinhoodLabAbi.shape(:v2)}

    Enum.reduce_while(logs, {:ok, []}, fn log, {:ok, acc} ->
      with {:ok, cr} <- StockVenue.launch_created([log], abi, sig, lp),
           true <- Address.equal?(cr.launcher, signer),
           {:ok, ws} <-
             LabRpc.abi_words(
               lp,
               abi,
               "launches(uint256)",
               [cr.launch_id],
               shape.record_words,
               blk,
               rpc
             ),
           {:ok, l} <- launch_record(cr, RobinhoodLabAbi.record(shape, ws)) do
        {:cont, {:ok, [l | acc]}}
      else
        {:error, :chain_unavailable} -> {:halt, unavailable(:chain_unavailable)}
        _ -> {:halt, unavailable(:invalid_chain_response)}
      end
    end)
    |> case do
      {:ok, ls} -> {:ok, Enum.reverse(ls)}
      err -> err
    end
  end

  defp launch_record(cr, r) do
    with {:ok, lr} <- Abi.word_address(r.launcher),
         {:ok, nt} <- Abi.word_address(r.new_token),
         {:ok, stk} <- Abi.word_address(r.currency),
         {:ok, a} <- Abi.word_address(r.auction),
         true <-
           Address.equal?(lr, cr.launcher) and Address.equal?(nt, cr.new_token) and
             Address.equal?(stk, cr.stock) and Address.equal?(a, cr.auction) and
             r.start_block == cr.start_block and r.end_block == cr.end_block,
         {:ok, lc} <- Lifecycle.fetch(r.lifecycle) do
      {:ok,
       %{
         "launch_id" => "#{cr.launch_id}",
         "launcher" => lr,
         "new_token" => nt,
         "stock" => stk,
         "auction" => a,
         "start_block" => "#{r.start_block}",
         "end_block" => "#{r.end_block}",
         "claim_block" => "#{r.claim_block}",
         "migration_block" => "#{r.migration_block}",
         "lifecycle" => "#{lc}"
       }}
    else
      _ -> :error
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(:robinhood_unavailable)
    end
  end
end

defmodule Regents.Autolaunch.Robinhood.StocksLaunchChainClient do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.Lab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi

  def snapshot(%{stock: stock}),
    do:
      StockVenue.launch_snapshot(%{
        lab: Lab,
        launchpad_key: :stocks_launchpad,
        hook_key: :stocks_hook,
        stock: stock,
        strict?: true
      })

  def verify(signer, %{to: to, data: data}, facts, hash) do
    with {:ok, c} <- Lab.current(),
         opts = Lab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(opts),
         {:ok, out} <- Rpc.canonical_outcome(hash, signer, to, data, blk, opts) do
      StockVenue.verify_launch(
        %{
          lab: Lab,
          launchpad_key: :stocks_launchpad,
          event_sig: RobinhoodLabAbi.stock_launch_created_signature(),
          shape: fn _ -> RobinhoodLabAbi.shape(:v2) end,
          record: &RobinhoodLabAbi.record/2,
          stock_field: :currency
        },
        out,
        signer,
        facts,
        c
      )
    end
  end
end
