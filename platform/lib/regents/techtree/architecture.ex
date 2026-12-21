defmodule Regents.Techtree.Architecture do
  @moduledoc """
  Ash domain exposing the machine-extracted Techtree + Uplift Factory
  architecture snapshot (`mix xref` + Elixir/Python AST + geometry audit),
  live Techtree telemetry, five guided lane tours (including the
  start-to-finish live Yukon #1 submission), and Markdown/JSON exports.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  @description "Machine-extracted Techtree + Uplift Factory architecture map (mix xref + Elixir/Python AST) across 35 source modules, 0 compile cycles, automated zero-crossing SVG geometry, live Ash telemetry, and 5 guided tours including the start-to-finish live Yukon #1 Lean 4 submission."

  resources do
    register_resource(Regents.Techtree.Architecture.Snapshot)
  end

  delegate_interface(Regents.Techtree.Architecture.Snapshot, [
    {0..1,
     [
       :current,
       :current!,
       :tours,
       :tours!,
       :live_telemetry,
       :live_telemetry!,
       :markdown,
       :markdown!,
       :json,
       :json!
     ]},
    {1..2, [:tour, :tour!]}
  ])

  @doc "SEO and page metadata description for `/techtree/architecture`."
  @spec description() :: String.t()
  def description, do: @description
end
