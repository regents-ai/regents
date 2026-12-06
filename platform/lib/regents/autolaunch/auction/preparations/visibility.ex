defmodule Regents.Autolaunch.Auction.Preparations.Visibility do
  @moduledoc false
  use Ash.Resource.Preparation

  require Ash.Query

  @impl true
  def prepare(%{valid?: false} = query, _opts, _context), do: query

  def prepare(query, opts, _context) do
    path = Keyword.get(opts, :path, [])
    base = Regents.Autolaunch.Stocks.Lab.chain_id()
    rh = Regents.Autolaunch.Robinhood.Lab.chain_id()

    case Keyword.fetch!(opts, :mode) do
      :shown -> shown(query, path)
      :listed -> listed(query, path, base)
      :base_only -> base_only(query, path, rh, base)
      :home_filters -> home_filters(query, path)
    end
  end

  defp shown(q, []), do: Ash.Query.filter(q, not hidden)
  defp shown(q, p), do: Ash.Query.filter(q, exists(^p, not hidden))

  defp listed(q, [], nil), do: Ash.Query.filter(q, origin == :site)

  defp listed(q, [], base),
    do:
      Ash.Query.filter(
        q,
        origin == :site or (origin == :chain and kind == :stocks and chain_id == ^base)
      )

  defp listed(q, p, nil), do: Ash.Query.filter(q, exists(^p, origin == :site))

  defp listed(q, p, base),
    do:
      Ash.Query.filter(
        q,
        exists(
          ^p,
          origin == :site or (origin == :chain and kind == :stocks and chain_id == ^base)
        )
      )

  defp base_only(q, [], rh, base) do
    q =
      if base,
        do:
          Ash.Query.filter(
            q,
            not is_nil(creator_human_account_id) or
              (origin == :chain and kind == :stocks and chain_id == ^base)
          ),
        else: Ash.Query.filter(q, not is_nil(creator_human_account_id))

    if rh, do: Ash.Query.filter(q, chain_id != ^rh), else: q
  end

  defp base_only(q, p, nil, nil), do: Ash.Query.filter(q, exists(^p, origin == :site))

  defp base_only(q, p, rh, nil),
    do: Ash.Query.filter(q, exists(^p, origin == :site and chain_id != ^rh))

  defp base_only(q, p, nil, base),
    do:
      Ash.Query.filter(
        q,
        exists(
          ^p,
          origin == :site or (origin == :chain and kind == :stocks and chain_id == ^base)
        )
      )

  defp base_only(q, p, rh, base),
    do:
      Ash.Query.filter(
        q,
        exists(
          ^p,
          (origin == :site and chain_id != ^rh) or
            (origin == :chain and kind == :stocks and chain_id == ^base)
        )
      )

  defp home_filters(q, []) do
    args = q.arguments

    q
    |> filter_chain([], args.chain)
    |> filter_kind([], args.kind)
    |> then(fn q ->
      if args.x,
        do:
          Ash.Query.filter(
            q,
            exists(creator_x_connections, not is_nil(verified_at)) or
              exists(creator_identities, provider == :x)
          ),
        else: q
    end)
    |> then(
      &if(args.ens,
        do: Ash.Query.filter(&1, exists(creator_identities, provider == :ens)),
        else: &1
      )
    )
    |> then(
      &if(args.github,
        do: Ash.Query.filter(&1, exists(creator_identities, provider == :github)),
        else: &1
      )
    )
  end

  defp home_filters(q, [:auction]) do
    args = q.arguments

    q
    |> filter_chain([:auction], args.chain)
    |> filter_kind([:auction], args.kind)
    |> then(fn q ->
      if args.x,
        do:
          Ash.Query.filter(
            q,
            exists(auction.creator_x_connections, not is_nil(verified_at)) or
              exists(auction.creator_identities, provider == :x)
          ),
        else: q
    end)
    |> then(
      &if(args.ens,
        do: Ash.Query.filter(&1, exists(auction.creator_identities, provider == :ens)),
        else: &1
      )
    )
    |> then(
      &if(args.github,
        do: Ash.Query.filter(&1, exists(auction.creator_identities, provider == :github)),
        else: &1
      )
    )
  end

  defp filter_chain(q, [], "base"),
    do: Ash.Query.filter(q, chain_id == ^Regents.Autolaunch.Lab.chain_id())

  defp filter_chain(q, [], "robinhood"),
    do: Ash.Query.filter(q, chain_id == ^Regents.Autolaunch.Robinhood.Lab.chain_id())

  defp filter_chain(q, [:auction], "base"),
    do: Ash.Query.filter(q, auction.chain_id == ^Regents.Autolaunch.Lab.chain_id())

  defp filter_chain(q, [:auction], "robinhood"),
    do: Ash.Query.filter(q, auction.chain_id == ^Regents.Autolaunch.Robinhood.Lab.chain_id())

  defp filter_chain(q, _, "all"), do: q

  defp filter_kind(q, [], "revstake"), do: Ash.Query.filter(q, kind == :agent)
  defp filter_kind(q, [], "memestock"), do: Ash.Query.filter(q, kind == :stocks)
  defp filter_kind(q, [:auction], "revstake"), do: Ash.Query.filter(q, auction.kind == :agent)
  defp filter_kind(q, [:auction], "memestock"), do: Ash.Query.filter(q, auction.kind == :stocks)
  defp filter_kind(q, _, "all"), do: q
end
