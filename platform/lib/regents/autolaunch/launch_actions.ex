defmodule Regents.Autolaunch.LaunchActions do
  @moduledoc false

  alias RegentChain.{Address, Review}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.{Abi, Client, LaunchAbi, Rpc}

  alias Regents.Autolaunch.{
    Lab,
    LabAbi,
    LabLaunchChainClient,
    LaunchDraft,
    LaunchLinks,
    LaunchOperation,
    ReadFailure,
    TreasurySecurity
  }

  alias Regents.Autolaunch.Stocks.{Amounts, LaunchOperations}

  @metadata [name: 64, symbol: 16, description: 512, website: 256]
  @frozen_refused_treasuries [
    "0x498581fF718922c3f8e6A244956aF099B2652b2b",
    "0x7C5f5A4bBd8fD63184577525326123B519429bDc",
    "0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5"
  ]
  @floor_price_q96 4_294_967_300
  @decimals 18
  @total_supply 100_000_000_000

  @spec prepare(String.t(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(draft_id, address, opts) do
    with {:ok, %{actor: actor, signer: signer, lease: lease}} <-
           LaunchOperations.signed_in_wallet(address, opts, LaunchOperation),
         {:ok, draft} <- owned_draft(draft_id, actor),
         {:ok, review} <- draft |> review(signer) |> unread_logged(),
         {:ok, operation} <- open(lease, draft, signer, review) do
      {:ok, reviewed(operation)}
    end
  end

  defp unread_logged({:error, %{errors: _} = error} = unread) do
    ReadFailure.log("launch review read", error)
    unread
  end

  defp unread_logged(answer), do: answer

  @spec review(Ash.Resource.record(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(draft, signer) do
    with {:ok, fields} <- launchable(draft),
         {:ok, snapshot} <- snapshot(signer),
         :ok <- reviewable(fields, snapshot),
         {:ok, treasury_report} <- review_treasury(draft),
         do: {:ok, saved_review(draft, fields, signer, snapshot, treasury_report)}
  end

  @spec current(map(), keyword()) :: :current | :changed | :unread
  def current(%{signer: signer, facts: facts}, opts) do
    with %Human{} = actor <- Keyword.get(opts, :actor),
         {:ok, draft} <- owned_draft(facts["draft_id"], actor),
         {:ok, snapshot} <- snapshot(signer) do
      if standing?(snapshot, facts) and treasury_standing?(draft, facts),
        do: :current,
        else: :changed
    else
      _ -> :unread
    end
  end

  defp standing?(snapshot, facts),
    do:
      not snapshot.paused and Address.equal?(snapshot.strategy_factory, snapshot.factory) and
        Address.equal?(snapshot.factory, facts["factory"]) and
        Address.equal?(snapshot.strategy, facts["strategy"]) and
        Address.equal?(snapshot.hook, facts["hook"])

  defp treasury_standing?(draft, facts) do
    case review_treasury(draft) do
      {:ok, report} -> stored(treasury_binding(report)) == facts["treasury_security"]
      {:error, _} -> false
    end
  end

  @spec launches_paused() :: {:ok, boolean()} | {:error, atom()}
  def launches_paused do
    with {:ok, %{paused: paused}} <- LabLaunchChainClient.snapshot(%{signer: nil}),
         do: {:ok, paused}
  end

  defdelegate reviewed(operation), to: LaunchOperations

  @spec terms() :: [String.t()]
  def terms, do: Enum.map(LaunchAbi.terms(), &Atom.to_string/1)

  def schedule(:v2), do: %{opens: 300, length: 86_401, claim: 64, pool: 128}
  def schedule(:v3), do: %{opens: 3_000, length: 864_001, claim: 640, pool: 1_280}
  def schedule, do: schedule(Lab.current!().version)

  @spec opening() :: %{price: String.t(), fdv: Decimal.t()}
  def opening do
    price = Amounts.format_cca_price(@floor_price_q96, @decimals, @decimals)

    %{
      price: price,
      fdv: price |> Decimal.new(max_digits: :infinity) |> Decimal.mult(@total_supply)
    }
  end

  defp saved_review(draft, fields, signer, snapshot, treasury_report) do
    config = Lab.current!()

    data =
      LabAbi.encode(
        Lab.abi!(config, :factory),
        "launch((string,string,string,string,string,address))",
        [
          [
            fields.name,
            fields.symbol,
            fields.description,
            fields.website,
            fields.image,
            fields.treasury
          ]
        ]
      )

    %{
      "chain" => Client.chain(config),
      "signer" => signer,
      "step" => Review.step("launch", snapshot.factory, data),
      "facts" => %{
        "draft_id" => draft.id,
        "name" => fields.name,
        "symbol" => fields.symbol,
        "description" => fields.description,
        "website" => fields.website,
        "telegram" => fields.telegram,
        "discord" => fields.discord,
        "links" => fields.links,
        "image" => fields.image,
        "treasury" => fields.treasury,
        "treasury_path" => Atom.to_string(draft.treasury_path),
        "agent_set_fields" => Enum.map(draft.agent_set_fields, &Atom.to_string/1),
        "treasury_security" => treasury_binding(treasury_report),
        "required_regent_raised" =>
          Rpc.format_units(snapshot.terms.required_regent_raised + 1, @decimals),
        "regent" => snapshot.regent,
        "factory" => snapshot.factory,
        "strategy" => snapshot.strategy,
        "hook" => snapshot.hook,
        "block_number" => snapshot.block.number,
        "block_hash" => snapshot.block.hash,
        "terms" => Map.new(snapshot.terms, fn {id, v} -> {to_string(id), to_string(v)} end),
        "risk" => risk_copy()
      }
    }
    |> stored()
  end

  defp stored(value), do: value |> Jason.encode!() |> Jason.decode!()

  defp risk_copy do
    if Lab.test_chain?(),
      do:
        "Your wallet creates this launch on a Base fork with test assets and no mainnet value. There is no launch fee.",
      else:
        "Your wallet creates this launch on Base. There is no launch fee, so no REGENT moves. A launch cannot be undone."
  end

  defp owned_draft(draft_id, actor) do
    case Regents.Autolaunch.get_my_launch_draft(draft_id, actor: actor) do
      {:ok, nil} -> unavailable(:launch_draft_not_found)
      {:ok, draft} -> {:ok, draft}
      {:error, _} -> unavailable(:launch_draft_unavailable)
    end
  end

  defp launchable(draft) do
    fields = %{
      name: draft.name,
      symbol: draft.symbol,
      description: draft.description,
      website: LaunchDraft.onchain_website(draft)
    }

    with :ok <- metadata(draft, fields),
         :ok <-
           if(LaunchDraft.treasury_confirmation_needed?(draft),
             do: unavailable(:agent_treasury_unconfirmed),
             else: :ok
           ),
         true <- LaunchDraft.treasury_complete?(draft),
         {:ok, treasury} <- Address.normalize(draft.treasury) do
      {:ok,
       Map.merge(fields, %{
         telegram: draft.telegram,
         discord: draft.discord,
         links: LaunchLinks.others(draft),
         image: draft.image,
         treasury: treasury
       })}
    else
      invalid when invalid in [false, :error] -> unavailable(:launch_treasury_invalid)
      error -> error
    end
  end

  defp metadata(draft, fields) do
    if LaunchDraft.token_details_complete?(draft) and
         Enum.all?(@metadata, &within?(Map.fetch!(fields, elem(&1, 0)), elem(&1, 1))),
       do: :ok,
       else: unavailable(:launch_metadata_incomplete)
  end

  defp within?(v, limit),
    do: is_binary(v) and v != "" and String.valid?(v) and byte_size(v) <= limit

  defp snapshot(signer) do
    case LabLaunchChainClient.snapshot(%{signer: signer}) do
      {:ok, snap} -> complete(snap)
      error -> LaunchOperations.chain(error, LaunchOperation)
    end
  end

  defp complete(snapshot) do
    with %{
           factory: factory,
           strategy: strategy,
           strategy_factory: bound,
           hook: hook,
           lp_locker: lp_locker,
           paused: paused,
           terms: terms,
           block: %{number: number, hash: _}
         } <- snapshot,
         true <-
           is_boolean(paused) and is_integer(number) and
             Enum.all?(
               [factory, strategy, bound, hook, lp_locker],
               &match?({:ok, _}, Address.normalize(&1))
             ) and Enum.sort(Map.keys(terms)) == Enum.sort(LaunchAbi.terms()) and
             Enum.all?(Map.values(terms), &is_integer/1) do
      {:ok, snapshot}
    else
      _ -> unavailable(:launch_snapshot_incomplete)
    end
  end

  defp reviewable(fields, snapshot) do
    cond do
      not match?(%{regent: r} when is_binary(r), snapshot) or
          not Address.equal?(snapshot.regent, Abi.regent_address()) ->
        unavailable(:regent_address_mismatch)

      snapshot.paused ->
        unavailable(:launches_paused)

      Enum.any?(
        [
          snapshot.factory,
          snapshot.strategy,
          snapshot.hook,
          snapshot.lp_locker | @frozen_refused_treasuries
        ],
        &Address.equal?(fields.treasury, &1)
      ) ->
        unavailable(:launch_treasury_refused)

      not Address.equal?(snapshot.strategy_factory, snapshot.factory) ->
        unavailable(:strategy_not_bound)

      true ->
        :ok
    end
  end

  defp open(lease, draft, signer, review) do
    LaunchOperations.transact(
      lease,
      fn account ->
        with :ok <- LaunchOperations.signer_matches(account, signer, LaunchOperation) do
          LaunchOperation.prepare(
            %{
              action_id: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower),
              human_account_id: account.id,
              launch_draft_id: draft.id,
              review: review,
              signer: signer,
              step: :launch
            },
            actor: %System{}
          )
        end
      end,
      LaunchOperation
    )
  end

  defp review_treasury(draft) do
    if Lab.test_chain?() do
      {:ok,
       %{
         "mode" => "local_lab",
         "address" => draft.treasury,
         "path" => Atom.to_string(draft.treasury_path)
       }}
    else
      production_treasury(draft)
    end
  end

  defp production_treasury(draft) do
    req = if draft.treasury_path == :safe, do: :verified, else: :observed

    case Regents.Autolaunch.current_treasury_security(draft.treasury, actor: nil) do
      {:ok, nil} ->
        unavailable(:treasury_report_missing)

      :error ->
        unavailable(:launch_treasury_invalid)

      {:ok, report} ->
        with {:ok, report} <- TreasurySecurity.revalidate_bound(report, req),
             true <- Address.equal?(draft.treasury, report.address),
             true <- custody_matches?(draft.treasury_path, report.classification) do
          {:ok, report}
        else
          false -> unavailable(:treasury_security_changed)
          error -> error
        end

      {:error, error} ->
        {:error, error}
    end
  end

  defp custody_matches?(:safe, :supported_safe), do: true
  defp custody_matches?(:eoa, :eoa), do: true

  defp custody_matches?(:contract, c)
       when c in [:delegated_eoa, :unknown_contract, :safe_1_of_1, :split, :unsupported],
       do: true

  defp custody_matches?(_, _), do: false

  defp treasury_binding(%{"mode" => "local_lab"} = binding), do: binding

  defp treasury_binding(report) do
    %{
      "report_id" => report.id,
      "address" => report.address,
      "configuration_fingerprint" => report.configuration_fingerprint,
      "source_block_hash" => report.source_block_hash,
      "source_block_number" => report.source_block_number,
      "classification" => Atom.to_string(report.classification),
      "verification_state" => Atom.to_string(report.verification_state),
      "evidence" => %{
        "usdc" => report.usdc_evidence,
        "regent" => report.regent_evidence,
        "outbound" => report.outbound_evidence
      }
    }
  end

  defp unavailable(reason), do: LaunchOperations.unavailable(reason, LaunchOperation)
end
