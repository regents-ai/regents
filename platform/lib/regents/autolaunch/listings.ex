defmodule Regents.Autolaunch.Listings do
  @moduledoc false
  @topic "listings"

  def topic, do: @topic
  def subscribe, do: Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
end
