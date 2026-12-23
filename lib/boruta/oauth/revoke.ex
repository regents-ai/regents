defmodule Boruta.Oauth.Revoke do
  @moduledoc """
  Access token revocation
  """

  alias Boruta.Oauth.Authorization
  alias Boruta.Oauth.Client
  alias Boruta.Oauth.RevokeRequest
  alias Boruta.Oauth.Token

  @doc """
  Revokes token according to the given `Boruta.Oauth.RevokeRequest`
  ## Examples
      iex> token(%RevokeRequest{
        client_id: "client_id",
        client_secret: "client_secret",
        token: "token"
      })
      :ok
  """
  @spec token(request :: RevokeRequest.t()) ::
          :ok
          | {:error, error :: Boruta.Oauth.Error.t()}
          | {:error, error :: String.t()}
  def token(%RevokeRequest{
        client_id: client_id,
        client_authentication: client_source,
        token: value,
        token_type_hint: token_type_hint
      }) do
    with {:ok, %Client{id: owner_id}} <-
           Authorization.Client.authorize(
             id: client_id,
             source: client_source,
             grant_type: "revoke"
           ) do
      value
      |> find_token(token_type_hint)
      |> revoke_token(owner_id)
    end
  end

  defp find_token(value, "refresh_token") do
    with nil <- Boruta.AccessTokensAdapter.get_by(refresh_token: value) do
      Boruta.AccessTokensAdapter.get_by(value: value)
    end
  end

  defp find_token(value, _token_type_hint) do
    with nil <- Boruta.AccessTokensAdapter.get_by(value: value) do
      Boruta.AccessTokensAdapter.get_by(refresh_token: value)
    end
  end

  defp revoke_token(%Token{client: %Client{id: id}} = token, id) when not is_nil(id) do
    with {:ok, _token} <- Boruta.AccessTokensAdapter.revoke(token) do
      :ok
    end
  end

  # Unknown tokens and tokens owned by another client have the same response.
  defp revoke_token(_token, _client_id), do: :ok
end
