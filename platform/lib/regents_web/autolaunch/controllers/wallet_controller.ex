defmodule RegentsWeb.Autolaunch.WalletController do
  @moduledoc false
  use RegentsWeb, :controller

  alias Regents.Autolaunch.WalletXray
  alias RegentsWeb.Autolaunch.{ApiError, Refusal}

  def show(conn, %{"address" => address} = params) do
    fresh? = params["fresh"] in ["true", "1", true]

    case WalletXray.scan(address, fresh: fresh?) do
      {:ok, snapshot} ->
        cache_control =
          if fresh? or get_in(snapshot, [:summary, :incomplete_reads]) not in [nil, []] do
            "no-store"
          else
            "public, max-age=15"
          end

        conn
        |> put_resp_header("cache-control", cache_control)
        |> json(%{data: snapshot})

      {:error, reason} ->
        {status, message} = WalletXray.refusal(reason)
        ApiError.answer(conn, {:error, Refusal.new(status, Atom.to_string(reason), message)})
    end
  end

  def revoke_steps(conn, params) do
    actor = conn.assigns[:agent] || conn.assigns[:human] || %{role: :public}

    req = %{
      token: params["token"],
      spender: params["spender"],
      signer: params["signer"]
    }

    case WalletXray.prepare_revoke_for_actor(req, actor) do
      {:ok, prepared} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> json(%{data: prepared})

      {:error, reason} ->
        {status, message} = WalletXray.refusal(reason)
        ApiError.answer(conn, {:error, Refusal.new(status, Atom.to_string(reason), message)})
    end
  end
end
