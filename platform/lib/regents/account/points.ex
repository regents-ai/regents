defmodule Regents.Account.Points do
  @moduledoc "This site's part in Regent Points: what it offers Points, as it happens."

  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Account.Points.Award)
  end
end
