defmodule Regents.Autolaunch.Chain.SubjectAbi do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.Abi

  @splitter_abi_path Application.app_dir(:regents, "priv/autolaunch/abi/subject-splitter-v1.json")
  @receiver_abi_path Application.app_dir(:regents, "priv/autolaunch/abi/payment-receiver-v1.json")
  @external_resource @splitter_abi_path
  @external_resource @receiver_abi_path

  @decimals %{subject: 18, regent: 18, usdc: 6}

  @receiver_actions %{
    pay: {"pay(address,uint256,bytes32)", "0x5e5571ac"},
    sweep: {"sweep(address)", "0x01681a62"}
  }
  @splitter_reads %{
    subject: {"subject()", "0x0a59a98c"},
    usdc: {"usdc()", "0x3e413bee"},
    regent: {"regent()", "0x35cd696e"},
    treasury: {"treasury()", "0x61d027b3"},
    total_staked: {"totalStaked()", "0x817b1cd2"}
  }
  @receiver_reads %{
    splitter: {"splitter()", "0x3cd8045e"},
    beneficiary: {"beneficiary()", "0x38af3eed"},
    referral_bps: {"referralBps()", "0x1fbb6ff0"},
    note_editor: {"noteEditor()", "0xb73598e7"},
    subject: {"subject()", "0x0a59a98c"},
    usdc: {"usdc()", "0x3e413bee"},
    regent: {"regent()", "0x35cd696e"},
    treasury: {"treasury()", "0x61d027b3"},
    receiver_note: {"receiverNote()", "0xe5738587"}
  }
  @receiver_events %{
    payment_routed:
      {"PaymentRouted(bytes32,bytes32,address,uint256,uint256,uint256)",
       "0x5f0ce8735b079c7c808fbe22a1dfe2481245f57da458da9cba18c7fd52f612e8"}
  }
  @entries @receiver_actions
           |> Map.merge(@receiver_events)
           |> Map.merge(@splitter_reads)
           |> Map.merge(@receiver_reads)

  @after_compile __MODULE__
  @doc false
  # sobelow_skip ["Traversal.FileModule"]
  def __after_compile__(_env, _bytecode) do
    splitter = @splitter_abi_path |> File.read!() |> Jason.decode!()
    receiver = @receiver_abi_path |> File.read!() |> Jason.decode!()

    for {_, {sig, _}} <- @splitter_reads, do: Abi.declared!(splitter, "function", sig)

    for {_, {sig, _}} <- Map.merge(@receiver_actions, @receiver_reads),
        do: Abi.declared!(receiver, "function", sig)

    for {_, {sig, _}} <- @receiver_events, do: Abi.declared!(receiver, "event", sig)
  end

  def decimals(asset), do: Map.fetch!(@decimals, asset)
  def signature(id), do: @entries |> Map.fetch!(id) |> elem(0)
  def selector(id), do: @entries |> Map.fetch!(id) |> elem(1)

  def encode_pay(token, amount, payment_reference),
    do: Call.encode(signature(:pay), [token, amount, payment_reference])

  def encode_sweep(token), do: Call.encode(signature(:sweep), [token])

  def encode_read(id, addresses),
    do: selector(id) <> Enum.map_join(addresses, &Abi.address_word/1)

  def payment_routed(logs, receiver, payment_reference, token) do
    with {:ok, {[ref_word, note_word, token_word], [gross, 0, gross]}} when gross > 0 <-
           Abi.one_event(logs, selector(:payment_routed), receiver, 3, 3),
         {:ok, ^token} <- Abi.word_address(token_word),
         true <- word_hex(ref_word) == String.downcase(payment_reference) do
      {:ok, %{gross: gross, note: word_hex(note_word)}}
    else
      _contradiction -> :error
    end
  end

  defp word_hex(value),
    do:
      "0x" <> (value |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0"))
end
