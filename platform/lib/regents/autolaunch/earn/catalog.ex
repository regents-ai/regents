defmodule Regents.Autolaunch.Earn.Catalog do
  @moduledoc false
  alias Regents.Autolaunch.Lab
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  @type adapter_kind :: :aave_v3 | :erc4626 | :compound_v3

  @type product :: %{
          required(:id) => String.t(),
          required(:chain_id) => pos_integer(),
          required(:protocol) => String.t(),
          required(:market) => String.t(),
          required(:asset) => String.t(),
          required(:decimals) => pos_integer(),
          required(:pool) => String.t(),
          required(:asset_address) => String.t(),
          optional(:kind) => adapter_kind()
        }

  def enabled?, do: Application.get_env(:regents, :earn, :off) == :on
  def kind(product), do: Map.get(product, :kind, :aave_v3)
  def chain_name(%{chain_id: 4663}), do: "Robinhood Chain"
  def chain_name(%{chain_id: 8453}), do: "Base"

  def chain_name(%{chain_id: id}),
    do: if(RobinhoodLab.test_chain?(id), do: "Robinhood test network", else: "Base")

  def products, do: Application.fetch_env!(:regents, :earn_products)
  def available_products, do: Enum.filter(products(), &match?({:ok, _lab}, lab(&1)))

  def product(id) when is_binary(id) do
    case Enum.find(products(), &(&1.id == id)) do
      nil -> {:error, :unknown_product}
      product -> {:ok, product}
    end
  end

  def product(_id), do: {:error, :unknown_product}

  def lab(%{chain_id: 4663} = product) do
    with true <- enabled?(),
         {:ok, %{chain_id: chain_id} = lab} <- RobinhoodLab.current(),
         true <- chain_id == product.chain_id or RobinhoodLab.test_chain?(chain_id) do
      {:ok, lab}
    else
      _unavailable -> {:error, :earn_unavailable}
    end
  end

  def lab(product) do
    with true <- enabled?(),
         {:ok, %{chain_id: chain_id} = lab} <- Lab.current(),
         true <- chain_id == product.chain_id or Lab.test_chain?(chain_id) do
      {:ok, lab}
    else
      _unavailable -> {:error, :earn_unavailable}
    end
  end

  def rpc_opts(%{chain_id: 4663}, lab), do: RobinhoodLab.rpc_opts(lab)
  def rpc_opts(_product, lab), do: Lab.rpc_opts(lab, "autolaunch earn")

  def risks(%{protocol: protocol, asset: asset} = product) do
    curator_note =
      if kind(product) == :erc4626 and protocol == "Morpho" do
        "This ERC-4626 vault allocates #{asset} across isolated Morpho markets selected by its curator; rate and available liquidity reflect underlying market utilization."
      else
        "The rate changes. It moves with how much #{asset} is borrowed, and it can fall."
      end

    [
      curator_note,
      "A withdrawal depends on how much #{asset} is available at that moment. When most of it is lent out, you may have to wait for borrowers to repay.",
      "#{protocol}'s contracts, or the assets borrowers pledge, could fail, and money could be lost.",
      "Autolaunch never holds your funds and charges nothing. Your wallet deals with #{protocol} directly."
    ]
  end
end
