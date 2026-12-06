defmodule RegentsWeb.Account.PrivyPair do
  @moduledoc """
  The sign-in a signed-in read carries: a Privy access token in
  `Authorization: Bearer …` and a Privy identity token in `Privy-Id-Token`,
  verified together. An optional `X-Privy-User-Id` must name the same person.
  """

  import Plug.Conn, only: [get_req_header: 2]

  @max_token_bytes 32_768

  def verify(conn) do
    with {:ok, %{access: access, identity: identity} = pair} <- RegentPrivy.Proof.pair(conn),
         true <-
           byte_size(access) in 1..@max_token_bytes and
             byte_size(identity) in 1..@max_token_bytes,
         {:ok, actor} <-
           RegentPrivy.Session.verify(pair, Application.get_env(:regents, :privy, [])),
         true <- get_req_header(conn, "x-privy-user-id") in [[], [actor.privy_user_id]] do
      {:ok, actor}
    else
      {:error, {:configuration, _}} -> {:error, :unconfigured}
      {:error, {_stage, :invalid_verification_key}} -> {:error, :unconfigured}
      _ -> {:error, :unauthenticated}
    end
  end
end
