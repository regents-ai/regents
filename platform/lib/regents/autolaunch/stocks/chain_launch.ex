defmodule Regents.Autolaunch.Stocks.ChainLaunch do
  @moduledoc false

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{LabAbi, LaunchLinks, StoredImage, Ticker}
  alias Regents.Autolaunch.Stocks.{Assets, LaunchActions}

  @actor %System{}
  @transient [:chain_unavailable, :invalid_chain_response]
  @hidden ~r/(?!\n)[\p{Cc}\p{Cf}\p{Default_Ignorable_Code_Point}\x{2800}]/u
  @breaks ~r/\r\n?|[\p{Zl}\p{Zp}]/u

  def list(%{chain_id: cid, contract: contract, launch_id: id}) do
    case Enum.find(
           Launchpads.configured(),
           &(&1.launchpad == :base_memestock and &1.chain_id == cid and &1.contract == contract)
         ) do
      nil -> {:unlisted, :launchpad_retired}
      pad -> list_pad(pad, id)
    end
  end

  def text(v) when is_binary(v) do
    case v
         |> String.replace_invalid("")
         |> String.replace(@breaks, "\n")
         |> String.replace(@hidden, "")
         |> String.trim() do
      "" -> nil
      t -> t
    end
  end

  def text(_), do: nil

  def line(v), do: with(t when is_binary(t) <- text(v), do: String.replace(t, ~r/\s+/u, " "))

  def website(v) do
    with link when is_binary(link) <- text(v),
         true <- LaunchLinks.web_link?(link) and not (link =~ ~r/[\s\p{Z}]/u),
         do: link,
         else: (_ -> nil)
  end

  def image(v) when is_binary(v) do
    with true <- String.starts_with?(v, Regents.Autolaunch.site_url() <> "/"),
         {:ok, _} <- StoredImage.key(v),
         {:ok, _} <- StoredImage.bytes(v),
         do: v,
         else: (_ -> nil)
  end

  def image(_), do: nil

  defp list_pad(pad, id) do
    with {:ok, block} <- Rpc.latest_block(pad.opts),
         {:ok, l} <- read(pad, id, block),
         {:ok, stock} <- Assets.fetch(Assets.stock_chain_id(pad), l.stock),
         {:ok, r} <- row(pad, l, stock) do
      case Regents.Autolaunch.record_launch_auction(r, actor: @actor) do
        {:ok, a} -> {:listed, nil, %{"auction" => a.auction_address}}
        {:error, %Ash.Error.Invalid{}} -> {:unlisted, :invalid_metadata}
        {:error, reason} -> {:pending, reason}
      end
    else
      {:error, :invalid_metadata} -> {:unlisted, :invalid_metadata}
      {:error, reason} -> {:pending, reason}
    end
  end

  defp read(pad, id, block) do
    with {:ok, w} <-
           Rpc.call_words(
             pad.contract,
             LabAbi.encode(pad.abi, "launches(uint256)", [id]),
             block,
             pad.shape.record_words,
             pad.opts
           ),
         rec = pad.records.record(pad.shape, w),
         {:ok, launcher} <- addr(rec.launcher),
         {:ok, token} <- addr(rec.new_token),
         {:ok, stock} <- addr(rec.stock),
         {:ok, auction} <- addr(rec.auction),
         {:ok, name} <- Rpc.call_bytes(token, LabAbi.selector("name()"), block, pad.opts),
         {:ok, sym} <- Rpc.call_bytes(token, LabAbi.selector("symbol()"), block, pad.opts),
         {:ok, meta} <- metadata(pad, token, block) do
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

  defp metadata(pad, tok, block) do
    with {:ok, "data:application/json;base64," <> enc} <-
           Rpc.call_string(tok, LabAbi.selector("tokenURI()"), block, pad.opts),
         {:ok, json} <- Base.decode64(enc),
         {:ok, %{} = meta} <- json |> String.replace_invalid("") |> Jason.decode() do
      {:ok, meta}
    else
      {:error, r} when r in @transient -> {:error, r}
      _ -> {:error, :invalid_metadata}
    end
  end

  defp row(pad, l, stock) do
    sym = line(l.symbol)
    title = line(l.name)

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
         summary: text(l.metadata["description"]),
         token_symbol: sym,
         website: website(l.metadata["website"]),
         image: image(l.metadata["image"]),
         quote_token_address: stock.address,
         quote_token_symbol: stock.symbol,
         quote_token_decimals: stock.decimals,
         required_currency_raised: Integer.to_string(LaunchActions.required_stock_raised()),
         state: :created,
         treasury_address: pad.contract
       }}
    else
      {:error, :invalid_metadata}
    end
  end

  defp addr(w), do: with(:error <- Abi.word_address(w), do: {:error, :invalid_chain_response})
end
