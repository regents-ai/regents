defmodule RegentsWeb.Autolaunch.ShareVideo do
  @moduledoc false

  require Ash.Query
  require Logger

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{ReadFailure, ShareVideoRequest}
  alias RegentsWeb.Autolaunch.Paths
  alias RegentsWeb.Autolaunch.ShareCard.Draw

  @remake_s 3 * 3600
  @failed_ms 30_000

  @spec url(struct(), String.t() | nil, DateTime.t()) :: String.t()
  def url(%{state: :graduated} = a, nil, now), do: token_url(a, now)
  def url(%{state: :graduated} = a, wallet, now), do: wallet_url(a, wallet, now)
  def url(a, nil, now), do: Paths.auction_video_url(a, Draw.bucket(now))
  def url(a, w, now), do: Paths.auction_wallet_video_url(a, String.downcase(w), Draw.bucket(now))

  @spec token_url(struct(), DateTime.t()) :: String.t()
  def token_url(a, now), do: Paths.token_video_url(a, Draw.bucket(now))

  @spec wallet_url(struct(), String.t(), DateTime.t()) :: String.t()
  def wallet_url(a, w, now), do: Paths.wallet_video_url(a, String.downcase(w), Draw.bucket(now))

  @spec market_url(:covered_calls | :exposure, String.t(), String.t() | nil, DateTime.t()) ::
          String.t()
  def market_url(kind, subject, wallet, now),
    do: Paths.market_video_url(kind, subject, wallet && String.downcase(wallet), Draw.bucket(now))

  @spec fetch(struct(), :token | :auction, String.t() | nil, integer() | nil, DateTime.t()) ::
          {:ok, binary()}
          | {:waiting, non_neg_integer()}
          | {:error,
             :daily_limit | :render_failed | :invalid_request | :connection_lost | :failed}
  def fetch(auction, phase, wallet, account, now),
    do:
      guarded(fn ->
        answer(%{kind: phase, id: auction.id, auction_id: auction.id}, wallet, account, now)
      end)

  @spec fetch_market(
          :covered_calls | :exposure,
          String.t(),
          String.t() | nil,
          integer() | nil,
          DateTime.t()
        ) ::
          {:ok, binary()}
          | {:waiting, non_neg_integer()}
          | {:error,
             :daily_limit | :render_failed | :invalid_request | :connection_lost | :failed}
  def fetch_market(kind, subject, wallet, account, now) when kind in [:covered_calls, :exposure],
    do:
      guarded(fn ->
        answer(%{kind: kind, id: subject, subject: subject}, wallet, account, now)
      end)

  defp guarded(fun) do
    fun.()
  rescue
    error in [Ash.Error.Unknown, DBConnection.ConnectionError, Postgrex.Error] ->
      {:error, failure(error)}
  end

  defp answer(target, nil, nil, now) do
    key = Enum.join([target.id, target.kind, Draw.bucket(now)], ":")
    make = fn -> made(target, nil, nil, key, nil) end

    case Regents.Autolaunch.latest_share_video_request(key, actor: %System{}) do
      {:ok, nil} -> make.()
      {:ok, req} -> standing(req, make)
      {:error, error} -> {:error, failure(error)}
    end
  end

  defp answer(target, wallet, account, now) when is_integer(account) do
    wallet = String.downcase(wallet)

    case own(target, account, wallet) do
      {:ok, own} ->
        saved = Enum.find(own, &(&1.state == :ready and &1.stored?))
        key = Enum.join([target.id, target.kind, "account", account, wallet], ":")
        own_standing(own, saved, now, fn -> made(target, wallet, account, key, saved) end)

      {:error, error} ->
        {:error, failure(error)}
    end
  end

  defp own_standing([%{state: :queued} = r | _], _, _, _), do: waiting(r)

  defp own_standing([%{state: :failed} = r | _], saved, now, remake),
    do: failed_lately(r, fn -> kept_or(saved, now, remake) end)

  defp own_standing(_, saved, now, remake), do: kept_or(saved, now, remake)

  defp standing(%{state: :ready, stored?: true} = r, _), do: video(r)
  defp standing(%{state: :ready}, make), do: make.()
  defp standing(%{state: :queued} = r, _), do: waiting(r)
  defp standing(%{state: :failed} = r, make), do: failed_lately(r, make)

  defp kept_or(nil, _, remake), do: remake.()

  defp kept_or(saved, now, remake),
    do: if(DateTime.diff(now, saved.inserted_at) < @remake_s, do: video(saved), else: remake.())

  defp failed_lately(r, make) do
    if DateTime.diff(DateTime.utc_now(), r.updated_at, :millisecond) < @failed_ms,
      do: {:error, :render_failed},
      else: make.()
  end

  defp made(target, wallet, account, key, saved) do
    params = %{
      key: key,
      kind: target.kind,
      auction_id: target[:auction_id],
      subject: target[:subject],
      human_account_id: account,
      wallet: wallet
    }

    case Regents.Autolaunch.request_share_video(params, actor: %System{}) do
      {:ok, req} ->
        waiting(req)

      {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Invalid.Unavailable{reason: :daily_limit}]}} ->
        if saved, do: video(saved), else: {:error, :daily_limit}

      {:error, error} ->
        {:error, failure(error)}
    end
  end

  defp video(req) do
    case Regents.Autolaunch.share_video_mp4(req.id, actor: %System{}) do
      {:ok, %{saved: true, mp4: mp4}} ->
        {:ok, mp4}

      {:ok, %{mp4: nil}} ->
        {:waiting, 0}

      {:ok, %{mp4: mp4} = unsaved} ->
        case Regents.Autolaunch.hand_over_share_video(unsaved, actor: %System{}) do
          {:ok, _} -> {:ok, mp4}
          {:error, error} -> {:error, failure(error)}
        end

      {:error, error} ->
        {:error, failure(error)}
    end
  end

  defp waiting(req) do
    ShareVideoRequest
    |> Ash.Query.for_read(:queued, %{}, actor: %System{})
    |> Ash.Query.filter(inserted_at < ^req.inserted_at)
    |> Ash.count()
    |> case do
      {:ok, ahead} -> {:waiting, ahead}
      {:error, error} -> {:error, failure(error)}
    end
  end

  defp failure(error) do
    kind =
      cond do
        match?(%Ash.Error.Invalid{}, error) -> :invalid_request
        ReadFailure.lost_connection?(error) -> :connection_lost
        true -> :failed
      end

    Logger.log(
      if(kind == :failed, do: :error, else: :warning),
      "share video request #{kind}: #{ReadFailure.named(error)}"
    )

    kind
  end

  defp own(%{auction_id: id, kind: k}, acc, w),
    do: Regents.Autolaunch.own_share_video_requests(acc, id, k, w, actor: %System{})

  defp own(%{subject: s, kind: k}, acc, w),
    do: Regents.Autolaunch.own_market_share_video_requests(acc, s, k, w, actor: %System{})
end
