defmodule RegentsWeb.Autolaunch.Refusal do
  @moduledoc false
  use Splode.Error, fields: [:status, :code, :message, :hint], class: :unknown

  def new(status, code, message, hint \\ nil),
    do: exception(status: status, code: code, message: message, hint: hint)

  def message(%{code: code, message: message}), do: "#{code}: #{message}"
end
