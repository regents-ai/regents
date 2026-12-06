defmodule Regents.Autolaunch.StoredImage.SizeCache do
  @moduledoc false
  use Nebulex.Cache, otp_app: :regents, adapter: Nebulex.Adapters.Local
  def copy(key, width), do: get!({key, width})
  def keep(key, width, webp), do: put!({key, width}, webp)
end

defmodule Regents.Autolaunch.StoredImage.Resizer do
  @moduledoc false
  use GenServer
  alias Regents.Autolaunch.StoredImage.SizeCache
  alias Vix.Vips.Operation

  @quality 80
  @timeout :timer.seconds(10)

  def start_link(_),
    do:
      GenServer.start_link(__MODULE__, nil, name: __MODULE__, hibernate_after: :timer.seconds(1))

  def webp(key, width, read) do
    GenServer.call(
      __MODULE__,
      {:webp, key, width, read, System.monotonic_time(:millisecond) + @timeout},
      @timeout
    )
  catch
    :exit, _ -> :error
  end

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call({:webp, key, width, read, deadline}, _, state) do
    reply =
      if System.monotonic_time(:millisecond) < deadline,
        do:
          SizeCache.copy(key, width) |> then(&if(&1, do: {:ok, &1}, else: made(key, width, read))),
        else: :error

    {:reply, reply, state}
  end

  defp made(key, width, read) do
    with {:ok, bytes} <- read.(),
         {:ok, img} <-
           Operation.thumbnail_buffer(bytes, width,
             height: width,
             crop: :VIPS_INTERESTING_CENTRE,
             size: :VIPS_SIZE_DOWN
           ),
         {:ok, webp} <-
           Operation.webpsave_buffer(img, Q: @quality, keep: [:VIPS_FOREIGN_KEEP_ICC]) do
      :ok = SizeCache.keep(key, width, webp)
      {:ok, webp}
    else
      _ -> :error
    end
  end
end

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
      %URI{path: path} when is_binary(path) -> path_key(String.split(path, "/", trim: true))
      _ -> :error
    end
  end

  defp path_key(["autolaunch", lane, id, digest | _]), do: key(lane, id, digest)
  defp path_key([lane, id, digest | _]), do: key(lane, id, digest)
  defp path_key(_), do: :error

  def key(lane, id, digest) when lane in @lanes do
    with {:ok, id} <- Ecto.UUID.cast(id),
         true <- Regex.match?(@digest, digest),
         do: {:ok, {lane, id, digest}},
         else: (_ -> :error)
  end

  def key(_, _, _), do: :error

  def original({lane, id, digest}) do
    case read(lane, id, digest) do
      {:ok, %{content_type: t, bytes: b}} -> {:ok, %{content_type: t, bytes: b}}
      _ -> :error
    end
  end

  def sized_bytes({_, _, _} = k, w) when w in @widths do
    case SizeCache.copy(k, w) do
      nil -> Resizer.webp(k, w, fn -> original_bytes(k) end)
      webp -> {:ok, webp}
    end
  end

  defp original_bytes(k), do: with({:ok, %{bytes: b}} <- original(k), do: {:ok, b})

  def sized(url, w) when is_binary(url) and is_integer(w),
    do:
      case(key(url),
        do: (
          {:ok, {l, id, d}} -> "/autolaunch/#{l}/#{id}/#{d}/#{w}.webp"
          :error -> url
        )
      )

  def sized(url, _), do: url

  def choices(url) when is_binary(url),
    do:
      case(key(url),
        do: (
          {:ok, {l, id, d}} ->
            Enum.map_join(@widths, ", ", &"/autolaunch/#{l}/#{id}/#{d}/#{&1}.webp #{&1}w")

          :error ->
            nil
        )
      )

  def choices(_), do: nil

  def bytes(url) when is_binary(url),
    do:
      with(
        {:ok, k} <- key(url),
        {:ok, %{bytes: b}} <- original(k),
        do: {:ok, b},
        else: (_ -> :error)
      )

  def bytes(_), do: :error

  defp read("images", id, d),
    do: Regents.Autolaunch.get_public_launch_draft_image(id, d, actor: nil)

  defp read("stock-images", id, d),
    do: Regents.Autolaunch.get_public_stock_launch_draft_image(id, d, actor: nil)
end
