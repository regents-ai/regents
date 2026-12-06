defmodule Regents.Autolaunch.ReadFailedError do
  @moduledoc false
  defexception message: "the record at this address could not be read", plug_status: 500
end
