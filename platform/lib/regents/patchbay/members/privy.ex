defmodule Regents.Patchbay.Members.Privy do
  @moduledoc "Configured Privy application metadata for Patchbay members."

  @doc "The configured public Privy application identifier."
  def app_id do
    case Application.get_env(:regents, :privy, [])[:app_id] do
      value when is_binary(value) and value != "" -> value
      _ -> nil
    end
  end
end
