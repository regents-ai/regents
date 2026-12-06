defmodule Regents.Autolaunch.LaunchesOpen do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  def open?, do: Application.get_env(:regents, :prelaunch_read_only, true) == false

  @impl true
  def describe(_opts), do: "the site has left prelaunch read-only mode"

  @impl true
  def match?(_actor, _context, _opts), do: open?()
end
