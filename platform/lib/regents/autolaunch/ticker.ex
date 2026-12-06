defmodule Regents.Autolaunch.Ticker do
  @moduledoc false
  @complete ~r/\A[A-Z0-9]{1,10}\z/
  @partial ~r/\A[A-Z0-9]{0,10}\z/

  def hint, do: "Use capital letters and numbers, up to 10"
  def complete?(symbol), do: is_binary(symbol) and symbol =~ @complete
  def partial?(symbol), do: is_binary(symbol) and symbol =~ @partial

  def taken?(symbol) do
    complete?(symbol) and
      match?(
        {:ok, [_ | _]},
        Regents.Autolaunch.list_path_peers([String.downcase(symbol)], actor: nil)
      )
  end
end
