defmodule Regents.Autolaunch.StoredImage.Resizer do
  @moduledoc false
  use GenServer
  alias Regents.Autolaunch.StoredImage.SizeCache
  alias Vix.Vips.Operation

  @quality 80
  @timeout :timer.seconds(10)

  def start_link(_options) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__, hibernate_after: :timer.seconds(1))
  end

  def webp(key, width, read) do
    deadline = System.monotonic_time(:millisecond) + @timeout
    GenServer.call(__MODULE__, {:webp, key, width, read, deadline}, @timeout)
  catch
    :exit, _reason -> :error
  end

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call({:webp, key, width, read, deadline}, _from, state) do
    if System.monotonic_time(:millisecond) < deadline do
      {:reply, kept_or_made(key, width, read), state}
    else
      {:reply, :error, state}
    end
  end

  defp kept_or_made(key, width, read) do
    case SizeCache.copy(key, width) do
      nil -> made(key, width, read)
      webp -> {:ok, webp}
    end
  end

  defp made(key, width, read) do
    with {:ok, bytes} <- read.(),
         {:ok, image} <-
           Operation.thumbnail_buffer(bytes, width,
             height: width,
             crop: :VIPS_INTERESTING_CENTRE,
             size: :VIPS_SIZE_DOWN
           ),
         {:ok, webp} <-
           Operation.webpsave_buffer(image, Q: @quality, keep: [:VIPS_FOREIGN_KEEP_ICC]) do
      :ok = SizeCache.keep(key, width, webp)
      {:ok, webp}
    else
      _failed -> :error
    end
  end
end
