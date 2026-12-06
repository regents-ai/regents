defmodule Regents.Autolaunch.Earn.SharedTerms do
  @moduledoc false
  require Logger
  alias Regents.Autolaunch.Earn.Chain

  @cache :autolaunch_earn_terms
  @landed_kept_ms :timer.hours(1)

  def cache, do: @cache

  def peek(product_id) when is_binary(product_id) do
    if Process.whereis(@cache) do
      with {:ok, landed} <- landed(product_id),
           {:ok, %{} = terms} <- Cachex.get(@cache, {product_id, landed}) do
        {:ok, terms}
      else
        _ -> :miss
      end
    else
      :miss
    end
  end

  def read(product, lab) do
    case Application.fetch_env!(:regents, :earn_terms_kept_ms) do
      0 -> latest(product, lab)
      kept_ms -> kept(product, lab, kept_ms)
    end
  end

  defp latest(product, lab) do
    with {:ok, terms, nil} <- Chain.read(product, lab, nil), do: {:ok, terms}
  end

  defp kept(product, lab, kept_ms) do
    read = fn ->
      case latest(product, lab) do
        {:ok, terms} -> {:commit, terms, expire: kept_ms}
        error -> {:ignore, error}
      end
    end

    with {:ok, landed} <- landed(product.id) do
      case Cachex.fetch(@cache, {product.id, landed}, read) do
        {kept, terms} when kept in [:ok, :commit] -> {:ok, terms}
        {:ignore, error} -> error
        {:error, _} -> {:error, :chain_unavailable}
      end
    end
  end

  defp landed(id) do
    case Cachex.get(@cache, {:landed, id}) do
      {:ok, landed} -> {:ok, landed || 0}
      {:error, _} -> {:error, :chain_unavailable}
    end
  end

  def changed(id, hash) do
    if mark(id, hash) == :known,
      do: :ok,
      else: Phoenix.PubSub.broadcast(Regents.PubSub, "earn:" <> id, {:earn_changed, id, hash})
  end

  def heard(id, hash) do
    _ = mark(id, hash)
    :ok
  end

  def subscribe(id), do: Phoenix.PubSub.subscribe(Regents.PubSub, "earn:" <> id)

  defp mark(id, hash) do
    marked =
      Cachex.get_and_update(@cache, {:landed, id, hash}, fn
        nil ->
          case Cachex.incr(@cache, {:landed, id}) do
            {:ok, _} -> {:commit, true, expire: @landed_kept_ms}
            {:error, fault} -> {:ignore, {:error, fault}}
          end

        true ->
          {:ignore, true}
      end)

    case marked do
      {:commit, true} -> :new
      {:ignore, true} -> :known
      {:ignore, {:error, fault}} -> fault(id, fault)
      {:error, fault} -> fault(id, fault)
    end
  end

  defp fault(id, fault) do
    Logger.warning(
      "autolaunch earn landed step not counted #{inspect(%{product: id, fault: fault})}"
    )

    :fault
  end
end
