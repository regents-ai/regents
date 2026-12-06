defmodule Regents.Techtree.Network.ContributorAddress do
  @moduledoc """
  An Ethereum address somebody chose to leave, held apart from everything they
  published.

  This is the one thing in this application that a person typed rather than a
  machine signed, and every rule about it follows from that.

  Three columns and no more: which participant key left it, the address as its
  canonical lowercase self, and when. It is keyed by the participant's key
  rather than by an entry, because what somebody volunteers is about them and
  not about one run of theirs. In particular, two participant keys that type
  the same address remain two records; the address is not an identity and is
  never used to aggregate people.

  ## It is never public

  Not on the log, not on an entry's page, not in any response any address on
  this site returns, not in the submitted bytes, not in the receipt bytes, not
  in a log line, not in telemetry, not in the details of a refusal, and not in
  a URL or a query string. The log reads exactly the same whether one was left
  or not. There is no read action here that anything but `Regents.Techtree.Network.
  Ingest` can reach — every action on this resource, reads included, is
  authorized strictly for `%Regents.Account.Actors.System{}` — and there is no
  relationship from here to a publication entry, so no page and no projection
  could render one by following an association it happened to load.

  ## It is unverified, and the column says so in its own name

  A string somebody typed is not proof of control of an account. Signing for an
  account is a different and checkable thing, and when it arrives it will sit
  beside this rather than upgrade it.

  ## Nothing is promised for it

  It is kept for the possibility of recognising contributors later. That is an
  intention, not a commitment, and no copy anywhere on this site may imply that
  leaving one earns anything.

  ## Removal means removal from the active system and from any future use

  It is not part of the append-only evidence — it is a detail somebody
  volunteered about themselves — so there is a destroy action here, which there
  deliberately is not on a publication entry. Asking for it back takes the rows
  away and the log is untouched by that. It is not a claim of erasure from
  database backups: this release does not implement that and will not imply it.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Network,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  # Techtree's own area of the shared database, where its rows already are.
  postgres do
    # Keep the legacy address-keyed table untouched. The corrected resource is
    # additive so an already-deployed empty table is never dropped in place.
    table "network_contributor_addresses_by_participant"
    schema("techtree_app")
    repo(Regents.Repo)

    identity_index_names(
      unique_participant_key: "network_contributor_address_participant_key_idx"
    )
  end

  actions do
    defaults [:read]

    read :for_address do
      description "Every record carrying one address. Ingest only."

      argument :contributor_address_unverified, :string, allow_nil?: false

      filter expr(contributor_address_unverified == ^arg(:contributor_address_unverified))
    end

    create :record do
      description "Note that this address was volunteered. Ingest only."

      accept [:participant_key_id, :contributor_address_unverified]
      upsert? true
      upsert_identity :unique_participant_key
      upsert_fields [:contributor_address_unverified]
    end

    destroy :forget do
      description "Remove the address at its owner's request. Ingest only."
    end
  end

  policies do
    # Not even a read outside Ingest. Only the internal System principal is
    # authorized, with strict access so any non-System attempt refuses out loud
    # rather than coming back as a silent empty list.
    policy always() do
      access_type :strict

      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  attributes do
    attribute :participant_key_id, :string do
      description "The fingerprint of the key belonging to whoever left this."
      allow_nil? false
      primary_key? true
      public? false
    end

    attribute :contributor_address_unverified, :string do
      description "The canonical lowercase `0x` form. Nobody proved control of it."
      allow_nil? false
      public? false
    end

    create_timestamp :inserted_at
  end

  identities do
    identity :unique_participant_key, [:participant_key_id]
  end

  code_interface do
    define :list_contributor_addresses, action: :read

    define :find_contributor_addresses,
      action: :for_address,
      args: [:contributor_address_unverified]

    define :record_contributor_address, action: :record
    define :forget_contributor_address, action: :forget
  end
end
