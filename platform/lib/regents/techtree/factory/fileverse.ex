defmodule Regents.Techtree.Factory.Fileverse do
  @moduledoc """
  Fileverse.io (`@fileverse/api` / `ddocs.new`) storage adapter for Techtree
  Skill Uplift inputs and final delivered outputs.

  Speaks the official `@fileverse/api` REST contract (`POST /api/ddocs?apiKey=...`,
  `GET /api/ddocs/:ddocId?apiKey=...`, `PUT /api/ddocs/:ddocId?apiKey=...`) so
  every Skill submission stores a readable, end-to-end encrypted initial input
  dDoc and every staged/delivered uplift publishes a hosted final output dDoc
  with a live clickable `https://ddocs.new/...` link.
  """

  require Logger

  alias Regents.Techtree.Factory.Order

  @max_doc_bytes 6_000_000
  @max_collateral_preview_bytes 100_000
  @default_timeout_ms 12_000
  @default_sync_poll_attempts 10
  @default_sync_poll_delay_ms 1_500

  defmodule HTTPClient do
    @moduledoc false

    @spec req_opts(String.t(), keyword()) :: keyword()
    def req_opts(api_url, extra \\ []) do
      base = [
        receive_timeout: 12_000,
        retry: false,
        redirect: false
      ]

      base =
        if private_ipv6_host?(api_url) do
          Keyword.put(base, :connect_options, transport_opts: [inet6: true])
        else
          base
        end

      Keyword.merge(base, extra)
    end

    defp private_ipv6_host?(api_url) when is_binary(api_url) do
      case URI.parse(api_url) do
        %URI{host: host} when is_binary(host) ->
          String.ends_with?(host, ".flycast") or String.ends_with?(host, ".internal")

        _ ->
          false
      end
    end

    defp private_ipv6_host?(_), do: false

    @spec post_ddoc(String.t(), String.t(), map()) :: {:ok, map()} | {:error, term()}
    def post_ddoc(api_url, api_key, payload) do
      url =
        String.trim_trailing(api_url, "/") <> "/api/ddocs?apiKey=" <> URI.encode_www_form(api_key)

      case Req.post(url, req_opts(api_url, json: payload)) do
        {:ok, %{status: status, body: %{} = body}} when status in 200..299 ->
          {:ok, body}

        {:ok, %{status: status}} ->
          {:error, {:http_status, status}}

        {:error, reason} ->
          {:error, {:transport, inspect(reason)}}
      end
    rescue
      error -> {:error, {:exception, Exception.message(error)}}
    end

    @spec get_ddoc(String.t(), String.t(), String.t()) :: {:ok, map()} | {:error, term()}
    def get_ddoc(api_url, api_key, ddoc_id) do
      url =
        String.trim_trailing(api_url, "/") <>
          "/api/ddocs/" <>
          URI.encode_www_form(ddoc_id) <> "?apiKey=" <> URI.encode_www_form(api_key)

      case Req.get(url, req_opts(api_url)) do
        {:ok, %{status: status, body: %{} = body}} when status in 200..299 ->
          {:ok, body}

        {:ok, %{status: status}} ->
          {:error, {:http_status, status}}

        {:error, reason} ->
          {:error, {:transport, inspect(reason)}}
      end
    rescue
      error -> {:error, {:exception, Exception.message(error)}}
    end
  end

  @doc "Returns `%{api_url: url, api_key: key}` when Fileverse is configured, else `nil`."
  @spec config() :: %{api_url: String.t(), api_key: String.t()} | nil
  def config do
    url = Application.get_env(:regents, :techtree_fileverse_api_url)
    key = Application.get_env(:regents, :techtree_fileverse_api_key)

    if is_binary(url) and String.trim(url) != "" and is_binary(key) and String.trim(key) != "" do
      %{api_url: String.trim_trailing(String.trim(url), "/"), api_key: String.trim(key)}
    end
  end

  @doc "True when both `FILEVERSE_API_URL` and `FILEVERSE_API_KEY` are configured."
  @spec configured?() :: boolean()
  def configured?, do: not is_nil(config())

  @doc "Publishes an order's initial Skill + cases + collateral bundle to Fileverse."
  @spec publish_initial_input(Order.t() | map(), map(), keyword()) ::
          {:ok, %{ddoc_id: String.t(), url: String.t() | nil, sync_status: String.t()}}
          | {:error, term()}
  def publish_initial_input(order, inspection, opts \\ [])
      when is_map(order) and is_map(inspection) do
    case config() do
      nil ->
        {:error, :not_configured}

      %{api_url: api_url, api_key: api_key} ->
        short_id = short_order_id(order)
        title = "Techtree Skill Input · #{order_title(order)} (#{short_id})"
        content = render_initial_markdown(order, inspection)
        create_and_sync(api_url, api_key, title, content, opts)
    end
  end

  @doc "Publishes an order's staged or delivered uplift report and final Skill output to Fileverse."
  @spec publish_final_output(Order.t() | map(), map(), keyword()) ::
          {:ok, %{ddoc_id: String.t(), url: String.t() | nil, sync_status: String.t()}}
          | {:error, term()}
  def publish_final_output(order, verified_or_payload, opts \\ [])
      when is_map(order) and is_map(verified_or_payload) do
    case config() do
      nil ->
        {:error, :not_configured}

      %{api_url: api_url, api_key: api_key} ->
        short_id = short_order_id(order)
        title = "Techtree Skill Output · #{order_title(order)} (#{short_id})"
        content = render_final_markdown(order, verified_or_payload)
        create_and_sync(api_url, api_key, title, content, opts)
    end
  end

  @doc "Refreshes an existing Fileverse dDoc's `syncStatus` and live `ddocs.new` URL."
  @spec refresh_ddoc(String.t(), keyword()) ::
          {:ok, %{ddoc_id: String.t(), url: String.t() | nil, sync_status: String.t()}}
          | {:error, term()}
  def refresh_ddoc(ddoc_id, opts \\ []) when is_binary(ddoc_id) and ddoc_id != "" do
    case config() do
      nil ->
        {:error, :not_configured}

      %{api_url: api_url, api_key: api_key} ->
        client = client_module(opts)

        case client.get_ddoc(api_url, api_key, ddoc_id) do
          {:ok, body} -> {:ok, extract_ddoc_meta(ddoc_id, body)}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  @doc "Renders the Markdown document uploaded to Fileverse for an initial Skill input bundle."
  @spec render_initial_markdown(map(), map()) :: String.t()
  def render_initial_markdown(order, inspection) do
    meta = normalize_order_meta(order)
    info = extract_initial_info(meta, inspection)

    doc = """
    # Techtree Skill Uplift — Initial Input Bundle

    - **Order ID:** `#{info.order_id}`
    - **Title:** #{info.title}
    - **Preferred Production Model:** `#{info.preferred_model}`#{if info.target_effort, do: " (`#{info.target_effort}` effort)", else: ""}
    - **Environment Mode:** `#{info.env_mode}`#{if info.repo_url, do: " · Repo2RLEnv: #{info.repo_url}", else: ""}
    - **Archive SHA-256:** `#{info.sha}`
    - **Archive Size:** #{info.size} bytes
    - **Cases Count:** #{length(info.cases)}#{if info.trace_count > 0, do: " · NeMo-Relay Traces: #{info.trace_count}", else: ""}
    - **Payment Reference:** `#{info.payment_ref}`

    ## Collateral URLs

    #{format_url_lines(info.urls)}

    ## Archive File Inventory

    #{info.paths |> Enum.sort() |> Enum.map_join("\n", &"- `#{&1}`")}

    ## Initial `SKILL.md`

    ````markdown
    #{String.trim_trailing(info.skill_md)}
    ````

    ## Evaluation Cases (`cases/*.json`)

    #{format_case_blocks(info.cases)}

    ## Collateral & Reference Files

    #{format_collateral_blocks(info.collateral_files)}
    """

    truncate_utf8(doc, @max_doc_bytes)
  end

  defp extract_initial_info(meta, inspection) do
    runbook = normalize_runbook_map(meta["runbook"])

    %{
      order_id: non_nil(meta["id"], "pending"),
      title: meta["title"],
      preferred_model: non_nil(meta["preferred_model"], "unspecified"),
      target_effort: runbook["target_effort"],
      env_mode: runbook["env_mode"] || Map.get(inspection, :env_mode, "supplied_cases"),
      repo_url: runbook["repo_url"],
      trace_count: Map.get(inspection, :trace_count, 0),
      payment_ref: non_nil(meta["payment_reference"], "pending"),
      urls: meta["collateral_urls"],
      sha: first_present([Map.get(inspection, :sha256), meta["material_sha256"]], ""),
      size: first_present([Map.get(inspection, :size), meta["material_size"]], 0),
      skill_md: Map.get(inspection, :skill_md, ""),
      cases: Map.get(inspection, :cases, []),
      collateral_files: Map.get(inspection, :collateral_files, []),
      paths: Map.get(inspection, :paths, [])
    }
  end

  defp normalize_runbook_map(runbook) when is_struct(runbook) do
    runbook
    |> Map.from_struct()
    |> normalize_runbook_map()
  end

  defp normalize_runbook_map(runbook) when is_map(runbook) do
    Enum.reduce(runbook, %{}, fn {k, v}, acc ->
      key = to_string(k)

      if is_atom(k) and not is_nil(v) do
        Map.put(acc, key, v)
      else
        Map.put_new(acc, key, v)
      end
    end)
  end

  defp normalize_runbook_map(_other), do: %{}

  @doc "Renders the Markdown document uploaded to Fileverse for a final delivered uplift output."
  @spec render_final_markdown(map(), map()) :: String.t()
  def render_final_markdown(order, payload) do
    meta = normalize_order_meta(order)
    info = extract_final_info(meta, payload)

    doc = """
    # Techtree Skill Uplift — Final Output

    - **Order ID:** `#{info.order_id}`
    - **Title:** #{info.title}
    - **Preferred Production Model:** `#{info.preferred_model}`
    - **Verdict:** `#{info.verdict}`
    - **Package SHA-256:** `#{info.sha}`
    - **State:** `#{info.state}`
    #{format_input_reference_line(meta)}

    #{format_prose_section("Founder Handoff Summary", info.explanation)}

    ## Benchmark & Verification Report (`report.md`)

    #{String.trim(info.report)}

    #{format_code_section("Final Delivered `SKILL.md`", "markdown", find_file_by_suffix(info.files, ["SKILL.md", "skill/SKILL.md", "revised/SKILL.md"]))}

    #{format_code_section("Patch (`SKILL.md.patch`)", "diff", find_file_by_suffix(info.files, ["SKILL.md.patch", "skill.patch"]))}

    #{format_env_evolution_section(info.files)}

    #{format_code_section("Held-Out Rerun Summary (`rerun/test.json`)", "json", find_file_by_suffix(info.files, ["rerun/test.json"]))}
    """

    truncate_utf8(doc, @max_doc_bytes)
  end

  defp extract_final_info(meta, payload) do
    %{
      order_id: non_nil(meta["id"], "unknown"),
      title: meta["title"],
      preferred_model: non_nil(meta["preferred_model"], "unspecified"),
      state: non_nil(meta["state"], "review"),
      verdict: first_present([Map.get(payload, :verdict), meta["staged_verdict"]], "staged"),
      sha: first_present([Map.get(payload, :sha256), meta["staged_sha256"]], ""),
      report: first_present([Map.get(payload, :report), meta["staged_report"]], ""),
      files: non_nil(Map.get(payload, :files), %{}),
      explanation:
        first_present([Map.get(payload, :handoff_explanation), meta["handoff_explanation"]], nil)
    }
  end

  defp non_nil(nil, default), do: default
  defp non_nil(val, _default), do: val

  defp first_present(values, default) do
    Enum.find(values, default, &(not is_nil(&1)))
  end

  defp format_url_lines(list) when is_list(list) and list != [],
    do: Enum.map_join(list, "\n", &"- #{&1}")

  defp format_url_lines(_), do: "- None provided"

  defp format_case_blocks([]),
    do:
      "_No pre-written cases supplied — Techtree will synthesize and qualify an Initial Env automatically via Skill2Env (oracle = 1.0, no-op = 0.0) and freeze frozen_final before optimization._"

  defp format_case_blocks(cases) do
    cases
    |> Enum.with_index(1)
    |> Enum.map_join("\n\n", fn {c, idx} ->
      if is_list(Map.get(c, :checks)) do
        """
        ### Case #{idx}: `#{c.path}` (Skill2Env Rubric · #{length(c.checks)} checks)

        - **Category:** `#{Map.get(c, :category) || "rubric"}`
        - **Prompt:** #{c.prompt}
        """
      else
        """
        ### Case #{idx}: `#{c.path}`

        - **Prompt:** #{c.prompt}
        - **Expected Answer:** `#{c.answer}`
        - **Wrong Answer:** `#{c.wrong}`
        """
      end
    end)
  end

  defp format_env_evolution_section(files) when is_map(files) do
    init_json = find_file_by_suffix(files, ["env/initial/env_manifest.json"])
    final_json = find_file_by_suffix(files, ["env/final/env_manifest.json"])

    if is_binary(init_json) or is_binary(final_json) do
      [
        "## Coupled Environment Snapshots (`env/initial/` → `env/final/`)",
        format_code_section(
          "Initial Env Manifest (`env/initial/env_manifest.json`)",
          "json",
          init_json
        ),
        format_code_section(
          "Final Env Manifest (`env/final/env_manifest.json`)",
          "json",
          final_json
        )
      ]
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n\n")
    else
      ""
    end
  end

  defp format_env_evolution_section(_), do: ""

  defp format_collateral_blocks([]),
    do: "_No `references/` or `collateral/` files included in archive._"

  defp format_collateral_blocks(files),
    do: Enum.map_join(files, "\n\n", &format_collateral_file/1)

  defp format_collateral_file(%{utf8?: true} = file) do
    preview = String.slice(file.content, 0, @max_collateral_preview_bytes)

    truncated =
      if byte_size(file.content) > byte_size(preview), do: "\n\n_(truncated)_", else: ""

    """
    ### `#{file.path}` (#{file.size} bytes)

    ````text
    #{preview}#{truncated}
    ````
    """
  end

  defp format_collateral_file(file),
    do: "### `#{file.path}` (#{file.size} bytes, binary sha256 `#{file.sha256}`)"

  defp format_input_reference_line(%{"input_fileverse_url" => url})
       when is_binary(url) and url != "",
       do: "- **Initial Input (Fileverse):** #{url}"

  defp format_input_reference_line(meta),
    do: "- **Initial Input SHA-256:** `#{meta["material_sha256"] || "n/a"}`"

  defp format_prose_section(heading, text) when is_binary(text) do
    trimmed = String.trim(text)
    if trimmed == "", do: "", else: "## #{heading}\n\n#{trimmed}\n"
  end

  defp format_prose_section(_, _), do: ""

  defp format_code_section(heading, lang, content) when is_binary(content) do
    if String.valid?(content) do
      "## #{heading}\n\n````#{lang}\n#{String.trim_trailing(content)}\n````\n"
    else
      ""
    end
  end

  defp format_code_section(_, _, _), do: ""

  defp create_and_sync(api_url, api_key, title, content, opts) do
    client = client_module(opts)
    attempts = Keyword.get(opts, :poll_attempts, poll_attempts())
    delay_ms = Keyword.get(opts, :poll_delay_ms, poll_delay_ms())

    case client.post_ddoc(api_url, api_key, %{"title" => title, "content" => content}) do
      {:ok, body} ->
        resolve_created_ddoc(client, api_url, api_key, body, attempts, delay_ms)

      {:error, reason} ->
        Logger.warning("Fileverse upload failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp resolve_created_ddoc(client, api_url, api_key, body, attempts, delay_ms) do
    data = if is_map(body["data"]), do: body["data"], else: body
    ddoc_id = data["ddocId"]

    if is_binary(ddoc_id) and ddoc_id != "" do
      initial = extract_ddoc_meta(ddoc_id, data)
      maybe_poll_ddoc(client, api_url, api_key, ddoc_id, initial, attempts, delay_ms)
    else
      {:error, :missing_ddoc_id}
    end
  end

  defp maybe_poll_ddoc(_client, _api_url, _api_key, _ddoc_id, %{url: url} = initial, _att, _del)
       when is_binary(url) and url != "",
       do: {:ok, initial}

  defp maybe_poll_ddoc(client, api_url, api_key, ddoc_id, initial, attempts, delay_ms),
    do: {:ok, poll_for_link(client, api_url, api_key, ddoc_id, initial, attempts, delay_ms)}

  defp poll_for_link(_client, _api_url, _api_key, _ddoc_id, latest, attempts, _delay)
       when attempts <= 0,
       do: latest

  defp poll_for_link(client, api_url, api_key, ddoc_id, latest, attempts, delay_ms) do
    if delay_ms > 0, do: Process.sleep(delay_ms)

    case client.get_ddoc(api_url, api_key, ddoc_id) do
      {:ok, body} ->
        meta = extract_ddoc_meta(ddoc_id, body)

        cond do
          is_binary(meta.url) and meta.url != "" ->
            meta

          meta.sync_status == "failed" ->
            meta

          true ->
            poll_for_link(client, api_url, api_key, ddoc_id, meta, attempts - 1, delay_ms)
        end

      {:error, _reason} ->
        latest
    end
  end

  defp extract_ddoc_meta(ddoc_id, body) when is_map(body) do
    data = if is_map(body["data"]), do: body["data"], else: body
    raw_link = data["link"]

    url =
      case raw_link do
        "https://" <> _rest = link -> String.trim(link)
        "http://" <> _rest = link -> String.trim(link)
        _ -> nil
      end

    sync_status =
      case data["syncStatus"] do
        s when s in ["synced", "pending", "failed"] -> s
        _ -> if(url, do: "synced", else: "pending")
      end

    %{ddoc_id: ddoc_id, url: url, sync_status: sync_status}
  end

  defp find_file_by_suffix(files, suffixes) when is_map(files) do
    Enum.find_value(suffixes, &match_file_suffix(files, &1))
  end

  defp find_file_by_suffix(_, _), do: nil

  defp match_file_suffix(files, suffix) do
    Map.get(files, suffix) ||
      Enum.find_value(files, fn {path, bytes} ->
        if is_binary(path) and (path == suffix or String.ends_with?(path, "/" <> suffix)),
          do: bytes
      end)
  end

  defp client_module(opts) do
    Keyword.get(
      opts,
      :client,
      Application.get_env(:regents, :techtree_fileverse_client, HTTPClient)
    )
  end

  defp poll_attempts do
    Application.get_env(
      :regents,
      :techtree_fileverse_sync_poll_attempts,
      @default_sync_poll_attempts
    )
  end

  defp poll_delay_ms do
    Application.get_env(
      :regents,
      :techtree_fileverse_sync_poll_delay_ms,
      @default_sync_poll_delay_ms
    )
  end

  defp normalize_order_meta(order) when is_struct(order) do
    order
    |> Map.from_struct()
    |> normalize_order_meta()
  end

  defp normalize_order_meta(order) when is_map(order) do
    normalized = Map.new(order, fn {k, v} -> {to_string(k), v} end)

    title =
      case normalized["title"] do
        t when is_binary(t) and t != "" -> String.trim(t)
        _ -> "Skill Uplift"
      end

    Map.put(normalized, "title", title)
  end

  defp short_order_id(order) do
    case normalize_order_meta(order)["id"] do
      id when is_binary(id) and byte_size(id) >= 8 -> binary_part(id, 0, 8)
      id when is_binary(id) -> id
      _ -> "new"
    end
  end

  defp order_title(order), do: normalize_order_meta(order)["title"]

  defp truncate_utf8(str, max_bytes) when byte_size(str) <= max_bytes, do: str

  defp truncate_utf8(str, max_bytes) do
    slice = binary_part(str, 0, max_bytes)
    safe = trim_invalid_tail(slice)
    safe <> "\n\n_(Truncated to fit Fileverse dDoc size limit.)_\n"
  end

  defp trim_invalid_tail(bin) do
    if String.valid?(bin) do
      bin
    else
      trim_invalid_tail(binary_part(bin, 0, max(byte_size(bin) - 1, 0)))
    end
  end

  @doc false
  def default_timeout_ms, do: @default_timeout_ms
end
