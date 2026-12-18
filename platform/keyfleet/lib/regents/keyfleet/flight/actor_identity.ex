defmodule Regents.Keyfleet.Flight.ActorIdentity do
  @moduledoc """
  Resolves stable cryptographic actor identity strings and human-readable names
  for Keyfleet Flight Control provenance (`author_actor_id`, `lease_holder_id`,
  `reviewer_actor_id`, and Buzz-compatible signed `RelayEvent` pubkeys).

  Inside a Personal Fleet, multiple paired agents act under the owner's Key #1;
  identifying each agent by its own SIWA wallet/pubkey (`agent:0x...`) ensures
  independent peer verification (`403 self_review`) works genuinely across
  sibling agents on the same fleet.
  """

  alias Regents.Account.Actors.{Agent, Human, System}

  @spec actor_id(term()) :: String.t()
  def actor_id(%Agent{wallet_address: wallet}) when is_binary(wallet) and wallet != "" do
    "agent:" <> String.downcase(wallet)
  end

  def actor_id(%Human{human_account_id: id}) when is_integer(id), do: "human:#{id}"
  def actor_id(%System{}), do: "system"
  def actor_id(_other), do: "anonymous"

  @spec actor_name(term()) :: String.t()
  def actor_name(%Agent{wallet_address: wallet}) when is_binary(wallet) and wallet != "",
    do: short_hex(wallet)

  def actor_name(%Human{human_account_id: id}) when is_integer(id), do: "Owner ##{id}"
  def actor_name(%System{}), do: "System"
  def actor_name(_other), do: "Unknown"

  @spec pubkey(term()) :: String.t()
  def pubkey(%Agent{wallet_address: wallet}) when is_binary(wallet) and wallet != "",
    do: String.downcase(wallet)

  def pubkey(%Human{wallet_addresses: [wallet | _]}) when is_binary(wallet) and wallet != "",
    do: String.downcase(wallet)

  def pubkey(%Human{human_account_id: id}) when is_integer(id), do: "human:#{id}"
  def pubkey(_other), do: "system"

  defp short_hex("0x" <> rest = hex) when byte_size(rest) >= 8 do
    String.slice(hex, 0, 6) <> "…" <> String.slice(hex, -4, 4)
  end

  defp short_hex(other), do: other
end
