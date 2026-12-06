defmodule RegentsWeb.Autolaunch.RobinhoodTokenLive do
  @moduledoc false

  alias RegentsWeb.Autolaunch.TokenLive

  def quote_swap(assigns), do: TokenLive.quote_swap(Map.put(assigns, :chain, :robinhood))
end
