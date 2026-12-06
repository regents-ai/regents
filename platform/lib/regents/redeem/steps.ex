defmodule Regents.Redeem.Steps do
  @moduledoc """
  The wallet steps behind the Redeem page's buttons, built on the server with
  `regent_chain` and pushed to the page before anyone presses.

  Approving exactly 80 USDC and claiming unlocked REGENT are always steps.
  Approving the NFT collection is a step once an Animata collection is chosen,
  and redeeming once a token ID from 1 to 999 is chosen too. The last reading
  from Base never takes a step away: Base decides whether each one goes through.
  """

  alias RegentChain.Review
  alias Regents.Chain.Abi
  alias Regents.Redeem.RedemptionAbi

  # Every selector RedemptionAbi encodes and every prepared step built here is
  # verified against the pinned manifest and deployed redeemer ABI at compile
  # time, matching Regents.Stake.Steps.
  @manifest_path Path.expand("../../../contracts/base-mainnet.json", __DIR__)
  @abi_path Path.expand("../../../contracts/abi/animata-redeemer.json", __DIR__)
  @external_resource @manifest_path
  @external_resource @abi_path
  manifest_doc = @manifest_path |> File.read!() |> Jason.decode!()
  @prepared_actions get_in(manifest_doc, ["contracts", "animata_redeemer", "prepared_actions"])
  @redeemer_reads get_in(manifest_doc, ["contracts", "animata_redeemer", "reads"])
  @erc20_specs get_in(manifest_doc, ["standard_interfaces", "erc20"])
  @erc721_specs get_in(manifest_doc, ["standard_interfaces", "erc721"])
  @abi @abi_path |> File.read!() |> Jason.decode!()
  @sample_address "0x0000000000000000000000000000000000000001"
  @erc20_ids ~w(approve balance_of allowance)
  @erc721_ids ~w(owner_of is_approved_for_all set_approval_for_all total_supply)
  @after_compile __MODULE__

  @doc false
  def __after_compile__(_env, _bytecode) do
    verify_prepared_steps!(@prepared_actions)
    verify_redeemer_actions!(@prepared_actions, @abi)
    verify_redeemer_reads!(@redeemer_reads, @abi)

    verify_standard!(
      @erc20_specs,
      @erc20_ids,
      &RedemptionAbi.encode_erc20/2
    )

    verify_standard!(
      @erc721_specs,
      @erc721_ids,
      &RedemptionAbi.encode_erc721/2
    )
  end

  @doc """
  The steps from the selection on screen: the collection id and the token ID as
  typed. None of them names its sender, so any signer sends the same steps.
  """
  def steps(%{collection: collection, token_id: token_id}) do
    case RedemptionAbi.collection(collection) do
      {:ok, address} ->
        [approve_collection(address), approve_usdc()] ++
          redeem(address, token_id(token_id)) ++ [claim()]

      {:error, :invalid_collection} ->
        [approve_usdc(), claim()]
    end
  end

  @doc "The token ID typed in, when it is one the redeemer takes."
  def token_id(input) when is_binary(input) do
    case Integer.parse(input) do
      {id, ""} when id in 1..999//1 -> {:ok, id}
      _other -> :error
    end
  end

  def token_id(_input), do: :error

  defp approve_collection(address),
    do:
      Review.step(
        "approve_nft_collection",
        address,
        RedemptionAbi.encode_erc721("set_approval_for_all", [redeemer(), true])
      )

  defp approve_usdc,
    do:
      Review.step(
        "approve_exact_usdc",
        RedemptionAbi.usdc_address(),
        RedemptionAbi.encode_erc20("approve", [
          redeemer(),
          String.to_integer(RedemptionAbi.price_atomic())
        ])
      )

  defp redeem(address, {:ok, id}),
    do: [Review.step("redeem", redeemer(), RedemptionAbi.encode_action("redeem", [address, id]))]

  defp redeem(_address, :error), do: []

  defp claim,
    do: Review.step("claim", redeemer(), RedemptionAbi.encode_action("claim", []))

  defp redeemer, do: RedemptionAbi.redeemer_address()

  defp verify_prepared_steps!(prepared_actions) do
    by_id = Map.new(prepared_actions, &{&1["id"], &1})

    Enum.each(steps(%{collection: "animata_i", token_id: "1"}), fn %{step: id, data: data} ->
      verify_selector!(data, Map.fetch!(by_id, id))
    end)
  end

  defp verify_redeemer_actions!(prepared_actions, abi) do
    prepared_actions
    |> Enum.filter(&(&1["target"] == "animata_redeemer"))
    |> Enum.each(fn entry ->
      Abi.declared!(abi, "function", entry["signature"])
      calldata = RedemptionAbi.encode_action(entry["id"], sample_args(entry["signature"]))
      verify_selector!(calldata, entry)
    end)
  end

  defp verify_redeemer_reads!(reads, abi) do
    Enum.each(reads, fn entry ->
      Abi.declared!(abi, "function", entry["signature"])
      calldata = RedemptionAbi.encode_read(entry["id"], sample_args(entry["signature"]))
      verify_selector!(calldata, entry)
    end)
  end

  defp verify_standard!(entries, ids, encoder) do
    by_id = Map.new(entries, &{&1["id"], &1})

    Enum.each(ids, fn id ->
      entry = Map.fetch!(by_id, id)
      calldata = encoder.(id, sample_args(entry["signature"]))
      verify_selector!(calldata, entry)
    end)
  end

  defp sample_args(signature) do
    [encoded_types] = Regex.run(~r/\A\w+\((.*)\)\z/, signature, capture: :all_but_first)

    if encoded_types == "" do
      []
    else
      encoded_types
      |> String.split(",")
      |> Enum.map(&sample_arg/1)
    end
  end

  defp sample_arg("address"), do: @sample_address
  defp sample_arg("uint256"), do: 1
  defp sample_arg("bool"), do: true

  defp verify_selector!(calldata, %{
         "id" => id,
         "signature" => signature,
         "selector" => expected
       }) do
    derived = binary_part(Abi.topic0(signature), 0, 10)
    manifest_selector = String.downcase(expected)
    encoded_selector = binary_part(calldata, 0, 10)

    if encoded_selector != manifest_selector or derived != manifest_selector do
      raise "redemption ABI selector mismatch for #{id} (#{signature}): " <>
              "encoded=#{encoded_selector}, manifest=#{manifest_selector}, derived=#{derived}"
    end
  end
end
