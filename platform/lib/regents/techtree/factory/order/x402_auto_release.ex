defmodule Regents.Techtree.Factory.Order.X402AutoRelease do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory.Order

  @impl true
  def describe(_opts), do: "the system actor auto-releasing a skills-pilot-x402-v1 order"

  @impl true
  def match?(%SystemActor{}, %{changeset: %{data: %Order{} = order}}, _opts) do
    Order.skills_x402?(order)
  end

  def match?(_actor, _context, _opts), do: false
end
