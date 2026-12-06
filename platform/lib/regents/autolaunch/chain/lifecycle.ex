defmodule Regents.Autolaunch.Chain.Lifecycle do
  @moduledoc false
  @states %{0 => :none, 1 => :active, 2 => :graduated, 3 => :failed}
  @type t :: :none | :active | :graduated | :failed

  def fetch(number), do: Map.fetch(@states, number)
  def graduated?(number), do: fetch(number) == {:ok, :graduated}
end
