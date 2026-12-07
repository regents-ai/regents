defmodule Regents.Account.Accounts.MobileAccountBridge do
  @moduledoc """
  Fail-closed Ash read bridge exposing a signed-in person's unified Regents
  Account summary (handle, Keyfleet Key badge when supplied by the web boundary,
  primary wallet, linked wallets, and `paired_person_wallets` bindings) to the
  mobile server.

  Only `Regents.Account.Actors.Human` is authorized. Anonymous callers, agents,
  connected applications, and system actors are refused by default.
  """

  use Ash.Resource,
    domain: Regents.Account.Accounts,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Account.{Accounts, Agents}
  alias Regents.Account.Actors.{Human, System}

  @wallet_regex ~r/\A0x[0-9a-fA-F]{40}\z/

  actions do
    action :read_summary, :map do
      description("Reads the signed-in person's unified Regents Account summary for mobile.")

      argument :keyfleet_key, :map, allow_nil?: true

      run fn input, %{actor: %Human{} = actor} ->
        with {:ok, %{} = account} <-
               Accounts.get_human_account(actor.human_account_id, actor: actor) do
          paired_wallets = read_paired_wallets(actor.human_account_id)
          {:ok, build_summary(account, paired_wallets, input.arguments[:keyfleet_key])}
        end
      end
    end
  end

  policies do
    policy action(:read_summary) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end
  end

  code_interface do
    define :read_mobile_account_summary,
      action: :read_summary,
      args: [:keyfleet_key]
  end

  @doc """
  Formats a `HumanAccount` record, its `PairedPersonWallet` rows, and an optional
  Keyfleet Key badge into the canonical mobile camelCase summary payload.
  """
  @spec build_summary(map(), [map()], map() | nil) :: map()
  def build_summary(account, paired_wallets, keyfleet_key \\ nil) when is_map(account) do
    primary_wallet = valid_wallet(Map.get(account, :wallet_address))

    %{
      handle: derive_handle(account),
      displayName: present_string(Map.get(account, :display_name)),
      privyUserId: Map.get(account, :privy_user_id),
      keyfleetKey: format_keyfleet_key(keyfleet_key),
      primarySmartAccount: primary_wallet,
      linkedWallets: merge_linked_wallets(account, primary_wallet, paired_wallets),
      pairedAgentWallets: format_paired_agent_wallets(paired_wallets),
      source: "regents_bridge"
    }
  end

  defp read_paired_wallets(human_account_id) do
    case Agents.paired_wallets_for_account(human_account_id, actor: %System{}) do
      {:ok, rows} -> rows
      {:error, _reason} -> []
    end
  end

  defp derive_handle(account) do
    cond do
      ens = present_string(Map.get(account, :ens_name)) ->
        "@" <> ens

      display = present_string(Map.get(account, :display_name)) ->
        slug =
          display
          |> String.downcase()
          |> String.replace(~r/[^a-z0-9._-]+/, "-")
          |> String.trim("-")

        if slug != "", do: "@" <> slug, else: fallback_handle(account)

      true ->
        fallback_handle(account)
    end
  end

  defp fallback_handle(%{id: id}) when is_integer(id), do: "@regent-#{id}"
  defp fallback_handle(_account), do: "@regent-account"

  defp format_keyfleet_key(%{id: id, label: label, verified: verified} = key)
       when is_binary(id) and is_binary(label) and is_boolean(verified) do
    %{
      id: id,
      label: label,
      verified: verified,
      fingerprint: present_string(Map.get(key, :fingerprint))
    }
  end

  defp format_keyfleet_key(_), do: nil

  defp merge_linked_wallets(account, primary_wallet, paired_wallets) do
    candidates =
      List.wrap(
        if primary_wallet do
          [
            %{
              address: primary_wallet,
              label: "Primary Smart Account",
              kind: "smart_account",
              chainId: 8453,
              isPrimary: true
            }
          ]
        else
          []
        end
      ) ++
        account_linked_wallets(account) ++
        paired_person_linked_wallets(paired_wallets)

    {wallets, _seen} =
      Enum.reduce(candidates, {[], MapSet.new()}, fn entry, {acc, seen} ->
        key = String.downcase(entry.address)

        if MapSet.member?(seen, key) do
          {acc, seen}
        else
          {[entry | acc], MapSet.put(seen, key)}
        end
      end)

    Enum.reverse(wallets)
  end

  defp account_linked_wallets(account) do
    account
    |> Map.get(:wallet_addresses, [])
    |> List.wrap()
    |> Enum.flat_map(fn raw ->
      case valid_wallet(raw) do
        nil ->
          []

        address ->
          [
            %{
              address: address,
              label: "Linked Wallet",
              kind: "external",
              chainId: 8453,
              isPrimary: false
            }
          ]
      end
    end)
  end

  defp paired_person_linked_wallets(paired_wallets) do
    paired_wallets
    |> List.wrap()
    |> Enum.flat_map(fn row ->
      person_entry =
        case valid_wallet(Map.get(row, :wallet)) do
          nil ->
            []

          address ->
            [
              %{
                address: address,
                label: "Paired Wallet",
                kind: "external",
                chainId: 8453,
                isPrimary: false
              }
            ]
        end

      agent_entry =
        case valid_wallet(Map.get(row, :agent_wallet)) do
          nil ->
            []

          address ->
            [
              %{
                address: address,
                label: "Paired Agent Wallet",
                kind: "agent",
                chainId: 8453,
                isPrimary: false
              }
            ]
        end

      person_entry ++ agent_entry
    end)
  end

  defp format_paired_agent_wallets(paired_wallets) do
    paired_wallets
    |> List.wrap()
    |> Enum.flat_map(fn row ->
      case {valid_wallet(Map.get(row, :agent_wallet)), valid_wallet(Map.get(row, :wallet))} do
        {agent_wallet, wallet} when is_binary(agent_wallet) and is_binary(wallet) ->
          [%{agentWallet: agent_wallet, wallet: wallet}]

        _ ->
          []
      end
    end)
    |> Enum.uniq()
  end

  defp valid_wallet(value) when is_binary(value) do
    trimmed = String.trim(value)
    if Regex.match?(@wallet_regex, trimmed), do: trimmed, else: nil
  end

  defp valid_wallet(_), do: nil

  defp present_string(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp present_string(_), do: nil
end
