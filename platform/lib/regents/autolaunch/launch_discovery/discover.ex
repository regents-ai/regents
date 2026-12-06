defmodule Regents.Autolaunch.LaunchDiscovery.Discover do
  @moduledoc false
  @behaviour Regents.Chain.Refresh
  require Logger
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Rpc}
  alias Regents.Autolaunch.{LabAbi, LaunchActions}
  alias Regents.Autolaunch.LaunchDiscovery.Count
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions

  @launchpads [:base_revstake, :base_memestock]

  @impl true
  def refresh(cid) do
    if not Regents.Autolaunch.Prelaunch.read_only?() and
         Enum.any?(launchpads(), &(&1.chain_id == cid)),
       do: AshOban.schedule(Regents.Autolaunch.LaunchDiscovery, :discover)

    :ok
  end

  def run(_, _) do
    case Enum.flat_map(launchpads(), &discover/1) do
      [] -> :ok
      unrecorded -> {:error, {:launches_not_recorded, unrecorded}}
    end
  end

  def launchpads, do: Enum.filter(Launchpads.configured(), &(&1.launchpad in @launchpads))

  def standing(pad) do
    with {:ok, blk} <- Rpc.latest_block(pad.opts),
         {:ok, made} <- Launchpads.last_launch_id(pad, blk),
         {:ok, recs} <-
           Regents.Autolaunch.recorded_launch_discoveries(pad.chain_id, pad.contract,
             actor: %System{}
           ) do
      seen = MapSet.new(recs, & &1.launch_id)
      missing = Enum.reject(1..made//1, &MapSet.member?(seen, &1))
      {:ok, %{block: blk, made: made, recorded: made - length(missing), missing: missing}}
    end
  end

  defp discover(pad) do
    case standing(pad) do
      {:ok, %{block: blk, missing: missing}} ->
        unrec =
          for id <- missing, {:error, r} <- [record(pad, id, blk)], do: unrecorded(pad, id, r)

        if length(unrec) < length(missing), do: Count.read_again()

        if unrec == [],
          do:
            :telemetry.execute([:regents, :indexer, :lag], %{blocks: 0}, %{
              indexer: :launch_discovery,
              chain_id: pad.chain_id
            })

        unrec

      {:error, r} ->
        [unrecorded(pad, :launchpad, r)]
    end
  end

  defp unrecorded(pad, which, r) do
    label = if which == :launchpad, do: "launchpad", else: "launch #{which}"

    Logger.warning(
      "Launch discovery: #{pad.launchpad} #{label} on chain #{pad.chain_id} not recorded: #{inspect(r)}"
    )

    {pad.launchpad, pad.chain_id, which}
  end

  defp record(pad, id, blk) do
    with {:ok, l} <- created(pad, id, blk),
         {:ok, hash} <- creation_tx(pad, id, l.created_block) do
      Regents.Autolaunch.record_launch_discovery(
        %{
          launchpad: pad.launchpad,
          chain_id: pad.chain_id,
          contract: pad.contract,
          launch_id: id,
          launcher: l.launcher,
          auction: l.auction,
          transaction_hash: hash
        },
        actor: %System{}
      )
    end
  end

  defp created(%{launchpad: :base_revstake} = pad, id, blk) do
    with {:ok, [l_w, _, a_w | _]} <-
           Launchpads.words(pad, :contract, "launches(uint256)", [id], 5, blk),
         {:ok, launcher} <- addr(l_w),
         {:ok, auction} <- addr(a_w),
         {:ok, dist} <-
           Launchpads.words(
             pad,
             :strategy,
             "distribution(address)",
             [auction],
             LabAbi.distribution_words(),
             blk
           ),
         {:ok, [delay]} <- Launchpads.words(pad, :strategy, "START_DELAY_BLOCKS()", [], 1, blk) do
      {:ok,
       %{
         launcher: launcher,
         auction: auction,
         created_block: LabAbi.distribution(dist).start_block - delay
       }}
    end
  end

  defp created(%{launchpad: :base_memestock} = pad, id, blk) do
    with {:ok, [l_w, _, _, a_w, _, sb | _]} <-
           Launchpads.words(
             pad,
             :contract,
             "launches(uint256)",
             [id],
             pad.shape.record_words,
             blk
           ),
         {:ok, launcher} <- addr(l_w),
         {:ok, auction} <- addr(a_w) do
      {:ok,
       %{
         launcher: launcher,
         auction: auction,
         created_block: sb - StocksLaunchActions.schedule(:base, pad.shape.version).opens
       }}
    end
  end

  defp creation_tx(pad, id, blk) do
    topic0 =
      if pad.launchpad == :base_revstake,
        do: LaunchActions.launch_created_topic(),
        else: Abi.topic0(StocksLabAbi.launch_created_signature())

    q = "0x" <> String.downcase(Integer.to_string(blk, 16))

    f = %{
      address: pad.contract,
      fromBlock: q,
      toBlock: q,
      topics: [topic0, "0x" <> DefiCodec.hex_pad(id, 64)]
    }

    case Rpc.request("eth_getLogs", [f], pad.opts) do
      {:ok, [%{"transactionHash" => h}]} when is_binary(h) -> {:ok, String.downcase(h)}
      {:ok, _} -> {:error, {:launch_log_not_found, id}}
      {:error, r} -> {:error, r}
    end
  end

  defp addr(w), do: with(:error <- Abi.word_address(w), do: {:error, :invalid_chain_response})
end

defmodule Regents.Autolaunch.LaunchDiscovery.Resolve do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{LabAbi, LaunchLinks, LaunchReviews, StoredImage, Ticker}
  alias Regents.Autolaunch.Stocks.{Assets, LaunchActions}

  @kinds %{base_revstake: :launch, base_memestock: :stocks_launch}
  @actor %System{}
  @transient [:chain_unavailable, :invalid_chain_response]
  @hidden ~r/(?!\n)[\p{Cc}\p{Cf}\p{Default_Ignorable_Code_Point}\x{2800}]/u
  @breaks ~r/\r\n?|[\p{Zl}\p{Zp}]/u

  @impl true
  def change(cs, _, _), do: Ash.Changeset.before_action(cs, &resolve/1)

  defp resolve(%{data: d} = cs),
    do:
      @kinds |> Map.fetch!(d.launchpad) |> LaunchReviews.recover(d) |> from_chain(d) |> record(cs)

  defp from_chain({:unlisted, :no_matching_review}, %{launchpad: :base_memestock} = d),
    do: list_from_chain(d)

  defp from_chain(ans, _), do: ans

  defp record({:listed, aid, _}, cs),
    do:
      Ash.Changeset.force_change_attributes(cs,
        state: :listed,
        creator_human_account_id: aid,
        reason: nil
      )

  defp record({:unlisted, r}, cs),
    do: Ash.Changeset.force_change_attributes(cs, state: :unlisted, reason: reason_text(r))

  defp record({:pending, r}, cs),
    do: Ash.Changeset.force_change_attributes(cs, state: :pending, reason: reason_text(r))

  defp reason_text(r) when is_atom(r), do: Atom.to_string(r)
  defp reason_text(r), do: r |> inspect() |> String.slice(0, 120)

  defp list_from_chain(%{chain_id: cid, contract: c, launch_id: id}) do
    case Enum.find(
           Launchpads.configured(),
           &(&1.launchpad == :base_memestock and &1.chain_id == cid and &1.contract == c)
         ) do
      nil -> {:unlisted, :launchpad_retired}
      pad -> list_pad(pad, id)
    end
  end

  defp list_pad(pad, id) do
    with {:ok, blk} <- Rpc.latest_block(pad.opts),
         {:ok, l} <- read_chain(pad, id, blk),
         {:ok, stk} <- Assets.fetch(Assets.stock_chain_id(pad), l.stock),
         {:ok, r} <- build_row(pad, l, stk) do
      case Regents.Autolaunch.record_launch_auction(r, actor: @actor) do
        {:ok, a} -> {:listed, nil, %{"auction" => a.auction_address}}
        {:error, %Ash.Error.Invalid{}} -> {:unlisted, :invalid_metadata}
        {:error, r} -> {:pending, r}
      end
    else
      {:error, :invalid_metadata} -> {:unlisted, :invalid_metadata}
      {:error, r} -> {:pending, r}
    end
  end

  defp read_chain(pad, id, blk) do
    with {:ok, w} <-
           Rpc.call_words(
             pad.contract,
             LabAbi.encode(pad.abi, "launches(uint256)", [id]),
             blk,
             pad.shape.record_words,
             pad.opts
           ),
         rec = pad.records.record(pad.shape, w),
         {:ok, launcher} <- addr(rec.launcher),
         {:ok, token} <- addr(rec.new_token),
         {:ok, stock} <- addr(rec.stock),
         {:ok, auction} <- addr(rec.auction),
         {:ok, name} <- Rpc.call_bytes(token, LabAbi.selector("name()"), blk, pad.opts),
         {:ok, sym} <- Rpc.call_bytes(token, LabAbi.selector("symbol()"), blk, pad.opts),
         {:ok, meta} <- metadata(pad, token, blk) do
      {:ok,
       %{
         launcher: launcher,
         token: token,
         stock: stock,
         auction: auction,
         name: name,
         symbol: sym,
         metadata: meta
       }}
    end
  end

  defp metadata(pad, tok, blk) do
    with {:ok, "data:application/json;base64," <> enc} <-
           Rpc.call_string(tok, LabAbi.selector("tokenURI()"), blk, pad.opts),
         {:ok, json} <- Base.decode64(enc),
         {:ok, %{} = meta} <- json |> String.replace_invalid("") |> Jason.decode() do
      {:ok, meta}
    else
      {:error, r} when r in @transient -> {:error, r}
      _ -> {:error, :invalid_metadata}
    end
  end

  defp build_row(pad, l, stk) do
    {sym, title} = {clean_line(l.symbol), clean_line(l.name)}

    if title && Ticker.complete?(sym) do
      {:ok,
       %{
         kind: :stocks,
         origin: :chain,
         contracts_version: pad.shape.version,
         featured: false,
         current_clearing_price: "0",
         chain_id: pad.chain_id,
         auction_address: l.auction,
         token_address: l.token,
         creator_human_account_id: nil,
         creator_address: l.launcher,
         title: title,
         summary: clean_text(l.metadata["description"]),
         token_symbol: sym,
         website: clean_website(l.metadata["website"]),
         image: clean_image(l.metadata["image"]),
         quote_token_address: stk.address,
         quote_token_symbol: stk.symbol,
         quote_token_decimals: stk.decimals,
         required_currency_raised: "#{LaunchActions.required_stock_raised()}",
         state: :created,
         treasury_address: pad.contract
       }}
    else
      {:error, :invalid_metadata}
    end
  end

  defp clean_text(v) when is_binary(v) do
    case v
         |> String.replace_invalid("")
         |> String.replace(@breaks, "\n")
         |> String.replace(@hidden, "")
         |> String.trim() do
      "" -> nil
      t -> t
    end
  end

  defp clean_text(_), do: nil

  defp clean_line(v),
    do: with(t when is_binary(t) <- clean_text(v), do: String.replace(t, ~r/\s+/u, " "))

  defp clean_website(v) do
    with l when is_binary(l) <- clean_text(v),
         true <- LaunchLinks.web_link?(l) and not (l =~ ~r/[\s\p{Z}]/u),
         do: l,
         else: (_ -> nil)
  end

  defp clean_image(v) when is_binary(v) do
    with true <- String.starts_with?(v, Regents.Autolaunch.site_url() <> "/"),
         {:ok, _} <- StoredImage.key(v),
         {:ok, _} <- StoredImage.bytes(v),
         do: v,
         else: (_ -> nil)
  end

  defp clean_image(_), do: nil
  defp addr(w), do: with(:error <- Abi.word_address(w), do: {:error, :invalid_chain_response})
end

defmodule Regents.Autolaunch.LaunchDiscovery.Count do
  @moduledoc false
  use GenServer
  alias Regents.Autolaunch.LaunchDiscovery.Discover
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.{ProductActivity, SharedReading}

  @every_ms 300_000
  @retry_ms 60_000
  @late_s 420
  @topic "launch_count"

  def keys, do: Enum.map(Discover.launchpads(), &key(&1.launchpad))
  def catching_up?, do: Enum.any?(keys(), &behind?/1)

  defp behind?(k) do
    case SharedReading.fetch(k) do
      {:ok, %{degraded?: true}} -> true
      {:ok, %{reading: %{made: m, recorded: r}}} -> m > r
      :error -> false
    end
  end

  def children do
    if !Regents.Autolaunch.Prelaunch.read_only?() and Discover.launchpads() != [] and
         Application.get_env(:regents, :autolaunch_serving, false),
       do: [__MODULE__],
       else: []
  end

  def read_again, do: Phoenix.PubSub.broadcast(Regents.PubSub, @topic, :read_again)
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)

  @impl true
  def init(nil) do
    SharedReading.register_producer(:launch_count, self(), :async)
    :ok = ProductActivity.subscribe()
    :ok = Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    {:ok, %{read_at: nil, timer: nil, active?: false}}
  end

  @impl true
  def handle_cast(:wake, %{active?: true} = c), do: {:noreply, c}

  def handle_cast(:wake, c) do
    ProductActivity.touch(:autolaunch)
    SharedReading.mark_loaded(:launch_count, true)
    {:noreply, read(%{c | active?: true})}
  end

  @impl true
  def handle_info({:product_idle, :autolaunch}, %{active?: true} = c), do: {:noreply, sleep(c)}
  def handle_info({:product_idle, _}, c), do: {:noreply, c}
  def handle_info({:product_active, _}, c), do: {:noreply, c}

  def handle_info(:read, %{active?: true} = c),
    do: {:noreply, if(ProductActivity.active?(:autolaunch), do: read(c), else: sleep(c))}

  def handle_info(:read, c), do: {:noreply, c}
  def handle_info(:read_again, %{active?: false} = c), do: {:noreply, c}
  def handle_info(:read_again, %{read_at: nil} = c), do: {:noreply, read(c)}

  def handle_info(:read_again, c) do
    wait = max(c.read_at + ChainRefresh.gap_s() * 1_000 - now(), 0)

    case c.timer && Process.read_timer(c.timer) do
      left when is_integer(left) and left > wait ->
        Process.cancel_timer(c.timer)
        {:noreply, %{c | timer: Process.send_after(self(), :read, wait)}}

      left when is_integer(left) ->
        {:noreply, c}

      _ ->
        {:noreply, %{c | timer: Process.send_after(self(), :read, wait)}}
    end
  end

  defp sleep(%{timer: t} = c) do
    if t, do: Process.cancel_timer(t)
    SharedReading.mark_loaded(:launch_count, false)
    SharedReading.clear_kind(:launch_count)
    %{c | active?: false, read_at: nil, timer: nil}
  end

  defp read(c) do
    read_at = now()

    next =
      if Enum.all?(Enum.map(Discover.launchpads(), &read_one/1)), do: @every_ms, else: @retry_ms

    %{c | read_at: read_at, timer: Process.send_after(self(), :read, next)}
  end

  defp read_one(pad) do
    k = key(pad.launchpad)

    with {:ok, st} <- Discover.standing(pad),
         :ok <- SharedReading.put(k, Map.take(st, [:made, :recorded])) do
      true
    else
      {:error, _} ->
        if late?(k), do: SharedReading.degraded(k)
        false
    end
  end

  defp late?(k) do
    case SharedReading.fetch(k) do
      {:ok, %{at: %DateTime{} = at}} -> DateTime.diff(DateTime.utc_now(), at) > @late_s
      _ -> true
    end
  end

  defp key(lp), do: {:launch_count, Atom.to_string(lp)}
  defp now, do: System.monotonic_time(:millisecond)
end
