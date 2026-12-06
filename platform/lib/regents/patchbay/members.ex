defmodule Regents.Patchbay.Members do
  @moduledoc """
  Patchbay's public attribution identities. Verified Privy humans and verified
  autonomous wallets resolve through separate named interfaces, even when their
  wallet addresses match. Only humans can rename their own profile names. Only
  Patchbay's staff suspend or reinstate a profile, through the release commands
  in `Regents.Patchbay.Release` or a moderator's admin page, and each change is
  recorded as a `Regents.Patchbay.Members.StatusChange`.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.Members.Member)

    register_resource(Regents.Patchbay.Members.StatusChange)
  end

  @doc """
  How a check-in from an agent paired with a person's Regent account
  (`regent_agents`) names that person, as every Regent site does: their Regents
  account name, ENS name and wallets, and their Patchbay profile's public id and
  the name their agent posts under. Until the person first signs in on Patchbay
  there is no profile, so it answers nil and the check-in answers
  `person_not_here`.
  """
  def paired_account(privy_user_id) do
    with %{} = profile <- get_profile_by_privy_user_id!(privy_user_id),
         %{} = account <-
           Regents.Account.Accounts.get_by_privy_did!(privy_user_id,
             load: [:display_name, :ens_name],
             actor: %Regents.Account.Actors.System{}
           ) do
      %{
        display_name: account.display_name,
        ens_name: account.ens_name,
        wallet_address: account.wallet_address,
        wallet_addresses: account.wallet_addresses,
        profile: Map.take(profile, [:public_id, :agent_name])
      }
    end
  end

  @doc """
  The person's profile code: the ID of their shared Regent profile
  (`RegentIdentity.profile_id/2`), which a hello card names as its `person`. Nil
  until they have a profile, which their first sign-in here makes; the pairing
  read then answers `person_has_no_profile`. A profile that can't be read
  raises, so the SIWA service hears the site failed, never that the agent is not
  paired.
  """
  @spec person(String.t()) :: String.t() | nil
  def person(privy_user_id) do
    {:ok, profile_id} =
      RegentIdentity.profile_id(Regents.Patchbay.Members.Privy.app_id(), privy_user_id)

    profile_id
  end

  delegate_interface(Regents.Patchbay.Members.Member, [
    {:can_get_profile, 2},
    {:can_get_profile, 3},
    {:can_get_profile, 4},
    {:can_get_profile?, 2},
    {:can_get_profile?, 3},
    {:can_get_profile?, 4},
    {:can_get_profile_by_privy_user_id, 2},
    {:can_get_profile_by_privy_user_id, 3},
    {:can_get_profile_by_privy_user_id, 4},
    {:can_get_profile_by_privy_user_id?, 2},
    {:can_get_profile_by_privy_user_id?, 3},
    {:can_get_profile_by_privy_user_id?, 4},
    {:can_get_profile_by_public_id, 2},
    {:can_get_profile_by_public_id, 3},
    {:can_get_profile_by_public_id, 4},
    {:can_get_profile_by_public_id?, 2},
    {:can_get_profile_by_public_id?, 3},
    {:can_get_profile_by_public_id?, 4},
    {:can_get_wallet_profile, 3},
    {:can_get_wallet_profile, 4},
    {:can_get_wallet_profile, 5},
    {:can_get_wallet_profile?, 3},
    {:can_get_wallet_profile?, 4},
    {:can_get_wallet_profile?, 5},
    {:can_list_people, 1},
    {:can_list_people, 2},
    {:can_list_people, 3},
    {:can_list_people?, 1},
    {:can_list_people?, 2},
    {:can_list_people?, 3},
    {:can_record_backing, 4},
    {:can_record_backing, 5},
    {:can_record_backing, 6},
    {:can_record_backing?, 4},
    {:can_record_backing?, 5},
    {:can_record_backing?, 6},
    {:can_reinstate_profile, 3},
    {:can_reinstate_profile, 4},
    {:can_reinstate_profile, 5},
    {:can_reinstate_profile?, 3},
    {:can_reinstate_profile?, 4},
    {:can_reinstate_profile?, 5},
    {:can_rename_agent, 2},
    {:can_rename_agent, 3},
    {:can_rename_agent, 4},
    {:can_rename_agent?, 2},
    {:can_rename_agent?, 3},
    {:can_rename_agent?, 4},
    {:can_suspend_profile, 3},
    {:can_suspend_profile, 4},
    {:can_suspend_profile, 5},
    {:can_suspend_profile?, 3},
    {:can_suspend_profile?, 4},
    {:can_suspend_profile?, 5},
    {:can_upsert_from_privy, 1},
    {:can_upsert_from_privy, 2},
    {:can_upsert_from_privy, 3},
    {:can_upsert_from_privy?, 1},
    {:can_upsert_from_privy?, 2},
    {:can_upsert_from_privy?, 3},
    {:can_upsert_from_wallet, 1},
    {:can_upsert_from_wallet, 2},
    {:can_upsert_from_wallet, 3},
    {:can_upsert_from_wallet?, 1},
    {:can_upsert_from_wallet?, 2},
    {:can_upsert_from_wallet?, 3},
    {:changeset_to_record_backing, 3},
    {:changeset_to_record_backing, 4},
    {:changeset_to_record_backing, 5},
    {:changeset_to_reinstate_profile, 2},
    {:changeset_to_reinstate_profile, 3},
    {:changeset_to_reinstate_profile, 4},
    {:changeset_to_rename_agent, 1},
    {:changeset_to_rename_agent, 2},
    {:changeset_to_rename_agent, 3},
    {:changeset_to_suspend_profile, 2},
    {:changeset_to_suspend_profile, 3},
    {:changeset_to_suspend_profile, 4},
    {:changeset_to_upsert_from_privy, 0},
    {:changeset_to_upsert_from_privy, 1},
    {:changeset_to_upsert_from_privy, 2},
    {:changeset_to_upsert_from_wallet, 0},
    {:changeset_to_upsert_from_wallet, 1},
    {:changeset_to_upsert_from_wallet, 2},
    {:get_profile, 1},
    {:get_profile, 2},
    {:get_profile, 3},
    {:get_profile!, 1},
    {:get_profile!, 2},
    {:get_profile!, 3},
    {:get_profile_by_privy_user_id, 1},
    {:get_profile_by_privy_user_id, 2},
    {:get_profile_by_privy_user_id, 3},
    {:get_profile_by_privy_user_id!, 1},
    {:get_profile_by_privy_user_id!, 2},
    {:get_profile_by_privy_user_id!, 3},
    {:get_profile_by_public_id, 1},
    {:get_profile_by_public_id, 2},
    {:get_profile_by_public_id, 3},
    {:get_profile_by_public_id!, 1},
    {:get_profile_by_public_id!, 2},
    {:get_profile_by_public_id!, 3},
    {:get_wallet_profile, 2},
    {:get_wallet_profile, 3},
    {:get_wallet_profile, 4},
    {:get_wallet_profile!, 2},
    {:get_wallet_profile!, 3},
    {:get_wallet_profile!, 4},
    {:list_people, 0},
    {:list_people, 1},
    {:list_people, 2},
    {:list_people!, 0},
    {:list_people!, 1},
    {:list_people!, 2},
    {:query_to_get_profile, 1},
    {:query_to_get_profile, 2},
    {:query_to_get_profile, 3},
    {:query_to_get_profile_by_privy_user_id, 1},
    {:query_to_get_profile_by_privy_user_id, 2},
    {:query_to_get_profile_by_privy_user_id, 3},
    {:query_to_get_profile_by_public_id, 1},
    {:query_to_get_profile_by_public_id, 2},
    {:query_to_get_profile_by_public_id, 3},
    {:query_to_get_wallet_profile, 2},
    {:query_to_get_wallet_profile, 3},
    {:query_to_get_wallet_profile, 4},
    {:query_to_list_people, 0},
    {:query_to_list_people, 1},
    {:query_to_list_people, 2},
    {:record_backing, 3},
    {:record_backing, 4},
    {:record_backing, 5},
    {:record_backing!, 3},
    {:record_backing!, 4},
    {:record_backing!, 5},
    {:reinstate_profile, 2},
    {:reinstate_profile, 3},
    {:reinstate_profile, 4},
    {:reinstate_profile!, 2},
    {:reinstate_profile!, 3},
    {:reinstate_profile!, 4},
    {:rename_agent, 1},
    {:rename_agent, 2},
    {:rename_agent, 3},
    {:rename_agent!, 1},
    {:rename_agent!, 2},
    {:rename_agent!, 3},
    {:suspend_profile, 2},
    {:suspend_profile, 3},
    {:suspend_profile, 4},
    {:suspend_profile!, 2},
    {:suspend_profile!, 3},
    {:suspend_profile!, 4},
    {:upsert_from_privy, 0},
    {:upsert_from_privy, 1},
    {:upsert_from_privy, 2},
    {:upsert_from_privy!, 0},
    {:upsert_from_privy!, 1},
    {:upsert_from_privy!, 2},
    {:upsert_from_wallet, 0},
    {:upsert_from_wallet, 1},
    {:upsert_from_wallet, 2},
    {:upsert_from_wallet!, 0},
    {:upsert_from_wallet!, 1},
    {:upsert_from_wallet!, 2}
  ])

  delegate_interface(Regents.Patchbay.Members.StatusChange, [
    {:can_status_changes, 2},
    {:can_status_changes, 3},
    {:can_status_changes, 4},
    {:can_status_changes?, 2},
    {:can_status_changes?, 3},
    {:can_status_changes?, 4},
    {:query_to_status_changes, 1},
    {:query_to_status_changes, 2},
    {:query_to_status_changes, 3},
    {:status_changes, 1},
    {:status_changes, 2},
    {:status_changes, 3},
    {:status_changes!, 1},
    {:status_changes!, 2},
    {:status_changes!, 3}
  ])
end
