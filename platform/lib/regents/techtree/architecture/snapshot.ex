defmodule Regents.Techtree.Architecture.Snapshot do
  @moduledoc """
  Ash resource serving the committed Techtree + Uplift Factory architecture
  snapshot (`priv/techtree/architecture/snapshot.json`), including the verified
  35-module dependency DAG, transitive reduction metrics, verification checks,
  five interactive guided lane tours (featuring the live Yukon #1 submission),
  and the complete Markdown export.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Architecture,
    authorizers: [Ash.Policy.Authorizer]

  @rel_path "priv/techtree/architecture/snapshot.json"
  @compile_path Application.app_dir(:regents, @rel_path)
  @external_resource @compile_path

  actions do
    action :current, :map do
      description "Return the decoded Techtree + Uplift Factory architecture snapshot."

      run fn _input, _context ->
        {:ok, __MODULE__.load_snapshot!()}
      end
    end

    action :tours, {:array, :map} do
      description "Return all guided uplift lane tours and the start-to-finish Yukon walkthrough."

      run fn _input, _context ->
        {:ok, Map.fetch!(__MODULE__.load_snapshot!(), "tours")}
      end
    end

    action :tour, :map do
      description "Fetch one guided tour by its stable slug id."
      argument :id, :string, allow_nil?: false

      run fn input, _context ->
        tours = Map.fetch!(__MODULE__.load_snapshot!(), "tours")

        case Enum.find(tours, &(&1["id"] == input.arguments.id)) do
          nil ->
            {:error, Ash.Error.Unknown.UnknownError.exception(error: :tour_not_found)}

          tour ->
            {:ok, tour}
        end
      end
    end

    action :markdown, :string do
      description "Render the complete Markdown edition of the architecture map and guided tours."

      run fn _input, _context ->
        {:ok, __MODULE__.render_markdown!()}
      end
    end

    action :json, :string do
      description "Return the canonical committed JSON snapshot."

      run fn _input, _context ->
        {:ok, __MODULE__.raw_json!()}
      end
    end
  end

  policies do
    policy action([:current, :tours, :tour, :markdown, :json]) do
      authorize_if always()
    end
  end

  code_interface do
    define :current, action: :current
    define :tours, action: :tours
    define :tour, action: :tour, args: [:id]
    define :markdown, action: :markdown
    define :json, action: :json
  end

  @doc false
  @spec snapshot_path() :: String.t()
  def snapshot_path, do: Application.app_dir(:regents, @rel_path)

  @doc false
  @spec raw_json!() :: String.t()
  def raw_json! do
    path = snapshot_path()
    cache_key = {__MODULE__, :raw_json, path}

    case :persistent_term.get(cache_key, :miss) do
      :miss ->
        bytes = read_committed!(path)
        :persistent_term.put(cache_key, bytes)
        bytes

      bytes ->
        bytes
    end
  end

  @doc false
  @spec load_snapshot!() :: map()
  def load_snapshot! do
    path = snapshot_path()
    cache_key = {__MODULE__, :snapshot, path}

    case :persistent_term.get(cache_key, :miss) do
      :miss ->
        decoded = raw_json!() |> Jason.decode!()
        :persistent_term.put(cache_key, decoded)
        decoded

      decoded ->
        decoded
    end
  end

  @doc false
  @spec render_markdown!() :: String.t()
  def render_markdown! do
    path = snapshot_path()
    cache_key = {__MODULE__, :markdown, path}

    case :persistent_term.get(cache_key, :miss) do
      :miss ->
        md = build_markdown(load_snapshot!())
        :persistent_term.put(cache_key, md)
        md

      md ->
        md
    end
  end

  defp read_committed!(path) do
    case :file.read_file(path) do
      {:ok, binary} -> binary
      {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: path
    end
  end

  defp build_markdown(snap) do
    regents = snap["repos"]["regents"]
    uplift = snap["repos"]["uplift"]
    summary = snap["summary"]
    common = snap["common"]
    groups = snap["groups"]
    modules = snap["modules"]
    edges = snap["edges"]
    checks = snap["checks"]
    tours = snap["tours"]

    direct_edges = Enum.reject(edges, & &1["implied"])
    implied_edges = Enum.filter(edges, & &1["implied"])

    groups_md =
      Enum.map_join(groups, "\n", fn g ->
        "| #{g["name"]} | #{g["count"]} | #{format_int(g["files"])} | #{format_int(g["lines"])} |"
      end)

    modules_md =
      Enum.map_join(modules, "\n", fn m ->
        "| `#{m["label"]}` | #{m["group"]} | `#{m["repo"]}` | #{m["files"]} | #{format_int(m["lines"])} | #{escape_pipe(m["summary"])} |"
      end)

    direct_md =
      Enum.map_join(direct_edges, "\n", fn e ->
        "- `#{e["from"]}` → `#{e["to"]}` (#{plural(e["refFiles"], "file", "files")}): #{e["note"]}"
      end)

    implied_md =
      Enum.map_join(implied_edges, "\n", fn e ->
        witness = Enum.join(e["impliedBy"] || [], " → ")
        "- `#{e["from"]}` → `#{e["to"]}` — also implied by `#{witness}`: #{e["note"]}"
      end)

    checks_md =
      Enum.map_join(checks, "\n", fn c ->
        "- **#{c["title"]}** (`#{String.upcase(c["status"])}` · #{c["metric"]}): #{c["detail"]}"
      end)

    tours_md =
      Enum.map_join(tours, "\n\n", fn tour ->
        steps_md =
          Enum.map_join(tour["steps"], "\n\n", fn st ->
            mods = Enum.map_join(st["modules"], ", ", &"`#{&1}`")

            """
            #### #{st["step"]}. #{st["title"]}
            - **Modules:** #{mods}
            - **Trace:** `#{st["trace"]}`
            - **What happens:** #{st["detail"]}
            - **Verified artifact:** #{st["artifact"]}
            """
            |> String.trim()
          end)

        """
        ### #{tour["title"]} (#{tour["badge"]})

        #{tour["summary"]}

        - **Outcome:** #{tour["outcome"]}

        #{steps_md}
        """
        |> String.trim()
      end)

    chain_str = Enum.join(summary["longestChain"] || [], " → ")

    """
    # Techtree + Uplift Factory Architecture Map

    Interactive dependency map, adjacency matrix, architectural invariant checks, and guided lane tours across `#{regents["name"]}@#{regents["sha"]}` and `#{uplift["name"]}@#{uplift["sha"]}` (scanned #{snap["generatedAt"]}).

    - **Live interactive map:** https://regents.sh/techtree/architecture
    - **Raw JSON snapshot:** https://regents.sh/techtree/architecture.json
    - **Experimental Procedures Paper:** https://regents.sh/techtree/procedures

    ## Architecture Summary

    | Metric | Value |
    | --- | --- |
    | Source modules | #{summary["sourceProjects"]} (34 modules + Shared Contracts) |
    | Directed references | #{summary["references"]} |
    | Irreducible (not implied) | #{summary["notImplied"]} |
    | Implied (transitive) | #{summary["impliedCount"]} |
    | Longest dependency chain | #{summary["longestChainLen"]} (`#{chain_str}`) |
    | Dependency cycles | #{summary["cycles"]} |
    | Source lines scanned | #{format_int(summary["totalLines"])} across #{format_int(summary["totalFiles"])} files |

    ## Subsystem Groups

    | Subsystem | Modules | Files | Lines |
    | --- | ---: | ---: | ---: |
    #{groups_md}

    ## Guided Lane Tours & Live Yukon #1 Walkthrough

    #{tours_md}

    ## Architecture & Verification Checks

    #{checks_md}

    ## Module Inventory

    | Module | Group | Repository | Files | Lines | Responsibility |
    | --- | --- | --- | ---: | ---: | --- |
    #{modules_md}
    | `#{common["label"]}` | foundations | cross-repo | #{common["files"]} | #{format_int(common["lines"])} | #{escape_pipe(common["summary"])} (referenced directly by #{common["referencedByCount"]} of #{common["totalOtherProjects"]} modules) |

    ## Direct (Irreducible) References (#{length(direct_edges)})

    #{direct_md}

    ## Implied (Transitive) References (#{length(implied_edges)})

    #{implied_md}
    """
    |> String.trim()
    |> Kernel.<>("\n")
  end

  defp format_int(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp format_int(other), do: to_string(other)

  defp plural(1, one, _many), do: "1 #{one}"
  defp plural(n, _one, many), do: "#{n} #{many}"

  defp escape_pipe(str) when is_binary(str), do: String.replace(str, "|", "\\|")
  defp escape_pipe(other), do: to_string(other)
end
