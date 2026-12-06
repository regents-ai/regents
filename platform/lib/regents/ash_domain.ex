defmodule Regents.AshDomain do
  @moduledoc """
  Compile-graph helpers for `Ash.Domain` modules.

  `register_resource/1` and `resource_ref/1` expand a resource module alias via
  `Spark.Dsl.Extension.expand_alias_no_require/2` so the domain does not take a
  compile-time alias dependency on the resource module.

  Use `register_resource/1` strictly when the domain declares no inline `define`
  or `define_calculation` entries for that resource (move `code_interface` onto
  the resource and re-export with exact-arity `defdelegate`s on the domain, or
  register bare resources that have no domain code interface). Ash domain
  verifiers still inspect every registered resource in Mix's `after_verify` pass.
  """

  @doc """
  Registers an Ash resource inside a domain's `resources do` block without
  adding a compile-time dependency on the resource module.
  """
  defmacro register_resource(resource_ast) do
    expanded = Spark.Dsl.Extension.expand_alias_no_require(resource_ast, __CALLER__)

    quote do
      resource unquote(expanded)
    end
  end

  @doc """
  Expands a resource module alias without recording a compile-time dependency,
  for use in `AshAi` `tools do` declarations and domain module attributes whose
  resource metadata is resolved at runtime.
  """
  defmacro resource_ref(resource_ast) do
    Spark.Dsl.Extension.expand_alias_no_require(resource_ast, __CALLER__)
  end

  @doc """
  Re-exports exact-arity `code_interface` functions defined on `resource_ast`
  onto the enclosing domain module via runtime `defdelegate/2` calls without
  introducing a compile-time dependency on the resource.

  Accepts `{name, arity}`, `{name, first..last}`, or `{first..last, [names]}`
  entries with literal function-name atoms (zero runtime atom creation).
  """
  defmacro delegate_interface(resource_ast, specs) when is_list(specs) do
    resource = Spark.Dsl.Extension.expand_alias_no_require(resource_ast, __CALLER__)

    for {name, arity} <- expand_delegate_specs(specs) do
      args = Macro.generate_arguments(arity, __MODULE__)

      quote do
        defdelegate unquote(name)(unquote_splicing(args)), to: unquote(resource)
      end
    end
  end

  defp expand_delegate_specs(specs) do
    Enum.flat_map(specs, &expand_delegate_spec/1)
  end

  defp expand_delegate_spec({{:.., _, [first, last]}, names})
       when is_integer(first) and is_integer(last) and is_list(names) do
    for name <- names, is_atom(name), arity <- first..last, do: {name, arity}
  end

  defp expand_delegate_spec({name, {:.., _, [first, last]}})
       when is_atom(name) and is_integer(first) and is_integer(last) do
    for arity <- first..last, do: {name, arity}
  end

  defp expand_delegate_spec({name, arity}) when is_atom(name) and is_integer(arity) do
    [{name, arity}]
  end
end
