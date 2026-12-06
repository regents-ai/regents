defmodule Regents.Autolaunch.Stocks.LabProjection do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Auction
  @actor %System{}

  def project_launch(%{review: review} = operation, result) when is_map(result) do
    %{"chain" => %{"chain_id" => chain_id}, "signer" => signer, "facts" => facts} = review

    %{
      kind: :stocks,
      featured: false,
      current_clearing_price: "0",
      chain_id: chain_id,
      auction_address: result["auction"],
      contracts_version: Regents.Autolaunch.Stocks.Lab.current!().version,
      token_address: result["new_token"],
      origin: :site,
      creator_human_account_id: operation.human_account_id,
      creator_address: String.downcase(signer),
      title: facts["name"],
      summary: facts["description"],
      token_symbol: facts["symbol"],
      website: facts["website"],
      telegram: facts["telegram"],
      discord: facts["discord"],
      links: facts["links"],
      image: facts["image"],
      quote_token_address: facts["stock"],
      quote_token_symbol: facts["stock_symbol"],
      quote_token_decimals: String.to_integer(facts["stock_decimals"]),
      required_currency_raised: facts["required_stock_raised"],
      state: :created,
      treasury_address: facts["launchpad"]
    }
    |> Regents.Autolaunch.record_launch_auction(actor: @actor, return_notifications?: true)
    |> case do
      {:ok, %Auction{__metadata__: %{upsert_skipped: true}}, _notifications} -> {:ok, []}
      {:ok, _auction, notifications} -> {:ok, notifications}
      {:error, error} -> {:error, error}
    end
  end
end
