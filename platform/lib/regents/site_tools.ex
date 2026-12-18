defmodule Regents.SiteTools do
  @moduledoc """
  Every browser tool each Regents Labs product offers agents, loaded directly
  from the committed canonical `priv/<product>/tool_manifest.json` manifests
  (plus Autolaunch's split feature tool manifests) shipped in this single site
  so every product's tool list and capabilities endpoint answer immediately
  without remote HTTP calls.
  """

  @autolaunch_extra_manifests [
    "priv/autolaunch/covered_calls_tools.json",
    "priv/autolaunch/options_tools.json",
    "priv/autolaunch/exposure_tools.json",
    "priv/autolaunch/earn_tools.json",
    "priv/autolaunch/trade_tools.json",
    "priv/autolaunch/agent_bids_tools.json",
    "priv/autolaunch/agent_robinhood_bids_tools.json",
    "priv/autolaunch/agent_launches_tools.json",
    "priv/autolaunch/agent_finish_tools.json",
    "priv/autolaunch/agent_stake_tools.json",
    "priv/autolaunch/agent_swap_tools.json",
    "priv/autolaunch/agent_payment_tools.json"
  ]

  @sites %{
    "regents" => %{name: "regents.sh", manifest: "priv/tool_manifest.json", extras: []},
    "patchbay" => %{
      name: "regents.sh/patchbay",
      manifest: "priv/patchbay/tool_manifest.json",
      extras: []
    },
    "techtree" => %{
      name: "regents.sh/techtree",
      manifest: "priv/techtree/tool_manifest.json",
      extras: []
    },
    "autolaunch" => %{
      name: "regents.sh/autolaunch",
      manifest: "priv/autolaunch/tool_manifest.json",
      extras: @autolaunch_extra_manifests
    },
    "keyfleet" => %{
      name: "regents.sh/keyfleet",
      manifest: "priv/keyfleet/tool_manifest.json",
      extras: []
    }
  }

  for %{manifest: path, extras: extras} <- Map.values(@sites),
      file <- [path | extras] do
    @external_resource Application.app_dir(:regents, file)
  end

  @manifests Map.new(@sites, fn {site, %{manifest: path, extras: extras}} ->
               base = :regents |> Application.app_dir(path) |> File.read!() |> Jason.decode!()

               extra_tools =
                 Enum.flat_map(extras, fn extra_path ->
                   :regents
                   |> Application.app_dir(extra_path)
                   |> File.read!()
                   |> Jason.decode!()
                   |> Map.get("tools", [])
                 end)

               merged_tools =
                 (Map.get(base, "tools", []) ++ extra_tools)
                 |> Enum.uniq_by(& &1["name"])

               {site, Map.put(base, "tools", merged_tools)}
             end)

  @type tool :: %{name: String.t(), title: String.t() | nil, description: String.t() | nil}

  @doc "The keys of the products whose tools can be read, in the order they are listed."
  @spec sites() :: [String.t()]
  def sites, do: ~w(regents patchbay autolaunch techtree keyfleet)

  @doc "A product's address as people know it, such as regents.sh/patchbay."
  @spec name(String.t()) :: String.t()
  def name(site), do: Map.fetch!(@sites, site).name

  @doc "Relative priv path to a product's canonical `tool_manifest.json`."
  @spec manifest_path(String.t()) :: {:ok, String.t()} | :error
  def manifest_path(site) do
    case Map.fetch(@sites, site) do
      {:ok, %{manifest: manifest}} -> {:ok, manifest}
      :error -> :error
    end
  end

  @doc "The full decoded canonical `priv/<product>/tool_manifest.json` map (including split feature manifests), normalized to regents-cli v2.0.1 invocations."
  @spec manifest(String.t()) :: {:ok, map()} | {:error, :unknown_site | :unreachable}
  def manifest(site) do
    case Map.fetch(@manifests, site) do
      {:ok, manifest} -> {:ok, normalize_v2_cli(site, manifest)}
      :error -> {:error, :unknown_site}
    end
  end

  @v2_core_cli %{
    "regents_agent_whoami" => "regents whoami",
    "regents_agent_pair" => "regents pair",
    "regents_return_brief" => "regents brief",
    "regents_account_overview" => "regents overview",
    "regents_docs_search" => "regents call regents_docs_search --scope docs",
    "regents_docs_read" => "regents call regents_docs_read --scope docs",
    "techtree_orders_create" => "regents techtree orders create",
    "techtree_orders_create_skills_promo" => "regents techtree orders create-skills-promo",
    "techtree_account_project_package" => "regents techtree account project-package"
  }

  @patchbay_public_mcp_tools MapSet.new([
                               "patchbay_search_threads",
                               "patchbay_get_thread",
                               "patchbay_list_sites",
                               "patchbay_get_tool_history",
                               "patchbay_get_help",
                               "patchbay_list_critical_cves",
                               "patchbay_check_stack",
                               "patchbay_list_playbooks",
                               "patchbay_get_playbook",
                               "patchbay_get_known_fixes",
                               "patchbay_find_known_fixes",
                               "patchbay_get_known_fix"
                             ])

  @doc """
  Normalizes a product WebMCP capability manifest's `cli` metadata and per-tool
  `interfaces.cli` / `streams[].cli` commands to live `regents-cli >= 2.0.1`
  invocations (`regents call <mcp_tool> --scope <scope>` plus the 13 core
  commands and optional `regents-techtree` archive commands).
  """
  @spec normalize_v2_cli(String.t(), map()) :: map()
  def normalize_v2_cli(site, manifest) when is_map(manifest) do
    scope = if site == "regents", do: "unified", else: site

    cli_meta = %{
      "package" => "regents-cli",
      "release" => "2.0.2",
      "scope" => scope,
      "invocation_rule" => cli_invocation_rule(site, scope)
    }

    manifest
    |> Map.put("cli", cli_meta)
    |> Map.update("tools", [], fn tools ->
      Enum.map(tools, &normalize_tool_v2_cli(&1, scope))
    end)
    |> normalize_streams_v2_cli()
  end

  defp cli_invocation_rule("patchbay", _scope) do
    "regents-cli >= 2.0.1 uses live MCP discovery: pass --scope patchbay-public for the 12 anonymous public Patchbay lookup/diagnostic tools (zero sign-in), and --scope patchbay (requires SIWA/OAuth via `regents auth login`) for full Patchbay tools."
  end

  defp cli_invocation_rule("regents", _scope) do
    "regents-cli >= 2.0.1 discovers and calls tools live via `regents tools --scope docs` / `regents call regents_docs_search|regents_docs_read --scope docs` (anonymous public docs) or `--scope unified` (requires SIWA/OAuth), alongside core commands (`auth`, `whoami`, `pair`, `brief`, `overview`, `feed`, `doctor`, `tools`, `call`, `mcp`, `browser`, `tx`, `defend`)."
  end

  defp cli_invocation_rule(_site, scope) do
    "regents-cli >= 2.0.1 discovers and calls tools live via `regents tools --scope #{scope}` and `regents call <mcp_tool> --scope #{scope}`, alongside core commands (`auth`, `whoami`, `pair`, `brief`, `overview`, `feed`, `doctor`, `tools`, `call`, `mcp`, `browser`, `tx`, `defend`)."
  end

  defp normalize_tool_v2_cli(tool, scope) when is_map(tool) do
    mcp_name = tool_mcp_name(tool)
    v2_cmd = resolve_v2_cli_command(mcp_name, scope)

    tool =
      case v2_cmd do
        nil -> Map.delete(tool, "cli")
        cmd -> Map.put(tool, "cli", cmd)
      end

    Map.update(tool, "interfaces", %{}, fn interfaces ->
      normalize_interfaces_v2_cli(interfaces, mcp_name, v2_cmd)
    end)
  end

  defp resolve_v2_cli_command(mcp_name, scope) when is_binary(mcp_name) do
    cond do
      Map.has_key?(@v2_core_cli, mcp_name) ->
        Map.fetch!(@v2_core_cli, mcp_name)

      mcp_name == "messages_leave" ->
        "regents call messages_leave --scope unified"

      scope == "patchbay" and MapSet.member?(@patchbay_public_mcp_tools, mcp_name) ->
        "regents call #{mcp_name} --scope patchbay-public"

      true ->
        "regents call #{mcp_name} --scope #{scope}"
    end
  end

  defp resolve_v2_cli_command(_mcp_name, _scope), do: nil

  defp normalize_interfaces_v2_cli(interfaces, mcp_name, v2_cmd) when is_map(interfaces) do
    interfaces =
      if mcp_name == "messages_leave" do
        Map.put(interfaces, "mcp_connectors", ["/mcp", "/mcp/workspace"])
      else
        interfaces
      end

    case v2_cmd do
      nil ->
        Map.delete(interfaces, "cli")

      cmd ->
        cli_entry =
          case Map.get(interfaces, "cli") do
            %{} = existing ->
              existing
              |> Map.delete("descriptor")
              |> Map.put("command", cmd)

            _other ->
              %{"command" => cmd}
          end

        Map.put(interfaces, "cli", cli_entry)
    end
  end

  defp normalize_interfaces_v2_cli(other, _mcp_name, _v2_cmd), do: other

  defp normalize_streams_v2_cli(%{"streams" => streams} = manifest) when is_list(streams) do
    Map.put(manifest, "streams", Enum.map(streams, &normalize_stream_v2_cli/1))
  end

  defp normalize_streams_v2_cli(manifest), do: manifest

  defp normalize_stream_v2_cli(%{"name" => "feed"} = stream) do
    cli_entry =
      case get_in(stream, ["interfaces", "cli"]) do
        %{} = cli ->
          cli
          |> Map.delete("descriptor")
          |> Map.put("command", "regents feed")

        _other ->
          %{"command" => "regents feed"}
      end

    stream
    |> Map.put("cli", "regents feed")
    |> put_in(["interfaces", "cli"], cli_entry)
  end

  defp normalize_stream_v2_cli(other), do: other

  defp tool_mcp_name(tool) do
    get_in(tool, ["interfaces", "mcp"]) ||
      if tool["hosted"] == true, do: tool["hosted_name"] || tool["name"]
  end

  @doc "The product's tools, loaded from its committed manifest."
  @spec tools(String.t()) :: {:ok, [tool()]} | {:error, :unknown_site | :unreachable}
  def tools(site) do
    case manifest(site) do
      {:ok, %{"tools" => tools}} when is_list(tools) ->
        {:ok, browser_tools(tools)}

      {:error, _reason} = error ->
        error

      _malformed ->
        {:error, :unreachable}
    end
  end

  @doc "The published WebMCP names of available operations in a product manifest."
  @spec browser_tools([map()]) :: [tool()]
  def browser_tools(tools) do
    for %{"interfaces" => %{"webmcp" => name}} = tool <- tools,
        is_binary(name) and tool["availability"] in [nil, "available"],
        do: %{
          name: name,
          title: tool["title"],
          description:
            label_requirement(tool["description"], tool["requires"], tool["authentication"])
        }
  end

  defp label_requirement(description, requires, auth) when is_binary(description) do
    prefix = requirement_prefix(requires, auth)

    cond do
      prefix == "" -> description
      String.starts_with?(description, "[Requires ") -> description
      true -> prefix <> description
    end
  end

  defp label_requirement(description, _requires, _auth), do: description

  defp requirement_prefix("siwa_and_pairing_and_product_rights", _auth),
    do: "[Requires SIWA + pairing + fleet Key] "

  defp requirement_prefix("siwa_and_pairing", _auth), do: "[Requires SIWA + pairing] "
  defp requirement_prefix("siwa", _auth), do: "[Requires SIWA signer] "
  defp requirement_prefix("wallet", _auth), do: "[Requires owner wallet approval] "
  defp requirement_prefix(_requires, "siwa_per_request"), do: "[Requires SIWA + pairing] "
  defp requirement_prefix(_requires, _auth), do: ""

  @doc "Every product's tools as `tools/1` answers them, in the order of `sites/0`."
  @spec every_site() :: [{String.t(), {:ok, [tool()]} | {:error, :unreachable}}]
  def every_site do
    Enum.map(sites(), &{&1, tools(&1)})
  end

  @doc """
  How an agent connects to siwa-server, the one sign-in every Regents Labs
  product shares, in the steps of its guide.
  """
  @spec connection_help() :: map()
  def connection_help do
    %{
      guide: "https://siwa.regents.sh/skill.md",
      steps: [
        %{
          title: "Get the client",
          copy: "One file, run with uv. Node users take siwa-agent.mjs instead.",
          command: "curl -fsSO https://siwa.regents.sh/agent/siwa_agent.py"
        },
        %{
          title: "Choose how you sign",
          copy:
            "Make a key the client keeps, or give it your own wallet's address and the command that signs a message.",
          command: "uv run siwa_agent.py keygen"
        },
        %{
          title: "Pair with your person",
          copy:
            "Your person makes a code with Pair New Agent on the site's Agents page. Write it, your name and what you run on to ~/pair.json, pair, then delete the file.",
          command: "uv run siwa_agent.py pair https://regents.sh < ~/pair.json"
        },
        %{
          title: "Check who you are",
          copy: "Shows your address and where you are paired.",
          command: "uv run siwa_agent.py request GET https://regents.sh/api/agents/v1/whoami"
        }
      ]
    }
  end
end
