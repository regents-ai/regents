defmodule Regents.Autolaunch.Robinhood.StocksLaunchActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [chain: 1, unavailable: 1]
  alias RegentChain.{Address, Review}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.{Abi, Client, Lifecycle, Rpc, StockVenue}
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Robinhood.{Lab, StocksLaunchChainClient}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.{Amounts, LaunchActions, LaunchOperations}

  @new_decimals 18

  def prepare(draft_id, address, opts) do
    with {:ok, %{actor: actor, signer: signer}} <-
           LaunchOperations.signed_in_wallet(address, opts),
         {:ok, draft} <- owned_draft(draft_id, actor),
         {:ok, review} <- review(draft, signer),
         {:ok, _kept} <- keep(review, actor),
         do: {:ok, review}
  end

  def review(%{chain: :robinhood} = draft, signer) do
    with {:ok, fields} <- LaunchActions.launchable(draft),
         {:ok, config} <- robinhood_lab(),
         {:ok, snapshot} <- chain(StocksLaunchChainClient.snapshot(%{stock: fields.stock})),
         {:ok, executable} <- LaunchActions.executable(snapshot),
         do: {:ok, build(draft, fields, executable, signer, snapshot, config)}
  end

  def kept(%{signer: signer, facts: facts}) do
    %{
      chain_id: Lab.chain_id(),
      signer: signer,
      name: facts["name"],
      symbol: facts["symbol"],
      stock: facts["stock"],
      telegram: facts["telegram"],
      discord: facts["discord"],
      links: facts["links"]
    }
  end

  def current(%{facts: facts}) do
    case chain(StocksLaunchChainClient.snapshot(%{stock: facts["stock"]})) do
      {:ok, snapshot} -> if LaunchActions.standing?(snapshot, facts), do: :current, else: :changed
      {:error, _} -> :unread
    end
  end

  defp keep(review, %Human{human_account_id: account_id}),
    do:
      Regents.Autolaunch.record_robinhood_launch_review(
        Map.put(kept(review), :human_account_id, account_id),
        actor: %System{}
      )

  def confirmed(%{signer: signer, steps: [step], facts: facts}, hash),
    do: chain(StocksLaunchChainClient.verify(signer, step, facts, hash))

  def launches(address, opts) do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts),
         {:ok, config} <- robinhood_lab(),
         rpc = Lab.rpc_opts(config),
         {:ok, block} <- chain(Rpc.latest_block(rpc)),
         {:ok, logs} <- launch_logs(signer, block, config, rpc),
         {:ok, launches} <- launch_records(logs, signer, block, config, rpc) do
      {:ok, %{block: block, launches: launches}}
    end
  end

  defp build(draft, fields, executable, signer, snapshot, config) do
    schedule = LaunchActions.schedule(:robinhood)

    price =
      executable.floor_price_q96
      |> Amounts.format_cca_price(executable.stock_decimals, @new_decimals)
      |> Decimal.new(max_digits: :infinity)

    data =
      LabAbi.encode(
        Lab.abi!(config, :stocks_launchpad),
        RobinhoodLabAbi.stocks_launch_signature(),
        [
          [
            [fields.name, fields.symbol, fields.description, fields.website, fields.image],
            fields.stock
          ]
        ]
      )

    %{
      signer: signer,
      chain: Client.chain(config),
      steps: [Review.step("launch", snapshot.launchpad, data)],
      facts:
        LaunchActions.base_facts(
          :robinhood,
          draft,
          fields,
          executable,
          schedule,
          snapshot,
          risk_copy()
        ),
      review: [
        ["Launch fee", "None"],
        [
          "Minimum raise",
          "#{RegentFormat.token_amount(LaunchActions.minimum_raise(), executable.stock_decimals)} #{fields.stock_symbol}"
        ],
        [
          "Bidding opens",
          "#{LaunchActions.schedule_copy(:robinhood, schedule.opens)} after the launch is created"
        ],
        ["Auction length", LaunchActions.schedule_copy(:robinhood, schedule.length)],
        [
          "Starting price",
          "#{RegentFormat.amount(price)} #{fields.stock_symbol} per token, the lowest the auction accepts"
        ]
      ]
    }
  end

  defp risk_copy do
    network =
      if Lab.test_chain?(),
        do: "the local Robinhood lab with test assets and no mainnet value",
        else: "Robinhood Chain (chain #{Lab.chain_id()})"

    "Your wallet creates this launch on #{network}. There is no launch fee."
  end

  defp launch_logs(signer, block, config, rpc) do
    "0x" <> signer_hex = signer

    filter = %{
      address: Lab.address!(config, :stocks_launchpad),
      fromBlock: "0x0",
      toBlock: "0x" <> Integer.to_string(block.number, 16),
      topics: [
        LabAbi.topic(RobinhoodLabAbi.stock_launch_created_signature()),
        nil,
        "0x" <> String.pad_leading(signer_hex, 64, "0")
      ]
    }

    case Rpc.request("eth_getLogs", [filter], rpc) do
      {:ok, logs} when is_list(logs) -> {:ok, logs}
      {:ok, _} -> unavailable(:invalid_chain_response)
      {:error, reason} -> chain({:error, reason})
    end
  end

  defp launch_records(logs, signer, block, config, rpc) do
    launchpad = Lab.address!(config, :stocks_launchpad)
    abi = Lab.abi!(config, :stocks_launchpad)
    sig = RobinhoodLabAbi.stock_launch_created_signature()
    shape = RobinhoodLabAbi.shape(:v2)

    Enum.reduce_while(logs, {:ok, []}, fn log, {:ok, launches} ->
      with {:ok, created} <- StockVenue.launch_created([log], abi, sig, launchpad),
           true <- Address.equal?(created.launcher, signer),
           {:ok, words} <-
             Rpc.call_words(
               launchpad,
               LabAbi.encode(abi, "launches(uint256)", [created.launch_id]),
               block,
               shape.record_words,
               rpc
             ),
           {:ok, launch} <- launch_record(created, RobinhoodLabAbi.record(shape, words)) do
        {:cont, {:ok, [launch | launches]}}
      else
        {:error, :chain_unavailable} -> {:halt, unavailable(:chain_unavailable)}
        _ -> {:halt, unavailable(:invalid_chain_response)}
      end
    end)
    |> case do
      {:ok, launches} -> {:ok, Enum.reverse(launches)}
      error -> error
    end
  end

  defp launch_record(created, record) do
    with {:ok, launcher} <- Abi.word_address(record.launcher),
         {:ok, new_token} <- Abi.word_address(record.new_token),
         {:ok, stock} <- Abi.word_address(record.currency),
         {:ok, auction} <- Abi.word_address(record.auction),
         true <-
           Address.equal?(launcher, created.launcher) and
             Address.equal?(new_token, created.new_token) and
             Address.equal?(stock, created.stock) and
             Address.equal?(auction, created.auction) and
             record.start_block == created.start_block and
             record.end_block == created.end_block,
         {:ok, lifecycle} <- Lifecycle.fetch(record.lifecycle) do
      {:ok,
       %{
         "launch_id" => Integer.to_string(created.launch_id),
         "launcher" => launcher,
         "new_token" => new_token,
         "stock" => stock,
         "auction" => auction,
         "start_block" => Integer.to_string(record.start_block),
         "end_block" => Integer.to_string(record.end_block),
         "claim_block" => Integer.to_string(record.claim_block),
         "migration_block" => Integer.to_string(record.migration_block),
         "lifecycle" => Atom.to_string(lifecycle)
       }}
    else
      _ -> :error
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:robinhood_unavailable)
    end
  end

  defp owned_draft(draft_id, actor) do
    case Regents.Autolaunch.get_my_stocks_launch_draft_by_id(draft_id, actor: actor) do
      {:ok, %{chain: :robinhood} = draft} -> {:ok, draft}
      {:ok, _} -> unavailable(:launch_draft_not_found)
      {:error, _} -> unavailable(:launch_draft_unavailable)
    end
  end
end

defmodule Regents.Autolaunch.Robinhood.StocksLaunchChainClient do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.Lab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi

  def snapshot(%{stock: stock}) do
    StockVenue.launch_snapshot(%{
      lab: Lab,
      launchpad_key: :stocks_launchpad,
      hook_key: :stocks_hook,
      stock: stock,
      strict?: true
    })
  end

  def verify(signer, %{to: to, data: data}, facts, hash) do
    with {:ok, config} <- Lab.current(),
         opts <- Lab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, outcome} <- Rpc.canonical_outcome(hash, signer, to, data, block, opts) do
      StockVenue.verify_launch(
        %{
          lab: Lab,
          launchpad_key: :stocks_launchpad,
          event_sig: RobinhoodLabAbi.stock_launch_created_signature(),
          shape: fn _ -> RobinhoodLabAbi.shape(:v2) end,
          record: &RobinhoodLabAbi.record/2,
          stock_field: :currency
        },
        outcome,
        signer,
        facts,
        config
      )
    end
  end
end
