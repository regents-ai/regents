defmodule Regents.Autolaunch.ReadFailure do
  @moduledoc false
  require Logger
  alias Regents.Autolaunch.{ReadFailedError, UnavailableError}

  @connection_codes ~w(08000 08001 08003 08004 08006 08007 08P01 57P01 57P02 57P03)
  @lost_banners ["** (DBConnection.ConnectionError) "] ++
                  for(
                    s <- ~w(ERROR FATAL PANIC),
                    c <- @connection_codes,
                    do: "** (Postgrex.Error) #{s} #{c} "
                  )

  def raise!(what, error),
    do:
      raise(if(log(what, error) == :connection_lost, do: UnavailableError, else: ReadFailedError))

  def log(what, error) do
    kind = if lost_connection?(error), do: :connection_lost, else: :failed

    Logger.log(
      if(kind == :connection_lost, do: :warning, else: :error),
      "#{what} #{kind}: #{named(error)}"
    )

    kind
  end

  def named(%Postgrex.Error{postgres: %{pg_code: code}}), do: "Postgrex.Error #{code}"
  def named(%{errors: errors}) when is_list(errors), do: Enum.map_join(errors, ", ", &named/1)
  def named(%struct{}), do: inspect(struct)
  def named(reason) when is_atom(reason), do: Atom.to_string(reason)
  def named(_), do: "unnamed"
  def lost_connection?(%DBConnection.ConnectionError{}), do: true
  def lost_connection?(%Postgrex.Error{postgres: %{pg_code: code}}), do: code in @connection_codes

  def lost_connection?(%Ash.Error.Unknown.UnknownError{error: text}) when is_binary(text),
    do: String.starts_with?(text, @lost_banners)

  def lost_connection?(%{errors: errors}) when is_list(errors),
    do: Enum.any?(errors, &lost_connection?/1)

  def lost_connection?(_), do: false
end

defmodule Regents.Autolaunch.ReadFailedError do
  @moduledoc false
  defexception message: "the record at this address could not be read", plug_status: 500
end

defmodule Regents.Autolaunch.UnavailableError do
  @moduledoc false
  defexception message: "the record at this address could not be read just now", plug_status: 503
end
