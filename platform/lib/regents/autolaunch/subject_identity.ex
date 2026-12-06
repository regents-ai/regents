defmodule Regents.Autolaunch.SubjectIdentity do
  @moduledoc false
  @pattern ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/

  def constraints, do: [min_length: 1, max_length: 128, trim?: false, match: @pattern]
end
