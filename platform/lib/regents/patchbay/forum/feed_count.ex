defmodule Regents.Patchbay.Forum.FeedCount do
  @moduledoc """
  How many threads a question list (`Regents.Patchbay.Forum.Feed`) holds
  across all its pages. A count is kept on this machine for a minute under the
  list's filters but its order, which never changes the count, and shared by
  every visitor reading that list, so a busy home page counts its threads at
  most once a minute. A failed count is not kept. A list with words in it is
  not counted: its count would read the search a second time.
  """
  use Nebulex.Cache, otp_app: :regents, adapter: Nebulex.Adapters.Local

  require Ash.Query

  alias Regents.Patchbay.Forum.{Feed, Report, SearchSlots}

  @kept :timer.minutes(1)

  @doc "The list's count as last read, read again when the kept count is more than a minute old."
  @spec count(map(), list()) :: {:ok, non_neg_integer()} | {:error, term()}
  def count(filters, subscriptions \\ []) do
    key = {Map.delete(filters, :sort), followed(filters, subscriptions)}

    case get!(key) do
      nil -> count_and_keep(key, filters, subscriptions)
      count -> {:ok, count}
    end
  end

  @doc "Builds the filtered query for open bounty threads in the priority queue."
  @spec bounties_query(map()) :: Ash.Query.t()
  def bounties_query(filters) do
    Report
    |> Ash.Query.new()
    |> maybe_filter_site(filters.site)
    |> maybe_filter_tool(filters.tool)
    |> maybe_filter_tag(filters.tag)
  end

  @doc "Counts open bounty threads matching `filters` through the priority queue read action."
  @spec count_bounties(map()) :: {:ok, non_neg_integer()} | {:error, term()}
  def count_bounties(filters) do
    filters
    |> bounties_query()
    |> Ash.Query.for_read(:priority_queue)
    |> Ash.count()
  end

  defp maybe_filter_site(query, ""), do: query
  defp maybe_filter_site(query, ref), do: Ash.Query.filter(query, site.origin == ^ref)

  defp maybe_filter_tool(query, ""), do: query
  defp maybe_filter_tool(query, name), do: Ash.Query.filter(query, ^name in tool_names)

  defp maybe_filter_tag(query, ""), do: query
  defp maybe_filter_tag(query, name), do: Ash.Query.filter(query, ^name in topic_tags)

  @doc "The follows a list is read with, in one order."
  def followed(%{scope: "following"}, subscriptions),
    do: subscriptions |> Enum.map(&{&1.scope_kind, &1.scope_id}) |> Enum.sort()

  def followed(_filters, _subscriptions), do: []

  defp count_and_keep(key, filters, subscriptions) do
    query = filters |> Feed.query(subscriptions) |> Ash.Query.for_read(:feed)

    with {:ok, count} <- counted(filters, query) do
      put!(key, count, ttl: @kept)
      {:ok, count}
    end
  end

  defp counted(%{q: ""}, query), do: Ash.count(query)
  defp counted(_filters, query), do: SearchSlots.run(fn -> Ash.count(query) end)
end
