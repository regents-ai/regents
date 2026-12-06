defmodule RegentsWeb.Autolaunch.OpenApi do
  @moduledoc false
  alias RegentsWeb.Autolaunch.ToolManifest

  @directory Application.app_dir(:regents, "priv/autolaunch/contracts")
  @files Path.wildcard(Path.join(@directory, "*.openapiv3.yaml"))
  for file <- @files, do: @external_resource(file)
  @specs Enum.map(@files, &YamlElixir.read_from_file!/1)

  merge_sections = fn group ->
    Enum.reduce(@specs, %{}, fn spec, acc ->
      Map.merge(acc, Map.get(spec, group, %{}), fn _section, left, right ->
        Map.merge(left, right, fn
          _key, same, same -> same
          key, _old, _new -> raise "Conflicting Autolaunch OpenAPI #{group} entry #{key}"
        end)
      end)
    end)
  end

  @paths merge_sections.("paths")
  @components merge_sections.("components")

  @documents Map.take(
               @paths,
               ~w(/autolaunch/feed.xml /api/v1/autolaunch/feed.json /api/v1/autolaunch/stream /autolaunch/automations/{slug})
             )

  def document do
    pairing = %{"route" => "POST /api/agents/v1/pair", "availability" => "available"}
    tools = [pairing | ToolManifest.catalog()["tools"]]

    %{
      "openapi" => "3.1.0",
      "info" => %{"title" => "Autolaunch agent API", "version" => "4.0.0"},
      "paths" => Enum.reduce(tools, @documents, &put_operation/2),
      "components" => @components
    }
  end

  defp put_operation(tool, paths) do
    [method, path] = String.split(tool["route"], " ", parts: 2)
    verb = String.downcase(method)

    operation =
      @paths
      |> Map.fetch!(path)
      |> Map.fetch!(verb)
      |> Map.put("x-availability", tool["availability"])

    Map.update(paths, path, %{verb => operation}, &Map.put(&1, verb, operation))
  end
end
