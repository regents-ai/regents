defmodule Regents.Autolaunch.UnavailableError do
  @moduledoc false
  defexception message: "the record at this address could not be read just now", plug_status: 503
end
