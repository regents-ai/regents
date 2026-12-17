defmodule Regents.Autolaunch.AgentAction do
  @moduledoc false
  alias Ash.Error.Invalid.Unavailable
  alias Regents.Autolaunch.{Auction, ReadFailure}
  alias Regents.Autolaunch.CoveredCalls.Signer

  @base_codes [:authentication_required, :wallet_required, :wrong_signer, :chain_unavailable]
  @treasury_changed ~w(
    treasury_security_changed treasury_source_reorged treasury_safe_evidence_mismatch
    treasury_evidence_invalid treasury_evidence_hash_invalid treasury_transfer_evidence_invalid
    treasury_execution_evidence_invalid treasury_execution_input_invalid treasury_module_pagination_cycle
  )a

  @treasury_aliases Map.new(@treasury_changed, &{&1, :treasury_security_changed})
                    |> Map.merge(%{
                      treasury_not_verified: :treasury_report_missing,
                      treasury_observation_incomplete: :chain_unavailable,
                      treasury_module_pagination_incomplete: :chain_unavailable
                    })

  def enabled?(env_key), do: Application.get_env(:regents, env_key, :off) == :on

  def map_code(reason, passthrough, aliases, fallback, opts \\ []) do
    groups =
      for {ks, target} <- Keyword.get(opts, :groups, []), k <- ks, into: %{}, do: {k, target}

    chain = Map.new(Keyword.get(opts, :chain, []), &{&1, :chain_unavailable})
    base = if opts[:treasury?], do: Map.merge(@treasury_aliases, chain), else: chain
    all = base |> Map.merge(groups) |> Map.merge(aliases)

    cond do
      is_map_key(all, reason) -> Map.fetch!(all, reason)
      reason in @base_codes or reason in passthrough -> reason
      true -> fallback
    end
  end

  def with_signer(actor, signer_arg, fun) do
    with {:ok, account} <- Signer.verified(actor),
         {:ok, signer} <- Signer.wallet(account, signer_arg),
         do: fun.(account, signer)
  end

  def listed_auction(id) do
    case Regents.Autolaunch.get_listed_auction(id, actor: nil) do
      {:ok, %Auction{} = auction} -> {:ok, auction}
      {:ok, nil} -> {:error, :auction_not_listed}
      {:error, error} -> {:error, error}
    end
  end

  def refuse({:ok, _} = ok, _, _, _, _), do: ok
  def refuse({:error, %{__struct__: mod}} = r, _, mod, _, _), do: r
  def refuse({:error, %Unavailable{reason: r}}, c, m, f, l), do: refuse({:error, r}, c, m, f, l)

  def refuse({:error, %Ash.Error.Invalid{errors: [%Unavailable{reason: r}]}}, c, m, f, l),
    do: refuse({:error, r}, c, m, f, l)

  def refuse({:error, reason}, code_fn, ref_mod, fallback, label) do
    code = code_fn.(reason)
    if code == fallback, do: ReadFailure.log(label, reason)
    {:error, ref_mod.exception(reason: code)}
  end

  def unpaired?(%Ash.Error.Forbidden.Policy{facts: facts}),
    do: Enum.any?(facts, &match?({{RegentAgents.Checks.Paired, _}, false}, &1))

  def unpaired?(_), do: false

  def auction_answer(kind, signer, id, addr, r, extra \\ %{}),
    do:
      Map.merge(
        %{
          kind: kind,
          signer: signer,
          auction: %{id: id, address: addr},
          chain: r.chain,
          block: r.block,
          steps: r.steps,
          facts: r.facts
        },
        extra
      )

  def token_answer(signer, id, addr, r, extra),
    do:
      Map.merge(
        %{signer: signer, token: %{id: id, address: addr}, chain: r.chain, steps: r.steps},
        extra
      )

  def base_mainnet?(8453),
    do: if(Regents.Autolaunch.Lab.chain_id() == 8453, do: :ok, else: {:error, :unsupported_chain})

  def base_mainnet?(_), do: {:error, :unsupported_chain}
end
