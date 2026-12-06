defmodule Regents.Autolaunch.Checks.Offered do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(opts), do: "the site offers #{inspect(Keyword.fetch!(opts, :feature))}"

  @impl true
  def match?(_actor, _context, opts), do: Keyword.fetch!(opts, :feature).enabled?()
end
