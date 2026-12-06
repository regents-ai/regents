defmodule Regents.Techtree.Factory.Order.Founder do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "the configured pilot founder"

  @impl true
  def match?(%{__struct__: Regents.Account.Actors.Admin} = admin, _context, _opts) do
    Application.fetch_env!(:regents, :policy_adapters).site.pilot_founder?(admin)
  end

  def match?(_actor, _context, _opts), do: false
end
