defmodule Regents.Patchbay.Security.CveIndex do
  @moduledoc """
  PubSub-synchronized ETS inverted index of mirrored `cve.now` critical advisories.

  Eliminates Postgres queries and $O(P \\times C)$ full scans on the
  `StackCheck` hot path by indexing structured packages by ecosystem +
  canonical name (including PyPI PEP 503 `_`/`-`/`.` equivalence) and
  pre-tokenizing unstructured advisories once at index build time.
  """

  use GenServer

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Incidents.CveNow

  @table :patchbay_cve_index
  @index_key :current_index
  @max_cves_scanned 250
  @warmup_delay_ms 1_500
  @refresh_debounce_ms 1_000
  @tasks Regents.Patchbay.Commerce.Tasks
  @fallback_tasks Regents.TaskSupervisor
  @token_re ~r/[a-z0-9][a-z0-9._\/-]{2,}/

  @type index :: %{
          count: non_neg_integer(),
          by_name: %{String.t() => [{map(), [map()]}]},
          unstructured_by_token: %{String.t() => [map()]}
        }

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Return the current ETS-cached inverted CVE index, populating on first miss."
  @spec fetch() :: index()
  def fetch do
    case read_ets() do
      {:ok, index} -> index
      :miss -> refresh_local()
    end
  end

  @doc "Force-rebuild the ETS inverted index from the database."
  @spec refresh_local() :: index()
  def refresh_local do
    posts = load_cves_from_db()
    index = build_index(posts)
    write_ets(index, posts)
    index
  end

  @doc """
  Build a pure inverted index from a list of CVE posts.
  Exposed for deterministic benchmarking and property testing without DB/ETS I/O.
  """
  @spec build_index([map()]) :: index()
  def build_index(cves) when is_list(cves) do
    {by_name, unstructured} = Enum.reduce(cves, {%{}, %{}}, &index_cve_post/2)

    %{
      count: length(cves),
      by_name: by_name,
      unstructured_by_token: unstructured
    }
  end

  @doc """
  Canonicalize a package name for cross-ecosystem matching.
  For PyPI (PEP 503) and ecosystem-agnostic lookups, collapses runs of `-`, `_`,
  and `.` into a single `-`.
  """
  @spec canonical_name(String.t() | nil, String.t()) :: String.t()
  def canonical_name(ecosystem, name) when is_binary(name) do
    down = name |> String.trim() |> String.downcase()

    if ecosystem in ["pypi", "pip", "python"] do
      pep503(down)
    else
      down
    end
  end

  @doc "PEP 503 canonicalization (`[-_.]+` -> `-`, lowercased)."
  @spec pep503(String.t()) :: String.t()
  def pep503(name) when is_binary(name) do
    name |> String.trim() |> String.downcase() |> String.replace(~r/[-_.]+/, "-")
  end

  @doc "All canonical lookup keys for a scanned package."
  @spec lookup_keys(String.t() | nil, String.t()) :: [String.t()]
  def lookup_keys(ecosystem, name) when is_binary(name) do
    down = name |> String.trim() |> String.downcase()
    norm = pep503(down)

    cond do
      ecosystem in ["pypi", "pip", "python"] -> [norm]
      is_nil(ecosystem) or ecosystem == "" -> Enum.uniq([down, norm])
      true -> [down]
    end
  end

  # --- GenServer lifecycle ---

  @impl true
  def init(opts) do
    ensure_table()

    Regents.Runtime.subscribe(CveNow.topic())

    serving? = Keyword.get(opts, :serving?, false)
    db_enabled? = Keyword.get(opts, :db_enabled?, false)

    timer =
      if serving? and db_enabled? and read_ets() == :miss do
        Process.send_after(self(), :refresh, @warmup_delay_ms)
      end

    {:ok, %{timer: timer, refresh_ref: nil, pending_refresh?: false, db_enabled?: db_enabled?}}
  end

  @impl true
  def handle_info(
        {:cve_updated, _id},
        %{db_enabled?: true, timer: nil, refresh_ref: nil} = state
      ) do
    ref = Process.send_after(self(), :refresh, @refresh_debounce_ms)
    {:noreply, %{state | timer: ref}}
  end

  def handle_info({:cve_updated, _id}, %{db_enabled?: true, refresh_ref: ref} = state)
      when is_reference(ref) do
    {:noreply, %{state | pending_refresh?: true}}
  end

  def handle_info({:cve_updated, _id}, state), do: {:noreply, state}

  def handle_info(:refresh, %{db_enabled?: true, refresh_ref: nil} = state) do
    refresh_ref = start_supervised_task(&refresh_local/0)
    {:noreply, %{state | timer: nil, refresh_ref: refresh_ref, pending_refresh?: false}}
  end

  def handle_info(:refresh, %{db_enabled?: true} = state) do
    {:noreply, %{state | timer: nil, pending_refresh?: true}}
  end

  def handle_info(:refresh, state), do: {:noreply, %{state | timer: nil}}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{refresh_ref: ref} = state) do
    timer =
      if state.pending_refresh? and state.db_enabled? and is_nil(state.timer) do
        Process.send_after(self(), :refresh, @refresh_debounce_ms)
      else
        state.timer
      end

    {:noreply, %{state | timer: timer, refresh_ref: nil, pending_refresh?: false}}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp start_supervised_task(fun) when is_function(fun, 0) do
    with supervisor when not is_nil(supervisor) <- task_supervisor(),
         {:ok, pid} <- Task.Supervisor.start_child(supervisor, fun) do
      Process.monitor(pid)
    else
      _not_started -> nil
    end
  end

  defp task_supervisor do
    cond do
      Regents.Runtime.process_started?(@tasks) -> @tasks
      Regents.Runtime.process_started?(@fallback_tasks) -> @fallback_tasks
      true -> nil
    end
  end

  # --- Pure indexing helpers ---

  defp index_cve_post(post, {by_name, unstructured}) do
    facts = post.cve_facts
    structured = (facts && facts.packages) || []

    if structured != [] do
      {index_structured_post(post, structured, by_name), unstructured}
    else
      {by_name, index_unstructured_post(post, facts, unstructured)}
    end
  end

  defp index_structured_post(post, structured, by_name) do
    structured
    |> Enum.group_by(fn sp ->
      eco = String.downcase(sp["ecosystem"] || "")
      canonical_name(eco, sp["name"] || "")
    end)
    |> Enum.reduce(by_name, fn
      {"", _sps}, acc ->
        acc

      {key, sps}, acc ->
        Map.update(acc, key, [{post, sps}], &[{post, sps} | &1])
    end)
  end

  defp index_unstructured_post(post, facts, unstructured) do
    haystack =
      [post.title, facts && facts.product, post.body_markdown]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")
      |> String.downcase()

    @token_re
    |> Regex.scan(haystack)
    |> Enum.map(&hd/1)
    |> Enum.uniq()
    |> Enum.reduce(unstructured, fn token, acc ->
      Map.update(acc, token, [post], &[post | &1])
    end)
  end

  defp load_cves_from_db do
    case Forum.list_cve_now_posts(page: [limit: @max_cves_scanned], load: [:reply_count]) do
      {:ok, %{results: posts}} -> posts
      _ -> []
    end
  rescue
    _ -> []
  end

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :set, :public, read_concurrency: true])
  end

  defp read_ets do
    case :ets.whereis(@table) do
      :undefined ->
        :miss

      _tid ->
        case :ets.lookup(@table, @index_key) do
          [{@index_key, index}] -> {:ok, index}
          [] -> :miss
        end
    end
  end

  @doc "Recent advisory records from the current mirror, without a database read on cold start."
  @spec advisories() :: [map()]
  def advisories do
    case :ets.whereis(@table) do
      :undefined -> []
      table -> :ets.lookup_element(table, :advisories, 2, [])
    end
  end

  defp write_ets(index, posts) do
    items =
      Enum.map(posts, fn post ->
        %{
          id: post.cve_now_id,
          title: post.title,
          exploited: !!(post.cve_facts && post.cve_facts.exploited),
          modified_at: post.cve_now_modified_at && DateTime.to_iso8601(post.cve_now_modified_at)
        }
      end)

    ensure_table()
    :ets.insert(@table, [{@index_key, index}, {:advisories, items}])
  end
end
