defmodule Regents.Cloak.TrioWorkflows do
  @moduledoc """
  Domain orchestration for the unified Privy Identity, Device-Link, Machine/Agent
  Directory, Presence, and Unified Inbox workflows in `Regents.Cloak`.

  All state mutations run through Ash actions and atomic transactions; directory
  reads strictly query PostgreSQL rows and never perform outbound HTTP wake calls.
  """

  require Logger

  alias RegentAgents.Person
  alias Regents.Account.Accounts
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Account.Formation
  alias Regents.Cloak
  alias Regents.Cloak.{Crypto, DeviceLinkChallenge, InboxItem, LinkedDevice}

  @session_ttl_seconds 30 * 86_400
  @wallet_regex ~r/\A0x[0-9a-fA-F]{40}\z/

  @doc "PubSub topic for real-time updates to a specific device-link challenge."
  @spec device_link_topic(String.t()) :: String.t()
  def device_link_topic(link_id) when is_binary(link_id), do: "cloak:device_link:" <> link_id

  @doc "Subscribes the caller process to device-link state updates."
  @spec subscribe_device_link(String.t()) :: :ok | {:error, {:already_registered, pid()}}
  def subscribe_device_link(link_id) when is_binary(link_id),
    do: Phoenix.PubSub.subscribe(Regents.PubSub, device_link_topic(link_id))

  @doc "PubSub topic for unified inbox changes for a human account."
  @spec inbox_topic(integer()) :: String.t()
  def inbox_topic(human_account_id) when is_integer(human_account_id),
    do: "cloak:inbox:#{human_account_id}"

  @doc "PubSub topic for desktop keyboard presence updates for a human account."
  @spec presence_topic(integer()) :: String.t()
  def presence_topic(human_account_id) when is_integer(human_account_id),
    do: "cloak:presence:#{human_account_id}"

  @doc "Looks up a device-link challenge by either `link_id` or `short_code`."
  @spec lookup_challenge(String.t(), Human.t() | System.t()) ::
          {:ok, DeviceLinkChallenge.t() | nil} | {:error, term()}
  def lookup_challenge(identifier, actor) when is_binary(identifier) do
    trimmed = String.trim(identifier)

    case Cloak.get_device_link_by_link_id(trimmed, actor: actor) do
      {:ok, %DeviceLinkChallenge{} = challenge} ->
        {:ok, challenge}

      {:ok, nil} ->
        Cloak.get_device_link_by_short_code(trimmed, actor: actor)

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Atomically registers a pre-activated `LinkedDevice` and transitions the
  `DeviceLinkChallenge` from `"pending"` to `"approved"`.
  """
  @spec approve_device_link(DeviceLinkChallenge.t(), Human.t(), map(), keyword()) ::
          {:ok, %{challenge: DeviceLinkChallenge.t(), linked_device: LinkedDevice.t()}}
          | {:error, term()}
  def approve_device_link(
        %DeviceLinkChallenge{} = challenge,
        %Human{} = human,
        account,
        opts \\ []
      ) do
    label =
      case Keyword.get(opts, :device_label) do
        value when is_binary(value) ->
          trimmed = String.trim(value)
          if trimmed == "", do: challenge.device_label, else: trimmed

        _ ->
          challenge.device_label
      end

    result =
      Ash.transact([LinkedDevice, DeviceLinkChallenge], fn ->
        pending_expires = DateTime.add(DateTime.utc_now(), @session_ttl_seconds, :second)

        device_attrs = %{
          privy_user_id: account.privy_user_id,
          platform: challenge.platform,
          label: label,
          device_signing_pub_key_b64_url: challenge.device_signing_pub_key_b64_url,
          device_box_pub_key_b64_url: challenge.device_box_pub_key_b64_url,
          tailscale_origin: challenge.tailscale_origin,
          fingerprint: challenge.fingerprint,
          session_token_hash: Crypto.generate_pending_token_hash(),
          session_expires_at: pending_expires,
          primary_smart_account: account.wallet_address
        }

        with {:ok, device} <- Cloak.register_linked_device(device_attrs, actor: human),
             {:ok, approved} <-
               Cloak.approve_device_link_challenge(
                 challenge,
                 device.id,
                 %{device_label: label},
                 actor: human
               ) do
          %{challenge: approved, linked_device: device}
        end
      end)

    case result do
      {:ok, payload} ->
        broadcast(
          device_link_topic(challenge.link_id),
          {:device_link_updated, challenge.link_id, "approved"}
        )

        {:ok, payload}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Atomically transitions a pending `DeviceLinkChallenge` to `\"denied\"`."
  @spec deny_device_link(DeviceLinkChallenge.t(), Human.t()) ::
          {:ok, DeviceLinkChallenge.t()} | {:error, term()}
  def deny_device_link(%DeviceLinkChallenge{} = challenge, %Human{} = human) do
    case Cloak.deny_device_link_challenge(challenge, actor: human) do
      {:ok, denied} ->
        broadcast(
          device_link_topic(challenge.link_id),
          {:device_link_updated, challenge.link_id, "denied"}
        )

        {:ok, denied}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Atomically consumes an `"approved"` challenge strictly once and activates the
  linked device with a fresh 256-bit `deviceSessionToken` (persisting only its
  SHA-256 digest).

  Loads owner account metadata before consuming when the approved challenge
  identifies the owner, so transient account-read failures leave the challenge
  unconsumed and retryable. Once activation commits, summary enrichment is
  strictly nonfatal so the freshly minted one-time session token is never lost.
  """
  @spec consume_device_link(DeviceLinkChallenge.t(), keyword()) ::
          {:ok,
           %{
             challenge: DeviceLinkChallenge.t(),
             device: LinkedDevice.t(),
             device_session_token: String.t(),
             account_summary: map()
           }}
          | {:error, term()}
  def consume_device_link(%DeviceLinkChallenge{} = challenge, opts \\ []) do
    with {:ok, preloaded_owner} <- prefetch_owner_before_consume(challenge, opts),
         {:ok, %{challenge: consumed, device: activated, device_session_token: token}} <-
           transact_consume_and_activate(challenge) do
      broadcast(
        device_link_topic(challenge.link_id),
        {:device_link_updated, challenge.link_id, "consumed"}
      )

      account_summary = build_post_activation_summary(activated, preloaded_owner, opts)

      {:ok,
       %{
         challenge: consumed,
         device: activated,
         device_session_token: token,
         account_summary: account_summary
       }}
    end
  end

  @doc "Looks up an active, non-revoked, unexpired `LinkedDevice` by raw bearer token."
  @spec resolve_device_by_token(String.t()) :: {:ok, LinkedDevice.t() | nil} | {:error, term()}
  def resolve_device_by_token(token) when is_binary(token) and byte_size(token) in 16..256 do
    token
    |> Crypto.hash_session_token()
    |> Cloak.get_linked_device_by_token_hash(actor: %System{})
  end

  def resolve_device_by_token(_token), do: {:ok, nil}

  @doc "Updates device presence and returns whether mobile push notifications are suppressed."
  @spec update_presence(LinkedDevice.t(), Human.t(), boolean(), map()) ::
          {:ok,
           %{
             device: LinkedDevice.t(),
             active_at_keyboard: boolean(),
             suppress_mobile_push: boolean()
           }}
          | {:error, term()}
  def update_presence(
        %LinkedDevice{} = device,
        %Human{} = human,
        active_at_keyboard,
        optional_attrs
      )
      when is_boolean(active_at_keyboard) and is_map(optional_attrs) do
    with {:ok, updated} <-
           Cloak.update_linked_device_presence(device, active_at_keyboard, optional_attrs,
             actor: human
           ),
         {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human) do
      suppress = LinkedDevice.desktop_active_at_keyboard?(devices)

      broadcast(
        presence_topic(human.human_account_id),
        {:presence_updated, updated.device_id, active_at_keyboard, suppress}
      )

      {:ok,
       %{
         device: updated,
         active_at_keyboard: active_at_keyboard,
         suppress_mobile_push: suppress
       }}
    end
  end

  @doc """
  Reads the unified machine and agent directory strictly from PostgreSQL rows.
  Never issues outbound HTTP calls and never wakes sleeping cloud runtimes.
  """
  @spec read_directory(Human.t(), map()) :: {:ok, map()} | {:error, term()}
  def read_directory(%Human{} = human, account) do
    now = DateTime.utc_now()

    with {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human),
         {:ok, runtimes} <- read_cloud_runtimes(human),
         {:ok, agents} <- read_siwa_agents(account.privy_user_id) do
      desktop_platforms = LinkedDevice.desktop_platforms()

      cloak_desktops =
        devices
        |> Enum.filter(&(&1.platform in desktop_platforms))
        |> Enum.map(&LinkedDevice.present_summary(&1, now))

      cloud_sprites =
        Enum.map(runtimes, fn runtime ->
          %{
            id: runtime.id,
            spriteName: runtime.sprite_name,
            url: runtime.url,
            status: runtime.provider_status,
            observedAt: DateTime.to_iso8601(runtime.observed_at),
            wakeOnOpenOnly: true
          }
        end)

      siwa_agents =
        Enum.map(agents, fn agent ->
          %{
            id: agent.id,
            name: agent.name,
            harness: to_string(agent.harness),
            wallet: agent.wallet,
            lastContactAt:
              if(agent.last_contact_at, do: DateTime.to_iso8601(agent.last_contact_at), else: nil)
          }
        end)

      {:ok,
       %{
         privyUserId: account.privy_user_id,
         desktopActiveAtKeyboard: LinkedDevice.desktop_active_at_keyboard?(devices, now),
         cloakDesktops: cloak_desktops,
         cloudSprites: cloud_sprites,
         siwaAgents: siwa_agents
       }}
    end
  end

  @doc "Finds an owned Cloak Desktop or Cloud Sprite machine strictly from PostgreSQL."
  @spec find_machine(Human.t(), String.t(), String.t()) ::
          {:ok, {:cloak_desktop, LinkedDevice.t()} | {:cloud_sprite, map()}}
          | {:error, :not_found}
  def find_machine(%Human{} = human, "cloak_desktop", machine_id) when is_binary(machine_id) do
    with {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human),
         %LinkedDevice{} = device <-
           Enum.find(devices, fn d ->
             d.device_id == machine_id or to_string(d.id) == machine_id
           end) do
      {:ok, {:cloak_desktop, device}}
    else
      _ -> {:error, :not_found}
    end
  end

  def find_machine(%Human{} = human, "cloud_sprite", machine_id) when is_binary(machine_id) do
    with {:ok, runtimes} <- read_cloud_runtimes(human),
         %{} = runtime <-
           Enum.find(runtimes, fn r ->
             to_string(r.id) == machine_id or r.sprite_name == machine_id
           end) do
      {:ok, {:cloud_sprite, runtime}}
    else
      _ -> {:error, :not_found}
    end
  end

  def find_machine(_human, _target_kind, _machine_id), do: {:error, :not_found}

  @doc "Records an inbox item, suppressing mobile push whenever a linked desktop is keyboard-active."
  @spec record_inbox_item(Human.t(), map(), map()) ::
          {:ok, InboxItem.t(), boolean()} | {:error, term()}
  def record_inbox_item(%Human{} = human, account, attrs) when is_map(attrs) do
    with {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human) do
      desktop_active? = LinkedDevice.desktop_active_at_keyboard?(devices)
      reason = if desktop_active?, do: "desktop_keyboard_active", else: nil

      enriched =
        attrs
        |> Map.put(:privy_user_id, account.privy_user_id)
        |> Map.put(:push_suppressed_reason, reason)

      case Cloak.record_inbox_item(enriched, actor: human) do
        {:ok, item} ->
          broadcast(inbox_topic(human.human_account_id), {:inbox_item_recorded, item.id})
          {:ok, item, desktop_active?}

        {:error, error} ->
          {:error, error}
      end
    end
  end

  @doc "Atomically acknowledges an owned inbox item and broadcasts the update."
  @spec acknowledge_inbox_item(Human.t(), String.t(), String.t()) ::
          {:ok, InboxItem.t()} | {:error, :not_found | term()}
  def acknowledge_inbox_item(%Human{} = human, item_id, status) do
    case Cloak.get_inbox_item_by_id(item_id, actor: human) do
      {:ok, %InboxItem{} = item} ->
        case Cloak.acknowledge_inbox_item(item, status, actor: human) do
          {:ok, updated} ->
            broadcast(
              inbox_topic(human.human_account_id),
              {:inbox_item_updated, updated.id, status}
            )

            {:ok, updated}

          {:error, error} ->
            {:error, error}
        end

      {:ok, nil} ->
        {:error, :not_found}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc "Builds the read-only Cloak account summary payload for a human account and its devices."
  @spec build_account_summary(map(), [LinkedDevice.t()], DateTime.t()) :: map()
  def build_account_summary(account, devices, now \\ DateTime.utc_now()) do
    %{
      privyUserId: account.privy_user_id,
      handle: derive_handle(account),
      displayName: present_string(Map.get(account, :display_name)),
      linkedWallets: format_read_only_wallets(account),
      linkedDevices: Enum.map(devices, &LinkedDevice.present_summary(&1, now))
    }
  end

  @doc "Builds a minimal account summary from an activated device when summary enrichment fails."
  @spec build_fallback_account_summary(LinkedDevice.t(), DateTime.t()) :: map()
  def build_fallback_account_summary(%LinkedDevice{} = device, now \\ DateTime.utc_now()) do
    %{
      privyUserId: device.privy_user_id,
      handle: fallback_handle(%{id: device.human_account_id}),
      displayName: nil,
      linkedWallets: format_read_only_wallets(%{wallet_address: device.primary_smart_account}),
      linkedDevices: [LinkedDevice.present_summary(device, now)]
    }
  end

  defp transact_consume_and_activate(%DeviceLinkChallenge{} = challenge) do
    sys = %System{}

    Ash.transact([DeviceLinkChallenge, LinkedDevice], fn ->
      with {:ok, consumed} <- Cloak.consume_device_link_challenge(challenge, actor: sys),
           {:ok, %LinkedDevice{} = device} <-
             Cloak.get_linked_device_by_id(consumed.linked_device_id, actor: sys),
           token = Crypto.generate_session_token(),
           token_hash = Crypto.hash_session_token(token),
           expires_at = DateTime.add(DateTime.utc_now(), @session_ttl_seconds, :second),
           {:ok, activated} <-
             Cloak.activate_linked_device_session(device, token_hash, expires_at, actor: sys) do
        %{challenge: consumed, device: activated, device_session_token: token}
      else
        {:ok, nil} -> {:error, :linked_device_not_found}
        {:error, reason} -> {:error, reason}
      end
    end)
  end

  defp prefetch_owner_before_consume(
         %DeviceLinkChallenge{approved_by_human_account_id: account_id} = challenge,
         opts
       )
       when is_integer(account_id) do
    if DeviceLinkChallenge.effective_status(challenge) == "approved" do
      case owner_account_loader(opts).(account_id) do
        {:ok, account, %Human{} = human} -> {:ok, {account, human}}
        _other -> {:error, :account_unavailable}
      end
    else
      {:ok, nil}
    end
  end

  defp prefetch_owner_before_consume(_challenge, _opts), do: {:ok, nil}

  defp build_post_activation_summary(%LinkedDevice{} = device, preloaded_owner, opts) do
    now = DateTime.utc_now()

    case resolve_post_activation_owner(device, preloaded_owner, opts) do
      {:ok, account, %Human{} = human} ->
        devices = load_post_activation_devices(device, human, opts)
        build_account_summary(account, devices, now)

      {:error, reason} ->
        Logger.warning(
          "Cloak device link #{device.device_id} activated, but account summary read failed " <>
            "(#{inspect(reason)}); returning minimal account summary with session token.",
          product: :cloak,
          event: :device_link_summary_fallback
        )

        build_fallback_account_summary(device, now)
    end
  end

  defp resolve_post_activation_owner(
         %LinkedDevice{human_account_id: account_id},
         {account, %Human{human_account_id: account_id} = human},
         _opts
       ) do
    {:ok, account, human}
  end

  defp resolve_post_activation_owner(%LinkedDevice{human_account_id: account_id}, _other, opts) do
    case owner_account_loader(opts).(account_id) do
      {:ok, account, %Human{} = human} -> {:ok, account, human}
      {:error, reason} -> {:error, reason}
      other -> {:error, other}
    end
  end

  defp load_post_activation_devices(%LinkedDevice{} = device, %Human{} = human, opts) do
    case linked_devices_loader(opts).(human) do
      {:ok, devices} when is_list(devices) ->
        devices

      other ->
        Logger.warning(
          "Cloak device link #{device.device_id} activated, but linked-devices summary read " <>
            "failed (#{inspect(other)}); falling back to activated device.",
          product: :cloak,
          event: :device_link_summary_fallback
        )

        [device]
    end
  end

  defp owner_account_loader(opts) do
    Keyword.get(opts, :owner_account_loader) ||
      Application.get_env(:regents, :cloak_owner_account_loader) ||
      (&load_owner_account/1)
  end

  defp linked_devices_loader(opts) do
    Keyword.get(opts, :linked_devices_loader) ||
      Application.get_env(:regents, :cloak_linked_devices_loader) ||
      (&Cloak.list_linked_devices_for_human(actor: &1))
  end

  defp load_owner_account(human_account_id) when is_integer(human_account_id) do
    case Accounts.accounts_by_ids([human_account_id], actor: %System{}) do
      {:ok, [base]} -> enrich_human_account(base)
      _ -> {:error, :account_unavailable}
    end
  end

  defp load_owner_account(_other), do: {:error, :account_unavailable}

  defp enrich_human_account(base) do
    human = Human.for_account(base)

    case Accounts.get_human_account(base.id, actor: human) do
      {:ok, full} -> {:ok, full, Human.for_account(full)}
      {:error, _reason} -> {:ok, base, human}
    end
  end

  defp read_cloud_runtimes(%Human{} = human) do
    case Formation.get_my_cloud_runtime(actor: human) do
      {:ok, list} when is_list(list) -> {:ok, list}
      {:error, _reason} -> {:ok, []}
    end
  end

  defp read_siwa_agents(privy_user_id) when is_binary(privy_user_id) do
    case RegentAgents.list_my_agents(actor: %Person{privy_user_id: privy_user_id}) do
      {:ok, list} when is_list(list) -> {:ok, list}
      {:error, _reason} -> {:ok, []}
    end
  end

  defp read_siwa_agents(_), do: {:ok, []}

  defp format_read_only_wallets(account) do
    primary = valid_wallet(Map.get(account, :wallet_address))

    candidates =
      if primary do
        [
          %{
            chainType: "ethereum",
            address: primary,
            walletClientType: "smart_account",
            readOnly: true
          }
        ]
      else
        []
      end ++
        (account
         |> Map.get(:wallet_addresses, [])
         |> List.wrap()
         |> Enum.flat_map(fn raw ->
           case valid_wallet(raw) do
             nil ->
               []

             addr ->
               [
                 %{
                   chainType: "ethereum",
                   address: addr,
                   walletClientType: "external",
                   readOnly: true
                 }
               ]
           end
         end))

    {deduped, _seen} =
      Enum.reduce(candidates, {[], MapSet.new()}, fn wallet, {acc, seen} ->
        key = String.downcase(wallet.address)

        if MapSet.member?(seen, key) do
          {acc, seen}
        else
          {[wallet | acc], MapSet.put(seen, key)}
        end
      end)

    Enum.reverse(deduped)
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

  defp broadcast(topic, message) do
    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.broadcast(Regents.PubSub, topic, message)
    end

    :ok
  end
end
