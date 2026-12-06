defmodule Regents.Techtree.PostMath.Registry do
  @moduledoc """
  Public d/acc Formal Verification & Cryptographic Conformance Proof Registry
  for Techtree (`/techtree/formal` and `/api/v1/techtree/formal-proofs`).

  Committed bundles are verified on load and take precedence by report digest.
  Submitted bundles are verified before admission and kept in PostgreSQL. When
  the repository is offline, submissions are kept in a bounded node-local ETS
  table. Resubmitting after recovery saves the bundle to PostgreSQL.
  """

  require Logger

  alias Regents.Techtree.Catalog.Digest
  alias Regents.Techtree.PostMath
  alias Regents.Techtree.PostMath.{Proof, ProofBundle}

  @table :techtree_formal_proof_registry
  @seed_cache_key :__committed_seeds__
  @max_live_entries 200
  @max_durable_entries 500
  @summary_keys %{
    "axioms_used" => :axioms_used,
    "broken_invariant" => :broken_invariant,
    "claim_classification" => :claim_classification,
    "claim_id" => :claim_id,
    "custom_axioms" => :custom_axioms,
    "distinct_states" => :distinct_states,
    "everystate_version" => :everystate_version,
    "failed_check_ids" => :failed_check_ids,
    "invariants_checked" => :invariants_checked,
    "limitations" => :limitations,
    "max_depth" => :max_depth,
    "model_status" => :model_status,
    "passed_checks" => :passed_checks,
    "planted_bugs_caught" => :planted_bugs_caught,
    "planted_bugs_total" => :planted_bugs_total,
    "prover" => :prover,
    "sorry_count" => :sorry_count,
    "spec_module" => :spec_module,
    "target" => :target,
    "theorem_name" => :theorem_name,
    "total_checks" => :total_checks,
    "traces_conforming" => :traces_conforming,
    "traces_total" => :traces_total,
    "unconditional?" => :unconditional?,
    "verdict" => :verdict
  }

  @seed_dir Application.app_dir(:regents, "priv/techtree/formal_proofs")
  @seed_paths @seed_dir |> Path.join("*.proof.json") |> Path.wildcard() |> Enum.sort()
  for path <- @seed_paths, do: @external_resource(path)
  @committed_seed_bytes Enum.map(@seed_paths, &File.read!/1)

  @type entry :: %{
          report_digest: String.t(),
          request_digest: String.t(),
          schema_version: String.t(),
          report_kind: String.t(),
          signer_algorithm: String.t(),
          signer_key_id: String.t(),
          post_quantum_signed?: boolean(),
          attestation: String.t(),
          source: String.t(),
          registered_at: String.t(),
          summary: map()
        }

  @doc "Folder containing committed verified `*.proof.json` seed bundles."
  @spec folder() :: Path.t()
  def folder, do: Application.app_dir(:regents, "priv/techtree/formal_proofs")

  @doc "List all verified proofs in the registry, optionally filtered."
  @spec list(keyword()) :: [entry()]
  def list(opts \\ []), do: filter(all_entries(), opts)

  @doc "Filter an already-loaded list of registry entries."
  @spec filter([entry()], keyword()) :: [entry()]
  def filter(entries, opts \\ []) when is_list(entries) do
    prover = normalize_filter(Keyword.get(opts, :prover))
    kind = normalize_filter(Keyword.get(opts, :kind))
    pq_only? = Keyword.get(opts, :post_quantum_only, false) in [true, "true", "1"]

    entries
    |> Enum.filter(fn entry ->
      matches_prover?(entry, prover) and
        matches_kind?(entry, kind) and
        (not pq_only? or entry.post_quantum_signed?)
    end)
    |> Enum.sort_by(fn entry ->
      {if(entry.source == "committed", do: 0, else: 1), entry.report_digest}
    end)
  end

  @doc "Aggregate summary counters across all verified proofs in the registry."
  @spec summary([entry()]) :: map()
  def summary(entries \\ list()) when is_list(entries) do
    %{
      total_proofs: length(entries),
      committed_count: Enum.count(entries, &(&1.source == "committed")),
      submitted_count: Enum.count(entries, &(&1.source == "submitted")),
      formal_proof_count: Enum.count(entries, &(&1.report_kind == "FormalProofReport")),
      conformance_count: Enum.count(entries, &(&1.report_kind == "CryptoConformanceReport")),
      state_machine_count:
        Enum.count(entries, &(&1.report_kind == "StateMachineConformanceReport")),
      post_quantum_signed_count: Enum.count(entries, & &1.post_quantum_signed?),
      unconditional_count:
        Enum.count(entries, fn e ->
          e.report_kind == "FormalProofReport" and Map.get(e.summary, :unconditional?, false)
        end)
    }
  end

  @doc "Fetch one verified proof entry and its full offline-verifiable JSON bundle by `report_digest`."
  @spec get(String.t()) :: {:ok, %{entry: entry(), bundle: map()}} | :error
  def get(report_digest) when is_binary(report_digest) do
    if Digest.valid?(report_digest) do
      case committed_record(report_digest) || durable_record(report_digest) ||
             live_record(report_digest) do
        nil -> :error
        record -> {:ok, record}
      end
    else
      :error
    end
  end

  def get(_other), do: :error

  @doc """
  Permissionlessly verify a `techtree.post-math.proof.v1alpha1` document via
  `Proof.verify/1` and register it idempotently by `report_digest`.
  """
  @spec submit(map()) :: {:ok, entry(), :created | :existing} | Proof.refusal()
  def submit(document) when is_map(document) do
    if Regents.read_only?() do
      {:error,
       %{
         check: "read_only",
         message: "This preview site is read-only and does not accept formal proof submissions."
       }}
    else
      with {:ok, verified} <- Proof.verify(document), do: register(verified, document)
    end
  end

  def submit(_other),
    do: {:error, %{check: "document", message: "proof document must be a JSON object"}}

  defp register(verified, document) do
    digest = verified.report_digest

    case committed_record(digest) do
      %{entry: committed} ->
        :ets.delete(@table, {:live, digest})
        {:ok, committed, :existing}

      nil ->
        persist_submission(verified, document, digest)
    end
  end

  defp persist_submission(verified, document, digest) do
    live = live_record(digest)
    bundle = if live, do: live.bundle, else: document

    case with_repo(fn -> persist_durable(digest, bundle) end) do
      {:ok, {:ok, row}} ->
        :ets.delete(@table, {:live, digest})
        registered_result(row, live)

      {:ok, {:error, refusal}} ->
        {:error, refusal}

      :offline ->
        store_offline(verified, document, live)
    end
  end

  defp persist_durable(digest, bundle) do
    case PostMath.get_bundle!(digest) do
      %ProofBundle{} = existing ->
        {:ok, Ash.Resource.put_metadata(existing, :upsert_skipped, true)}

      nil ->
        if Ash.count!(ProofBundle) >= @max_durable_entries do
          {:error,
           %{
             check: "capacity",
             message: "The public formal proof registry has reached its submission capacity."
           }}
        else
          {:ok, PostMath.submit_bundle!(bundle)}
        end
    end
  end

  defp store_offline(verified, document, nil), do: store_live_entry(verified, document)
  defp store_offline(_verified, _document, record), do: {:ok, record.entry, :existing}

  defp registered_result(row, live) do
    status =
      if live || Ash.Resource.get_metadata(row, :upsert_skipped), do: :existing, else: :created

    {:ok, stored_entry(row), status}
  end

  defp all_entries do
    seeds = Enum.map(committed_seeds(), & &1.entry)

    durable =
      case with_repo(fn -> PostMath.list_bundles!() end) do
        {:ok, rows} -> Enum.map(rows, &stored_entry/1)
        :offline -> []
      end

    Enum.uniq_by(seeds ++ durable ++ Enum.map(live_entries(), & &1.entry), & &1.report_digest)
  end

  defp committed_record(digest) do
    Enum.find(committed_seeds(), &(&1.entry.report_digest == digest))
  end

  defp durable_record(digest) do
    case with_repo(fn -> PostMath.get_bundle!(digest) end) do
      {:ok, nil} -> nil
      {:ok, row} -> %{entry: stored_entry(row), bundle: row.bundle}
      :offline -> nil
    end
  end

  defp stored_entry(row) do
    # JSONB returns string keys. Convert only known Proof.verify/1 summary keys
    # so rolling deploys with newly added fields never crash older nodes.
    summary =
      Enum.reduce(row.summary, %{}, fn {k, v}, acc ->
        case summary_key(k) do
          {:ok, atom} -> Map.put(acc, atom, v)
          :error -> acc
        end
      end)

    row
    |> Map.take([
      :report_digest,
      :request_digest,
      :schema_version,
      :report_kind,
      :signer_algorithm,
      :signer_key_id,
      :attestation
    ])
    |> Map.merge(%{
      summary: summary,
      source: "submitted",
      post_quantum_signed?: row.post_quantum_signed,
      registered_at: DateTime.to_iso8601(row.registered_at)
    })
  end

  defp summary_key(key) when is_atom(key), do: {:ok, key}
  defp summary_key(key) when is_binary(key), do: Map.fetch(@summary_keys, key)
  defp summary_key(_key), do: :error

  defp with_repo(fun) do
    if Regents.Runtime.repo_started?(), do: {:ok, fun.()}, else: :offline
  rescue
    error ->
      if not Regents.Runtime.repo_started?() or database_unavailable?(error) do
        Logger.warning("Formal proof registry is using its in-memory fallback")
        :offline
      else
        reraise error, __STACKTRACE__
      end
  catch
    :exit, {reason, _call} when reason in [:noproc, :shutdown] -> :offline
    :exit, {{:shutdown, _}, _call} -> :offline
  end

  defp database_unavailable?(%DBConnection.ConnectionError{}), do: true

  defp database_unavailable?(%Postgrex.Error{postgres: %{pg_code: state}}),
    do: offline_state?(state)

  defp database_unavailable?(%{errors: errors}) when is_list(errors),
    do: Enum.any?(errors, &database_unavailable?/1)

  defp database_unavailable?(%{error: "** (DBConnection.ConnectionError)" <> _}), do: true

  defp database_unavailable?(%{error: "** (Postgrex.Error) " <> text}) do
    case String.split(text, " ", parts: 3) do
      [_severity, state, _message] -> offline_state?(state)
      _ -> false
    end
  end

  defp database_unavailable?(_error), do: false

  defp offline_state?("08" <> _), do: true
  defp offline_state?("42501"), do: Regents.read_only?()
  defp offline_state?(state), do: state in ~w(42P01 57P01 57P02 57P03)

  defp committed_seeds do
    ensure_table()

    case :ets.lookup(@table, @seed_cache_key) do
      [{@seed_cache_key, records}] ->
        records

      [] ->
        records = Enum.flat_map(@committed_seed_bytes, &verify_seed_bytes/1)
        :ets.insert(@table, {@seed_cache_key, records})
        records
    end
  end

  defp verify_seed_bytes(bytes) when is_binary(bytes) do
    with {:ok, doc} <- Proof.decode_json(bytes),
         {:ok, verified} <- Proof.verify(doc) do
      entry =
        verified
        |> Map.put(:source, "committed")
        |> Map.put(:registered_at, "2026-11-30T00:00:00Z")

      [%{entry: entry, bundle: doc}]
    else
      _ -> []
    end
  end

  defp live_entries do
    ensure_table()

    @table
    |> :ets.tab2list()
    |> Enum.flat_map(fn
      {{:live, _digest}, _seq, record} -> [record]
      _ -> []
    end)
  end

  defp live_record(digest) do
    case :ets.lookup(@table, {:live, digest}) do
      [{_key, _seq, record}] -> record
      [] -> nil
    end
  end

  defp store_live_entry(verified, bundle) do
    seq = System.unique_integer([:monotonic, :positive])

    entry =
      Map.merge(verified, %{
        source: "submitted",
        registered_at: DateTime.to_iso8601(DateTime.utc_now())
      })

    key = {:live, entry.report_digest}

    if :ets.insert_new(@table, {key, seq, %{entry: entry, bundle: bundle}}) do
      prune_live_entries()
      {:ok, entry, :created}
    else
      case live_record(entry.report_digest) do
        nil -> store_live_entry(verified, bundle)
        record -> {:ok, record.entry, :existing}
      end
    end
  end

  defp prune_live_entries do
    rows =
      @table
      |> :ets.tab2list()
      |> Enum.filter(fn
        {{:live, _}, _, _} -> true
        _ -> false
      end)

    excess = length(rows) - @max_live_entries

    if excess > 0 do
      rows
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.take(excess)
      |> Enum.each(fn {key, _, _} -> :ets.delete(@table, key) end)
    end
  end

  @doc false
  def ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
  end

  defp normalize_filter(nil), do: nil

  defp normalize_filter(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_filter(_), do: nil

  defp matches_prover?(_entry, nil), do: true
  defp matches_prover?(%{summary: %{prover: p}}, prover), do: p == prover
  defp matches_prover?(_entry, _prover), do: false

  defp matches_kind?(_entry, nil), do: true
  defp matches_kind?(%{report_kind: k}, kind), do: k == kind
end
