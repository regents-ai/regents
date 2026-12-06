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
      "info" => %{
        "title" => "Autolaunch agent API",
        "version" => "4.0.0",
        "description" =>
          "Autolaunch public and signed-agent HTTP operations on https://regents.sh (SIWA audience: \"regents\", Base chain_id: 8453). Obtain a SIWA receipt via POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce {\"wallet_address\",\"chain_id\":8453,\"audience\":\"regents\"} -> EIP-191 personal_sign(data.message) -> POST https://siwa.regents.sh/api/shared/siwa/wallet/verify, then sign each protected request with x-siwa-signature / x-siwa-signature-input (sig1 covering \"@method\" \"@path\" \"@authority\" \"x-siwa-receipt\" \"x-key-id\" \"x-timestamp\" \"x-agent-wallet-address\" \"x-agent-chain-id\", plus \"content-digest\" when a body is present). Local security repair (`regents defend recipes|run|preview|reproduce`) runs strictly offline in regents-cli with no HTTP endpoint."
      },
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
