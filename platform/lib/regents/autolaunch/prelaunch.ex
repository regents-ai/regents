defmodule Regents.Autolaunch.Prelaunch do
  @moduledoc false

  def read_only?, do: not Regents.Autolaunch.LaunchesOpen.open?()
end
