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

  @siwa_header_parameters %{
    "SiwaReceipt" => %{
      "name" => "x-siwa-receipt",
      "in" => "header",
      "required" => true,
      "description" =>
        "SIWA session receipt from POST https://siwa.regents.sh/api/shared/siwa/wallet/verify for audience regents.",
      "schema" => %{"type" => "string"}
    },
    "SiwaKeyId" => %{
      "name" => "x-key-id",
      "in" => "header",
      "required" => true,
      "description" => "SIWA key identifier returned alongside the receipt.",
      "schema" => %{"type" => "string"}
    },
    "SiwaTimestamp" => %{
      "name" => "x-timestamp",
      "in" => "header",
      "required" => true,
      "description" => "Current Unix timestamp in seconds.",
      "schema" => %{"type" => "string"}
    },
    "SiwaAgentWallet" => %{
      "name" => "x-agent-wallet-address",
      "in" => "header",
      "required" => true,
      "description" => "Lowercase 0x40-hex signing agent wallet address.",
      "schema" => %{"type" => "string", "pattern" => "^0x[0-9a-f]{40}$"}
    },
    "SiwaAgentChainId" => %{
      "name" => "x-agent-chain-id",
      "in" => "header",
      "required" => true,
      "description" => "Signing chain id (8453 for Base).",
      "schema" => %{"type" => "string", "const" => "8453"}
    },
    "HttpSignatureInput" => %{
      "name" => "x-siwa-signature-input",
      "in" => "header",
      "required" => true,
      "description" =>
        "RFC 9421 Signature-Input value for label sig1 covering exact components in order.",
      "schema" => %{"type" => "string"}
    },
    "HttpSignature" => %{
      "name" => "x-siwa-signature",
      "in" => "header",
      "required" => true,
      "description" => "RFC 9421 Signature value for label sig1.",
      "schema" => %{"type" => "string"}
    },
    "ContentDigest" => %{
      "name" => "Content-Digest",
      "in" => "header",
      "required" => true,
      "description" =>
        "RFC 9530 sha-256 digest of the exact raw request body (sha-256=:<base64>:).",
      "schema" => %{"type" => "string"}
    }
  }

  @siwa_param_order [
    "SiwaReceipt",
    "SiwaKeyId",
    "SiwaTimestamp",
    "SiwaAgentWallet",
    "SiwaAgentChainId",
    "HttpSignatureInput",
    "HttpSignature"
  ]

  def document do
    pairing = %{"route" => "POST /api/agents/v1/pair", "availability" => "available"}
    tools = [pairing | ToolManifest.catalog()["tools"]]

    paths =
      tools
      |> Enum.reduce(@paths, &put_operation/2)
      |> Map.new(fn {path, item} -> {path, attach_siwa_parameters(item)} end)

    components =
      Map.update(
        @components,
        "parameters",
        @siwa_header_parameters,
        &Map.merge(@siwa_header_parameters, &1)
      )

    %{
      "openapi" => "3.1.0",
      "info" => %{
        "title" => "Autolaunch agent API",
        "version" => "4.0.0",
        "description" =>
          "Autolaunch public and signed-agent HTTP operations on https://regents.sh (SIWA audience: \"regents\", Base chain_id: 8453). Obtain a SIWA receipt via POST https://siwa.regents.sh/api/shared/siwa/wallet/nonce {\"wallet_address\",\"chain_id\":8453,\"audience\":\"regents\"} -> EIP-191 personal_sign(data.message) -> POST https://siwa.regents.sh/api/shared/siwa/wallet/verify, then sign each protected request with x-siwa-signature / x-siwa-signature-input (sig1 covering \"@method\" \"@path\" \"@authority\" \"x-siwa-receipt\" \"x-key-id\" \"x-timestamp\" \"x-agent-wallet-address\" \"x-agent-chain-id\", plus \"content-digest\" when a body is present). Local security repair (`regents defend recipes|run|preview|reproduce`) runs strictly offline in regents-cli with no HTTP endpoint."
      },
      "servers" => [%{"url" => "https://regents.sh", "description" => "Autolaunch on Regents"}],
      "paths" => paths,
      "components" => components
    }
  end

  defp attach_siwa_parameters(path_item) when is_map(path_item) do
    Map.new(path_item, fn
      {verb, %{} = op} -> {verb, attach_op_siwa_parameters(op)}
      other -> other
    end)
  end

  defp attach_op_siwa_parameters(%{"security" => sec} = op) when is_list(sec) do
    if Enum.any?(sec, &(is_map(&1) and Map.has_key?(&1, "SiwaProof"))) do
      existing = Map.get(op, "parameters", [])
      existing_refs = MapSet.new(existing, & &1["$ref"])
      needed = siwa_param_names(op)

      added =
        for name <- needed,
            ref = "#/components/parameters/" <> name,
            not MapSet.member?(existing_refs, ref),
            do: %{"$ref" => ref}

      Map.put(op, "parameters", existing ++ added)
    else
      op
    end
  end

  defp attach_op_siwa_parameters(op), do: op

  defp siwa_param_names(%{"requestBody" => _}), do: @siwa_param_order ++ ["ContentDigest"]
  defp siwa_param_names(_op), do: @siwa_param_order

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
