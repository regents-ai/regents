defmodule Regents.Autolaunch.ShareVideoRequest.Actions.Room do
  @moduledoc false
  use Ash.Resource.Actions.Implementation
  require Ash.Query
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.ShareVideoRequest

  @impl true
  def run(input, _opts, _context) do
    held =
      ShareVideoRequest
      |> Ash.Query.filter(not is_nil(mp4))
      |> Ash.sum!(:size, actor: %System{})

    {:ok, (held || 0) < input.arguments.bytes}
  end
end
