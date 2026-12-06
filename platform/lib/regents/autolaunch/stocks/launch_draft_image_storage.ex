defmodule Regents.Autolaunch.Stocks.LaunchDraftImageStorage do
  @moduledoc false

  alias Regents.Autolaunch.LaunchDraftImageStorage

  defdelegate store_and_attach(draft, bytes, declared_type, original_filename, actor),
    to: LaunchDraftImageStorage

  defdelegate public_url(image), to: LaunchDraftImageStorage
end
