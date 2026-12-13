defmodule Mix.Tasks.Regents.VerifyContracts.AgentParity do
  @moduledoc "Checks the served skills, API operation identities and core agent entry points."
  use Boundary, classify_to: Mix.Tasks.Regents.VerifyContracts

  alias RegentsWeb.{AgentTools, Endpoint}

  @verbs ~w(get put post delete options head patch trace)
  @products ~w(autolaunch keyfleet patchbay regents techtree)

  def check(json, yaml, cli, manifest, index) do
    {:ok, _} = Application.ensure_all_started(:yamerl)
    %{"format" => "regents.commands.v1", "commands" => commands} = json!(cli)
    tools = Map.fetch!(manifest, "tools")
    json_ops = operations(json!(json))
    yaml_ops = operations(YamlElixir.read_from_file!(yaml))

    contract_copy = Path.join("contracts", Path.basename(yaml))

    copy_errors =
      if File.read!(yaml) == File.read!(contract_copy),
        do: [],
        else: ["Served and contract OpenAPI YAML differ"]

    copy_errors ++
      check_browser_handlers(tools, File.read!("assets/js/public_tools.ts")) ++
      compare_operations(json_ops, yaml_ops) ++
      check_cli(commands, tools, json_ops) ++ check_tools(commands, tools) ++ check_skills(index)
  end

  def check_browser_handlers(tools, source) do
    # Public reads dispatch through the requests object. Signed tools use the shared signer.
    registry = Regex.named_captures(~r/^const requests:[^\n]+ = \{\n(?<table>.*?)^\}/ms, source)
    table = registry["table"] || ""

    handlers =
      Regex.scan(~r/^  ([a-z][a-z0-9_]*): (?:\([^)]*\)|\w+) =>/m, table, capture: :all_but_first)
      |> MapSet.new(&hd/1)

    for %{"requires" => "none", "name" => name} <- tools,
        name not in handlers,
        do: "Public browser tool #{name} has no request handler"
  end

  defp json!(path), do: path |> File.read!() |> Jason.decode!()

  def operations(document) do
    for {path, methods} <- Map.fetch!(document, "paths"),
        {method, spec} <- methods,
        method in @verbs do
      {spec["operationId"], String.upcase(method), path}
    end
  end

  def compare_operations(json, yaml) do
    invalid =
      for {nil, method, path} <- json ++ yaml, do: "Missing operationId at #{method} #{path}"

    duplicates =
      for {format, operations} <- [{"JSON", json}, {"YAML", yaml}],
          {id, count} <- Enum.frequencies_by(operations, &elem(&1, 0)),
          count > 1,
          do: "#{format} repeats operationId #{id}"

    drift =
      for {format, missing} <- [{"YAML", json -- yaml}, {"JSON", yaml -- json}],
          {id, method, path} <- missing,
          do: "#{format} lacks #{id} at #{method} #{path}"

    invalid ++ duplicates ++ drift
  end

  defp check_cli(commands, tools, operations) do
    ops = MapSet.new(operations)
    names = MapSet.new(tools, & &1["name"])

    Enum.flat_map(commands, fn command ->
      operation = {command["operation_id"], command["method"], command["path"]}
      webmcp = command["webmcp"]

      for {ok?, error} <- [
            {MapSet.member?(ops, operation), "operation #{inspect(operation)}"},
            {(is_nil(webmcp) and command["command"] == "site-tools show <site>") or
               webmcp in names, "WebMCP tool #{webmcp}"}
          ],
          not ok?,
          do: "#{command["command"]} has no matching #{error}"
    end)
  end

  def check_tools(commands, tools) do
    hosted =
      for domain <- Application.fetch_env!(:regents, :ash_domains),
          AshAi in Spark.extensions(domain),
          tool <- AshAi.Info.tools(domain),
          name = Atom.to_string(tool.name),
          domain == AgentTools or String.starts_with?(name, "regents_"),
          into: MapSet.new(),
          do: name

    manifest_names = MapSet.new(tools, & &1["name"])

    missing =
      for name <- MapSet.difference(hosted, manifest_names),
          do: "Core hosted tool #{name} missing from browser manifest"

    missing ++
      Enum.flat_map(tools, fn tool ->
        name = tool["name"]
        cli = get_in(tool, ["interfaces", "cli", "command"])
        mcp = get_in(tool, ["interfaces", "mcp"])

        command = Enum.find(commands, &matches_cli?(&1, cli, name))

        for {ok?, error} <- [
              {mcp == name and name in hosted, "hosted MCP tool"},
              {get_in(tool, ["interfaces", "webmcp"]) == name, "browser name"},
              {command && contract_matches?(command, tool),
               "CLI invocation #{inspect(cli)} and HTTP contract"}
            ],
            !ok?,
            do: "#{name} has no matching #{error}"
      end)
  end

  defp matches_cli?(%{"command" => "site-tools show <site>"}, "site-tools show " <> site, name) do
    name == "list_#{site}_webmcp_tools" or {site, name} == {"siwa", "get_siwa_connection_help"}
  end

  defp matches_cli?(command, invocation, name),
    do: command["command"] == invocation and command["webmcp"] == name

  @authority %{"none" => "public", "siwa" => "signed_agent", "siwa_and_pairing" => "paired_agent"}

  defp contract_matches?(command, tool) do
    authority = Map.fetch!(@authority, tool["requires"])

    cli_matches? =
      tool["cli"] == command["command"] or
        (is_nil(tool["cli"]) and command["webmcp"] == tool["name"])

    cli_matches? and
      command["effect"] == tool["effect"] and command["authority"] == authority and
      tool["operation_id"] in [nil, command["operation_id"]] and
      get_in(tool, ["interfaces", "http"]) == tool["route"] and same_route?(command, tool)
  end

  # The browser reads negotiated Markdown, while the CLI fetches the JSON page envelope.
  defp same_route?(%{"operation_id" => "getPublicPage"}, %{"name" => "regents_about"} = tool) do
    pages = get_in(tool, ["input_schema", "properties", "page", "enum"])
    Enum.sort(pages) == RegentsWeb.PublicPagesController.page_names()
  end

  defp same_route?(%{"path" => path, "method" => method}, tool) do
    command = get_in(tool, ["interfaces", "cli", "command"])

    path =
      case command do
        "site-tools show " <> site -> String.replace(path, "{site}", site)
        _ -> path
      end

    tool["route"] == method <> " " <> path
  end

  def check_skills(%{"skills" => skills}) do
    names = Enum.sort(Enum.map(skills, & &1["name"]))
    coverage = if names == @products, do: [], else: ["Skill index names: #{inspect(names)}"]

    coverage ++
      Enum.flat_map(skills, fn skill ->
        name = skill["name"]
        path = if name == "regents", do: "/skill.md", else: "/#{name}/skill.md"
        url = URI.parse(skill["url"])
        paths = Enum.uniq([path, url.path])

        cond do
          name not in @products or url.host != URI.parse(Endpoint.url()).host ->
            ["Unexpected skill URL for #{name}"]

          Enum.all?(paths, &matching_body?(&1, skill["digest"])) ->
            []

          true ->
            ["Skill digest differs from served bytes for #{name}"]
        end
      end)
  end

  defp matching_body?(path, digest) do
    n = System.unique_integer([:positive])
    ip = {10, 249, rem(div(n, 250), 250), rem(n, 250) + 1}

    conn =
      %{Plug.Test.conn(:get, path) | remote_ip: ip}
      |> Endpoint.call(Endpoint.init([]))

    markdown? =
      Plug.Conn.get_resp_header(conn, "content-type")
      |> Enum.any?(&String.starts_with?(&1, "text/markdown"))

    hash = :crypto.hash(:sha256, conn.resp_body) |> Base.encode16(case: :lower)
    conn.status == 200 and markdown? and digest == "sha256:" <> hash
  end
end
