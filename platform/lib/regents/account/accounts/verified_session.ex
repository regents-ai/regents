defmodule Regents.Account.Accounts.VerifiedSession do
  @moduledoc """
  Exchanges verified Privy evidence for the canonical human account.
  """

  require Logger

  alias Ash.Error.Changes.InvalidAttribute
  alias Ash.Error.Query.NotFound
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.System
  alias Regents.Account.Ens

  @social_providers [:x, :github, :farcaster]

  @doc """
  Registers or refreshes the account the verified session names, reconciles its
  linked socials, gives the person their shared profile when they have none and
  asks Ethereum for its wallet's ENS name again, returning the providers whose
  social account another account already holds where it cannot be shared.
  Without a linked wallet the account's wallet evidence is withdrawn instead.

  Unlike ash-template, a profile that cannot be made is logged and never refuses
  the sign-in.
  """
  def establish(%RegentPrivy.Session{privy_user_id: did} = verified)
      when is_binary(did) and did != "" do
    actor = %System{}

    case linked_wallet_evidence(verified) do
      {:ok, primary, addresses} ->
        with {:ok, account} <-
               Accounts.register_verified(did, primary, addresses, actor: actor),
             {:ok, account} <-
               Accounts.refresh_verified(account, primary, addresses, actor: actor),
             {:ok, conflicts} <-
               reconcile_linked_identities(account, verified.linked_socials, actor) do
          SessionAuthority.invalidate_account(account.id)
          ensure_profile(verified)
          # Started, never awaited: the chain is slow and sign-in is not.
          Ens.refresh(account)
          {:ok, account, conflicts}
        end

      {:error, :missing_linked_wallet} ->
        invalidate_wallet_evidence(did, actor)
    end
  end

  def establish(_verified), do: {:error, :invalid_verified_identity}

  @doc """
  Which of the verified session's wallets Privy made for the person (their
  Regents embedded wallet) and which is their own, as the browser session keeps
  them for the Account page. Either is nil when there is none. They only name
  wallets: the account still comes from the session's own row.
  """
  def wallet_labels(%RegentPrivy.Session{} = verified),
    do: %{"embedded" => verified.embedded_wallet_address, "user" => verified.user_wallet_address}

  def current?(%{wallet_address: primary, wallet_addresses: addresses})
      when is_binary(primary) and is_list(addresses) do
    addresses != [] and primary in addresses
  end

  def current?(_account), do: false

  # The log names only the kinds of the failure, never the person, their
  # socials or their wallets.
  defp ensure_profile(verified) do
    case RegentIdentity.ensure(verified) do
      {:ok, _profile} ->
        :ok

      {:error, error} ->
        Logger.error(
          "Shared profile not made at sign-in; the sign-in went on: #{inspect(failure_kinds(error))}"
        )
    end
  end

  defp failure_kinds(%{errors: [_ | _] = errors}), do: Enum.map(errors, &failure_kind/1)
  defp failure_kinds(error), do: [failure_kind(error)]

  defp failure_kind(%{__struct__: module}), do: module
  defp failure_kind(reason) when is_atom(reason), do: reason
  defp failure_kind(_reason), do: :unknown

  defp reconcile_linked_identities(account, linked_socials, actor)
       when is_list(linked_socials) do
    with {:ok, existing} <-
           Accounts.list_linked_identities_for_account(account.id, actor: actor),
         {:ok, token_providers, conflicts} <-
           upsert_linked_socials(linked_socials, account.id, actor),
         :ok <- remove_missing_socials(existing, token_providers, actor) do
      {:ok, conflicts}
    end
  end

  defp reconcile_linked_identities(_account, _linked_socials, _actor),
    do: {:error, :invalid_verified_identity}

  defp upsert_linked_socials(linked_socials, human_account_id, actor) do
    Enum.reduce_while(linked_socials, {:ok, MapSet.new(), []}, fn social, state ->
      reduce_linked_social(social, state, human_account_id, actor)
    end)
  end

  defp reduce_linked_social(social, state, human_account_id, actor) do
    social
    |> linked_social_provider()
    |> reduce_linked_social_provider(social, state, human_account_id, actor)
  end

  defp reduce_linked_social_provider(
         {:ok, provider},
         social,
         {:ok, providers, _conflicts} = state,
         human_account_id,
         actor
       ) do
    if MapSet.member?(providers, provider) do
      {:cont, state}
    else
      upsert_first_linked_social(social, provider, state, human_account_id, actor)
    end
  end

  defp reduce_linked_social_provider(
         {:error, error},
         _social,
         _state,
         _human_account_id,
         _actor
       ),
       do: {:halt, {:error, error}}

  defp upsert_first_linked_social(
         social,
         provider,
         {:ok, providers, conflicts},
         human_account_id,
         actor
       ) do
    providers = MapSet.put(providers, provider)

    case upsert_linked_social(social, human_account_id, actor) do
      {:ok, ^provider} -> {:cont, {:ok, providers, conflicts}}
      {:conflict, ^provider} -> {:cont, {:ok, providers, [provider | conflicts]}}
      {:error, error} -> {:halt, {:error, error}}
    end
  end

  defp linked_social_provider(%{provider: provider, subject: subject})
       when provider in @social_providers and is_binary(subject) and subject != "",
       do: {:ok, provider}

  defp linked_social_provider(_social), do: {:error, :invalid_verified_identity}

  # The subject still linked to the account is refreshed where it stands; when no
  # row holds it for the account, whatever another sign-in just did, it is linked.
  defp upsert_linked_social(
         %{provider: provider, subject: subject, username: _, display_name: _} = social,
         human_account_id,
         actor
       )
       when provider in @social_providers and is_binary(subject) and subject != "" do
    case Accounts.refresh_linked_identity(
           provider,
           subject,
           human_account_id,
           verified(social),
           actor: actor
         ) do
      {:ok, _identity} ->
        {:ok, provider}

      {:error, %Ash.Error.Invalid{errors: [%NotFound{}]}} ->
        link_social(social, human_account_id, actor)

      {:error, error} ->
        {:error, error}
    end
  end

  defp upsert_linked_social(_social, _human_account_id, _actor),
    do: {:error, :invalid_verified_identity}

  # A first link for the provider, or one that replaces the account's earlier
  # subject. A subject other accounts hold is linked here as well when its
  # provider's accounts are shared; otherwise the database refuses it.
  defp link_social(%{provider: provider, subject: subject} = social, human_account_id, actor) do
    verified = verified(social)

    case Accounts.upsert_linked_identity(
           provider,
           subject,
           verified.username,
           verified.display_name,
           verified.verified_at,
           verified.metadata,
           human_account_id,
           actor: actor
         ) do
      {:ok, _identity} -> {:ok, provider}
      {:error, error} -> conflict_or_error(error, provider)
    end
  end

  defp verified(%{username: username, display_name: display_name}),
    do: %{
      username: username,
      display_name: display_name,
      verified_at: DateTime.utc_now(),
      metadata: %{}
    }

  # `LinkedIdentity` `:unique_subject_per_provider` refuses a subject another
  # account holds, one a concurrent sign-in just took included, with an error on
  # the subject alone that names the unique rule: that is the conflict.
  defp conflict_or_error(%Ash.Error.Invalid{errors: errors} = error, provider) do
    if Enum.any?(errors, &subject_taken?/1), do: {:conflict, provider}, else: {:error, error}
  end

  defp conflict_or_error(error, _provider), do: {:error, error}

  defp subject_taken?(%InvalidAttribute{field: :subject, private_vars: vars}),
    do: vars[:constraint_type] == :unique

  defp subject_taken?(_error), do: false

  defp remove_missing_socials(existing, token_providers, actor) do
    existing
    |> Enum.filter(
      &(&1.provider in @social_providers and
          not MapSet.member?(token_providers, &1.provider))
    )
    |> Enum.reduce_while(:ok, fn identity, :ok ->
      case Accounts.remove_linked_identity(identity, actor: actor) do
        {:ok, _identity} -> {:cont, :ok}
        :ok -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp linked_wallet_evidence(%{wallet_address: primary, wallet_addresses: addresses})
       when is_list(addresses) do
    addresses =
      addresses
      |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
      |> Enum.uniq()

    case addresses do
      [] ->
        {:error, :missing_linked_wallet}

      addresses ->
        primary = if primary in addresses, do: primary, else: hd(addresses)
        {:ok, primary, addresses}
    end
  end

  defp linked_wallet_evidence(_verified), do: {:error, :missing_linked_wallet}

  defp invalidate_wallet_evidence(did, actor) do
    with {:ok, account} when not is_nil(account) <-
           Accounts.get_by_privy_did(did, actor: actor),
         {:ok, _account} <- Accounts.refresh_verified(account, nil, [], actor: actor) do
      SessionAuthority.invalidate_account(account.id)
      {:error, :missing_linked_wallet}
    else
      {:ok, nil} -> {:error, :missing_linked_wallet}
      error -> error
    end
  end
end
