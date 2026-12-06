defmodule Regents.Account.AccessContext do
  @moduledoc "Principal-aware access context for public shell routes."

  alias __MODULE__.AccountControl
  alias Regents.Account.PublicIdentity

  @enforce_keys [:principal, :capabilities]
  defstruct @enforce_keys

  def anonymous, do: %__MODULE__{principal: :anonymous, capabilities: [:view_public]}

  def human(account), do: %__MODULE__{principal: {:human, account}, capabilities: [:view_public]}

  def account_control(access_context, regent \\ nil)

  def account_control(%__MODULE__{principal: :anonymous}, _regent) do
    %AccountControl{kind: :sign_in, label: "Sign in", profile_path: nil}
  end

  def account_control(%__MODULE__{principal: {:human, account}}, %{
        slug: slug,
        display_name: name
      }) do
    %AccountControl{
      kind: :signed_in,
      label: name,
      profile_path: "/regents/#{slug}",
      avatar_src: PublicIdentity.avatar_src(account),
      wallet: own_wallet(account),
      ens_name: PublicIdentity.ens_name(account)
    }
  end

  def account_control(%__MODULE__{principal: {:human, account}}, _regent) do
    %AccountControl{
      kind: :signed_in,
      label: PublicIdentity.label(account),
      profile_path: nil,
      avatar_src: PublicIdentity.avatar_src(account),
      wallet: own_wallet(account),
      ens_name: PublicIdentity.ens_name(account)
    }
  end

  defp own_wallet(%{wallet_address: address}) when is_binary(address),
    do: String.downcase(address)

  defp own_wallet(_account), do: nil
end

defimpl Ash.Scope.ToOpts, for: Regents.Account.AccessContext do
  alias Regents.Account.Actors.Human

  def get_actor(%Regents.Account.AccessContext{principal: {:human, account}}),
    do: {:ok, Human.for_account(account)}

  def get_actor(%Regents.Account.AccessContext{principal: :anonymous}),
    do: {:ok, nil}

  def get_tenant(_scope), do: :error
  def get_context(_scope), do: :error
  def get_tracer(_scope), do: :error
  def get_authorize?(_scope), do: :error
end
