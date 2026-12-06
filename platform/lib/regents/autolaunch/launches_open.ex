defmodule Regents.Autolaunch.LaunchesOpen do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  def open?, do: Application.get_env(:regents, :prelaunch_read_only, true) == false
  @impl true
  def describe(_), do: "the site has left prelaunch read-only mode"
  @impl true
  def match?(_, _, _), do: open?()
end

defmodule Regents.Autolaunch.Prelaunch do
  @moduledoc false
  def read_only?, do: not Regents.Autolaunch.LaunchesOpen.open?()
end

defmodule Regents.Autolaunch.Listings do
  @moduledoc false
  @topic "listings"
  def topic, do: @topic
  def subscribe, do: Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
end

defmodule Regents.Autolaunch.Checks.Offered do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(opts), do: "the site offers #{inspect(Keyword.fetch!(opts, :feature))}"
  @impl true
  def match?(_, _, opts), do: Keyword.fetch!(opts, :feature).enabled?()
end
