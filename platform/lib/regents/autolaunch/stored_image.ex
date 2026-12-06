defmodule Regents.Autolaunch.StoredImage do
  @moduledoc false
  alias Regents.Autolaunch.StoredImage.{Resizer, SizeCache}

  @lanes ["images", "stock-images"]
  @digest ~r/\A[0-9a-f]{64}\z/
  @widths [96, 160, 320, 640]
  @type key :: {String.t(), String.t(), String.t()}
  @type width :: 96 | 160 | 320 | 640

  def width(name), do: Enum.find_value(@widths, :error, &(name == "#{&1}.webp" && {:ok, &1}))

  def key(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{path: path} when is_binary(path) ->
        case String.split(path, "/", trim: true) do
          ["autolaunch", lane, id, digest | _] -> key(lane, id, digest)
          [lane, id, digest | _] -> key(lane, id, digest)
          _other -> :error
        end

      _other ->
        :error
    end
  end

  def key(lane, id, digest) when lane in @lanes do
    with {:ok, id} <- Ecto.UUID.cast(id),
         true <- Regex.match?(@digest, digest) do
      {:ok, {lane, id, digest}}
    else
      _other -> :error
    end
  end

  def key(_lane, _id, _digest), do: :error

  def original({lane, id, digest}) do
    case read(lane, id, digest) do
      {:ok, %{content_type: type, bytes: bytes}} -> {:ok, %{content_type: type, bytes: bytes}}
      _missing -> :error
    end
  end

  def sized_bytes({_lane, _id, _digest} = key, width) when width in @widths do
    case SizeCache.copy(key, width) do
      nil -> Resizer.webp(key, width, fn -> stored_bytes(key) end)
      webp -> {:ok, webp}
    end
  end

  defp stored_bytes(key) do
    with {:ok, %{bytes: bytes}} <- original(key), do: {:ok, bytes}
  end

  defp read("images", id, digest),
    do: Regents.Autolaunch.get_public_launch_draft_image(id, digest, actor: nil)

  defp read("stock-images", id, digest),
    do: Regents.Autolaunch.get_public_stock_launch_draft_image(id, digest, actor: nil)

  def sized(url, width) when is_binary(url) and is_integer(width) do
    case key(url) do
      {:ok, {lane, id, digest}} -> sized_path(lane, id, digest, width)
      :error -> url
    end
  end

  def sized(url, _width), do: url

  def choices(url) when is_binary(url) do
    case key(url) do
      {:ok, {lane, id, digest}} ->
        Enum.map_join(@widths, ", ", fn w -> "#{sized_path(lane, id, digest, w)} #{w}w" end)

      :error ->
        nil
    end
  end

  def choices(_url), do: nil

  def bytes(url) when is_binary(url) do
    with {:ok, key} <- key(url),
         {:ok, %{bytes: bytes}} <- original(key) do
      {:ok, bytes}
    else
      _other -> :error
    end
  end

  def bytes(_url), do: :error

  defp sized_path(lane, id, digest, width),
    do: "/autolaunch/#{lane}/#{id}/#{digest}/#{width}.webp"
end
