defmodule Mix.Tasks.Regents.Codegen do
  @moduledoc """
  `mix ash.codegen`, once for regents.sh's own domains and once for each folded
  product with tables of its own (`Regents.Products.schemas/0`), so each keeps
  its migrations and snapshots in its own folders (`priv/repo/` and
  the product’s own priv directory). Takes
  `ash.codegen`'s arguments; `mix ash.codegen` runs this.
  """
  use Boundary, classify_to: Regents.Release

  use Mix.Task

  @shortdoc "Runs ash.codegen for regents.sh and each folded product"

  @impl true
  def run(args) do
    {no_compile?, args} = pop_flag(args, "--no-compile")

    unless no_compile? do
      Mix.Task.run("compile")
    end

    domains = Application.fetch_env!(:regents, :ash_domains)

    products =
      for {product, _schema} <- Regents.Products.schemas() do
        namespace = ["Regents", Macro.camelize(product)]
        {product, Enum.filter(domains, &(Enum.take(Module.split(&1), 2) == namespace))}
      end

    site = domains -- Enum.flat_map(products, &elem(&1, 1))
    run_codegen_once(args ++ ["--domains", Enum.map_join(site, ",", &inspect/1)])

    # An empty `--domains` means every domain, so a product with none yet is skipped.
    for {product, [_ | _] = product_domains} <- products do
      priv = if File.dir?("#{product}/priv"), do: "#{product}/priv", else: "priv/#{product}"

      run_codegen_once(
        args ++
          [
            "--domains",
            Enum.map_join(product_domains, ",", &inspect/1),
            "--migration-path",
            "#{priv}/migrations",
            "--snapshot-path",
            "#{priv}/resource_snapshots"
          ]
      )
    end
  end

  defp run_codegen_once(argv) do
    {name, argv} =
      case argv do
        ["-" <> _ | _] -> {nil, argv}
        [first | rest] -> {String.trim(first), rest}
        [] -> {nil, []}
      end

    argv
    |> Ash.Mix.Tasks.Helpers.extensions!()
    |> Enum.each(&run_extension_codegen(&1, argv, name))
  rescue
    e in Ash.Error.Framework.PendingCodegen ->
      Mix.raise(Exception.message(e) <> "\n\nRun with --dry-run to view pending changes")
  end

  defp run_extension_codegen(extension, argv, name) do
    if function_exported?(extension, :codegen, 1) do
      codegen_argv = if "--name" in argv, do: argv, else: argv ++ ["--name", name]
      extension.codegen(codegen_argv)
    end
  end

  defp pop_flag(args, flag) do
    if flag in args, do: {true, List.delete(args, flag)}, else: {false, args}
  end
end
