defmodule Regents.Autolaunch.StoredImage.SizeCache do
  @moduledoc false
  use Nebulex.Cache, otp_app: :regents, adapter: Nebulex.Adapters.Local

  def copy(key, width), do: get!({key, width})
  def keep(key, width, webp), do: put!({key, width}, webp)
end
