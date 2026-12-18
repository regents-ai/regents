defmodule Mix.Tasks.Regents.Precommit do
  @shortdoc "Runs all platform precommit checks with a single compile and isolated parallel gates"
  @moduledoc """
  Runs every platform precommit gate without weakening or skipping any check:

  1. Compiles once with `--warnings-as-errors` (skipped only when `--no-compile`
     is passed after an upstream `mix compile --warnings-as-errors`).
  2. Runs three fully isolated concurrent lanes with zero Mix build-lock
     contention and zero working-directory (`File.cd!`) races:
     - Lane 1 (isolated BEAM): `Credo.CLI.main(["--strict"])` with project config loaded
     - Lane 2 (isolated BEAM): `Mix.Task.run("sobelow", ["--exit"])` with `SOBELOW_HOME=_build/sobelow`
     - Lane 3 (parent warm BEAM): `format --check-formatted`, `hex.audit`,
       `deps.unlock --check-unused`, `xref graph --label compile-connected --fail-above`,
       `regents.codegen --check --no-compile`, `usage_rules.sync --check`,
       `regents.route_handoff --check`, `regents.verify_contracts --no-compile`
  """
  use Boundary, top_level?: true, check: [out: false]
  use Mix.Task

  # The measured compile-connected baseline; lower it whenever references are removed.
  # Wave 1 + Wave 2 decoupled all leaf policy checks (via :policy_adapters and zero-dep struct
  # matches), set `config :ash, infer_generic_action_reactors?: false`, moved Endpoint/RouteCatalog
  # compile edges to runtime, extracted AgentTools.FeatureEnabled, and moved all Ash.Domain
  # code_interfaces onto their resources with Regents.AshDomain `register_resource/1` +
  # `delegate_interface/2` across every domain (including Autolaunch, CoveredCalls, Earn, Exposure,
  # Patchbay.Forum.Report, Techtree.Factory.Order, Account.SessionAuthority, and A2A), ratcheting
  # compile-connected edges from 279 -> 50 -> 3 (0 cycles; only 3 leaf embedded types remain).
  @xref_ceiling 3

  @credo_expr """
  Code.append_paths(Path.wildcard("_build/dev/lib/*/ebin"))
  Mix.start()
  Mix.Project.in_project(:regents, ".", fn _ ->
    "config/config.exs"
    |> Config.Reader.read!(env: :dev, target: :host)
    |> Application.put_all_env()

    Credo.CLI.main(["--strict"])
  end)
  """

  @sobelow_expr """
  Code.append_paths(Path.wildcard("_build/dev/lib/*/ebin"))
  Mix.start()
  Mix.Project.in_project(:regents, ".", fn _ ->
    Mix.Task.run("sobelow", ["--exit"])
  end)
  """

  @impl Mix.Task
  def run(args) do
    if "--no-compile" in args do
      Mix.Task.run("loadpaths", ["--no-deps-check", "--no-compile"])
    else
      Mix.Task.run("compile", ["--warnings-as-errors"])
    end

    Mix.Local.append_archives()

    credo_task = Task.async(fn -> run_elixir(@credo_expr, []) end)

    sobelow_task =
      Task.async(fn -> run_elixir(@sobelow_expr, [{"SOBELOW_HOME", "_build/sobelow"}]) end)

    warm_result = run_warm_beam_checks()

    results = [
      warm_result,
      {"credo --strict", Task.await(credo_task, :infinity)},
      {"sobelow --exit", Task.await(sobelow_task, :infinity)}
    ]

    failures = for {label, {:error, output}} <- results, do: {label, output}

    case failures do
      [] ->
        Mix.shell().info("All platform precommit checks verified cleanly.")

      problems ->
        Enum.each(problems, fn {label, output} ->
          Mix.shell().error("\n== precommit failure: #{label} ==\n#{output}")
        end)

        Mix.raise("#{length(problems)} precommit check(s) failed")
    end
  end

  defp run_elixir(expr, env) do
    case System.cmd("elixir", ["-e", expr], env: env, stderr_to_stdout: true) do
      {_out, 0} -> :ok
      {out, code} -> {:error, "exited with status #{code}\n#{out}"}
    end
  end

  defp run_warm_beam_checks do
    steps = [
      {"format --check-formatted", "format", ["--check-formatted"]},
      {"hex.audit", "hex.audit", []},
      {"deps.unlock --check-unused", "deps.unlock", ["--check-unused"]},
      {"xref compile-connected", "xref",
       [
         "graph",
         "--label",
         "compile-connected",
         "--fail-above",
         Integer.to_string(@xref_ceiling),
         "--no-compile"
       ]},
      {"ash.codegen --check", "regents.codegen", ["--check", "--no-compile"]},
      {"usage_rules.sync --check", "usage_rules.sync", ["--check"]},
      {"regents.route_handoff --check", "regents.route_handoff", ["--check"]},
      {"regents.verify_contracts", "regents.verify_contracts", ["--no-compile"]}
    ]

    Enum.reduce_while(steps, {"warm-beam checks", :ok}, fn {label, task, task_args}, _acc ->
      try do
        Mix.Task.reenable(task)
        Mix.Task.run(task, task_args)
        {:cont, {"warm-beam checks", :ok}}
      rescue
        error ->
          {:halt, {label, {:error, Exception.message(error)}}}
      end
    end)
  end
end
