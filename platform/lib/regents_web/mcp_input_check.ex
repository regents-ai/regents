defmodule RegentsWeb.McpInputCheck do
  @moduledoc "Check hosted tool arguments before execution and return the owning product's refusal."
  alias RegentsWeb.{Autolaunch, Keyfleet, McpInputHints, Patchbay, Techtree}

  @autolaunch [
    Autolaunch.AgentTools,
    Regents.Autolaunch,
    Regents.Autolaunch.CoveredCalls,
    Regents.Autolaunch.Options,
    Regents.Autolaunch.Earn
  ]

  def check(%AshAi.Tool{domain: domain} = tool, arguments, context)
      when domain in [Keyfleet.AgentTools, Regents.Keyfleet.Graph] do
    Keyfleet.ToolErrors.check_input(tool, arguments, context)
  end

  def check(
        %AshAi.Tool{resource: resource, action: %{name: action, arguments: fields}} = tool,
        arguments,
        context
      ) do
    research? =
      resource == Autolaunch.AgentTools.Market and action in [:strategy_plan, :trade_spreads]

    with {:ok, input, normalized} <- input(tool, arguments, fields),
         true <- valid_fields?(input, fields, research?),
         %{valid?: true} <-
           Ash.ActionInput.for_action(resource, action, input, actor: context[:actor]) do
      {:ok, normalized}
    else
      _ -> {:error, refusal(tool, arguments)}
    end
  end

  defp input(_tool, %{"input" => %{} = input} = args, _fields) when map_size(args) == 1,
    do: {:ok, input, args}

  defp input(_tool, %{} = args, _fields) when map_size(args) == 0,
    do: {:ok, %{}, args}

  defp input(%AshAi.Tool{domain: Techtree.AgentTools}, %{} = args, fields)
       when fields != [] and not is_map_key(args, "input") do
    {:ok, args, %{"input" => args}}
  end

  defp input(_tool, _args, _fields), do: :error

  @doc false
  def valid_fields?(input, fields, research? \\ false),
    do: Enum.all?(input, &valid_field?(&1, fields, research?))

  defp valid_field?({name, value}, fields, research?) do
    case Enum.find(fields, &(Atom.to_string(&1.name) == name)) do
      nil ->
        false

      field when is_nil(value) ->
        field.allow_nil?

      %{type: Ash.Type.Union} when research? and is_binary(value) ->
        match?({:ok, %{}}, Jason.decode(value))

      %{type: Ash.Type.Union} when research? ->
        is_map(value)

      %{type: Ash.Type.Union, name: :amount} ->
        valid_amount_units?(value)

      field ->
        json_type?(field.type, value)
    end
  end

  defp valid_amount_units?(value) when is_integer(value), do: value >= 1

  defp valid_amount_units?(value) when is_binary(value),
    do: Regex.match?(~r/\A[1-9][0-9]{0,30}\z/, value)

  defp valid_amount_units?(_value), do: false

  defp json_type?(Ash.Type.Integer, value), do: is_integer(value)

  defp json_type?(type, value) when type in [Ash.Type.String, Ash.Type.Atom, Ash.Type.UUID],
    do: is_binary(value)

  defp json_type?(Ash.Type.Boolean, value), do: is_boolean(value)
  defp json_type?(_type, _value), do: true

  defp refusal(%{domain: domain, resource: resource, action: %{name: name}}, args)
       when domain in @autolaunch, do: Autolaunch.ToolErrors.input_refusal(resource, name, args)

  defp refusal(%{action: %{name: :read_offer_campaign}}, _args),
    do:
      invalid(
        "A campaign ID is required.",
        "Use the 0x-prefixed lowercase campaign ID from a paid offer."
      )

  defp refusal(%{action: %{name: :pair_identity}}, _args),
    do: Jason.encode!(%{error: RegentMCPAgents.pairing_input_refusal()})

  defp refusal(%{domain: Regents.Account.Agents}, _args),
    do: Jason.encode!(RegentMCPAgents.Tools.refusal())

  defp refusal(%{action: %{name: :points}}, _args) do
    invalid(
      "The query parameters are invalid.",
      "Check the request against #{RegentsWeb.PublicDocuments.url("/openapi.json")}. An unknown parameter or value is refused. Sending the same request again will not help."
    )
  end

  defp refusal(%{domain: Regents.Messages}, _args), do: invalid_message()
  defp refusal(%{action: %{name: :leave_message}}, _args), do: invalid_message()

  defp refusal(%{domain: Regents.Products.AccountOverview}, _args),
    do: Jason.encode!(RegentMCPAgents.Tools.refusal())

  defp refusal(
         %{
           domain: Techtree.AgentTools,
           resource: resource,
           action: %{name: action, arguments: fields}
         },
         args
       ) do
    detail = techtree_input_hint(resource, action, fields, args)
    invalid("The Techtree tool received invalid input.", detail)
  end

  defp refusal(
         %{
           resource: RegentsWeb.AgentTools.Account,
           action: %{name: :pair, arguments: fields}
         } = tool,
         %{"input" => %{"code" => code, "name" => name, "harness" => harness} = input} = args
       )
       when map_size(args) == 1 and is_binary(code) and is_binary(name) and is_binary(harness) do
    if valid_fields?(input, fields, false) and
         match?({:error, :harness_unknown}, RegentAgents.HTTP.pair_harness(harness)) do
      {_status, message, hint} = RegentAgents.HTTP.error_details("harness_unknown")
      Jason.encode!(%{error: %{code: "harness_unknown", message: message, hint: hint}})
    else
      default_refusal(tool, args)
    end
  end

  defp refusal(%{domain: domain, action: %{name: action}} = tool, args) do
    _ = {domain, action}
    default_refusal(tool, args)
  end

  defp default_refusal(%{domain: domain, action: %{name: action}}, args) do
    product =
      case domain do
        Patchbay.AgentTools -> "Patchbay"
        _ -> "Regents"
      end

    hint =
      if McpInputHints.unwrapped_args?(args) do
        McpInputHints.unwrapped_hint(action, args)
      else
        "Use the inputs in the hosted tool schema for #{action} (pass fields inside {\"input\": {...}}, or {} when all fields are optional)."
      end

    invalid(
      "The #{product} tool received invalid input.",
      hint
    )
  end

  defp techtree_input_hint(resource, action, fields, %{"input" => %{} = input} = args)
       when map_size(args) == 1 do
    allowed_names = Enum.map(fields, &Atom.to_string(&1.name))
    unknown = Map.keys(input) |> Enum.reject(&(&1 in allowed_names)) |> Enum.sort()
    required_missing = missing_required_fields(fields, input)

    cond do
      unknown != [] ->
        ~s[Unsupported field(s) #{McpInputHints.preview_key_list(unknown)} for #{action}. ] <>
          ~s[Allowed fields inside {"input": {...}}: #{Enum.join(allowed_names, ", ")}.]

      required_missing != [] ->
        ~s[Missing required field(s) #{Enum.join(required_missing, ", ")} inside {"input": {...}} for #{action}.]

      true ->
        action_input_error_hint(resource, action, input, allowed_names)
    end
  end

  defp techtree_input_hint(resource, action, fields, %{} = flat)
       when fields != [] and not is_map_key(flat, "input") and map_size(flat) > 0,
       do: techtree_input_hint(resource, action, fields, %{"input" => flat})

  defp techtree_input_hint(_resource, action, fields, _args) do
    allowed_names = Enum.map(fields, &Atom.to_string(&1.name))

    if allowed_names == [] do
      "Pass empty arguments {} for #{action}."
    else
      ~s[Wrap arguments under {"input": {#{Enum.join(allowed_names, ", ")}}} for #{action}.]
    end
  end

  defp missing_required_fields(fields, input) do
    fields
    |> Enum.filter(&required_argument?/1)
    |> Enum.map(&Atom.to_string(&1.name))
    |> Enum.filter(&blank_input_value?(input, &1))
  end

  defp required_argument?(arg), do: not arg.allow_nil? and is_nil(arg.default)
  defp blank_input_value?(input, key), do: Map.get(input, key) in [nil, ""]

  defp action_input_error_hint(resource, action, input, allowed_names) do
    case Ash.ActionInput.for_action(resource, action, input) do
      %{errors: [_ | _] = errors} ->
        msg = Enum.map_join(errors, "; ", &format_action_error/1)

        "Invalid field value for #{action} (#{msg}). Omit optional UUID fields like request_id rather than passing placeholder text."

      _ ->
        ~s[Check field types inside {"input": {...}} for #{action} (allowed: #{Enum.join(allowed_names, ", ")}).]
    end
  end

  defp format_action_error(err) do
    case Map.get(err, :field) do
      nil -> Exception.message(err)
      field -> "#{field}: #{Exception.message(err)}"
    end
  end

  defp invalid_message do
    Jason.encode!(%{
      error: %{
        code: "invalid_input",
        message: "The message fields are invalid.",
        hint: "Check topic, body, reply_to, and operation_id against the tool schema."
      }
    })
  end

  defp invalid(message, hint),
    do: Jason.encode!(%{error: %{code: "invalid_request", message: message, hint: hint}})
end
