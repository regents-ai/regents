defmodule Regents.Autolaunch.ReadFailure do
  @moduledoc false
  require Logger
  alias Regents.Autolaunch.{ReadFailedError, UnavailableError}

  def raise!(what, error) do
    case log(what, error) do
      :connection_lost -> raise UnavailableError
      :failed -> raise ReadFailedError
    end
  end

  def log(what, error) do
    kind = if lost_connection?(error), do: :connection_lost, else: :failed
    Logger.log(level(kind), "#{what} #{kind}: #{named(error)}")
    kind
  end

  defp level(:connection_lost), do: :warning
  defp level(:failed), do: :error
  def named(%Postgrex.Error{postgres: %{pg_code: code}}), do: "Postgrex.Error #{code}"
  def named(%{errors: errors}) when is_list(errors), do: Enum.map_join(errors, ", ", &named/1)
  def named(%struct{}), do: inspect(struct)
  def named(reason) when is_atom(reason), do: Atom.to_string(reason)
  def named(_other), do: "unnamed"

  @connection_codes ~w(08000 08001 08003 08004 08006 08007 08P01 57P01 57P02 57P03)
  @lost_banners ["** (DBConnection.ConnectionError) "] ++
                  for(
                    severity <- ~w(ERROR FATAL PANIC),
                    code <- @connection_codes,
                    do: "** (Postgrex.Error) #{severity} #{code} "
                  )

  def lost_connection?(%DBConnection.ConnectionError{}), do: true

  def lost_connection?(%Postgrex.Error{postgres: %{pg_code: code}}),
    do: code in @connection_codes

  def lost_connection?(%Ash.Error.Unknown.UnknownError{error: text}) when is_binary(text),
    do: String.starts_with?(text, @lost_banners)

  def lost_connection?(%{errors: errors}) when is_list(errors),
    do: Enum.any?(errors, &lost_connection?/1)

  def lost_connection?(_other), do: false
end
