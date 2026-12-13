defmodule Regents.Techtree.Factory.Order.X402AutoRelease do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @skills_x402 "skills-pilot-x402-v1"

  @impl true
  def describe(_opts), do: "the system actor auto-releasing a skills-pilot-x402-v1 order"

  @impl true
  def match?(
        %{__struct__: Regents.Account.Actors.System, role: :system},
        %{changeset: %{data: %{__struct__: Regents.Techtree.Factory.Order, offer: @skills_x402}}},
        _opts
      ),
      do: true

  def match?(_actor, _context, _opts), do: false
end
