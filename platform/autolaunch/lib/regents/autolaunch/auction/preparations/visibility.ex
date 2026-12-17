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

  defp base_only(q, p, nil, base), do: listed(q, p, base)

  defp base_only(q, p, rh, nil),
    do: Ash.Query.filter(q, exists(^p, origin == :site and chain_id != ^rh))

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

  defp home_filters(q, p) do
    args = q.arguments
    {x_path, id_path} = {p ++ [:creator_x_connections], p ++ [:creator_identities]}

    q
    |> filter_chain(p, args.chain)
    |> filter_kind(p, args.kind)
    |> maybe_filter(args.x, fn q ->
      Ash.Query.filter(
        q,
        exists(^x_path, not is_nil(verified_at)) or exists(^id_path, provider == :x)
      )
    end)
    |> maybe_filter(args.ens, &Ash.Query.filter(&1, exists(^id_path, provider == :ens)))
    |> maybe_filter(args.github, &Ash.Query.filter(&1, exists(^id_path, provider == :github)))
  end

  defp maybe_filter(q, true, fun), do: fun.(q)
  defp maybe_filter(q, _, _), do: q

  defp filter_chain(q, _, "all"), do: q

  defp filter_chain(q, p, ch) do
    cid =
      if ch == "base",
        do: Regents.Autolaunch.Lab.chain_id(),
        else: Regents.Autolaunch.Robinhood.Lab.chain_id()

    if p == [],
      do: Ash.Query.filter(q, chain_id == ^cid),
      else: Ash.Query.filter(q, exists(^p, chain_id == ^cid))
  end

  defp filter_kind(q, _, "all"), do: q

  defp filter_kind(q, p, k) do
    kind = if k == "revstake", do: :agent, else: :stocks

    if p == [],
      do: Ash.Query.filter(q, kind == ^kind),
      else: Ash.Query.filter(q, exists(^p, kind == ^kind))
  end
end
