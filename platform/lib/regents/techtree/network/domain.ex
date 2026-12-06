defmodule Regents.Techtree.Network do
  @moduledoc """
  The public run log: what participants have published, and what was checked
  before it was published.

  This is kept apart from `Regents.Techtree.Catalog` because the two answer to opposite
  rules. The catalog is what this project publishes about itself, imported from
  a bundle it generated, and it is rewritten wholesale by a release. The log is
  what other people published, arriving one row at a time from outside, and
  once a row is in it, it is in it: an entry is withdrawn by appending an
  event, never by deleting the row.  Two concerns with different lifetimes,
  different writers and different failure modes do not belong in one domain.

  The write policy is the same as the catalog's, for the same reason. Every
  resource here forbids create, update and destroy to public and customer actors,
  and only `Regents.Techtree.Network.Ingest` writes — acting explicitly as
  `%Regents.Account.Actors.System{}` after every check in
  `Regents.Techtree.Network.Bundle` has succeeded. That is what makes "the site verified
  this" a property of the code rather than of somebody's care.

  One resource in here is not part of the log at all.
  `Regents.Techtree.Network.ContributorAddress` holds something a person volunteered
  about themselves rather than something their machine signed, so it is not
  evidence, it is never public, and it can be removed on request. It is stored
  here because the ingest is what receives it, and nothing else in this
  application may read it — that resource forbids reads as well as writes. It
  is keyed by the participant key, not by the address: two participants who
  type the same address remain separate records.
  """

  use Ash.Domain, otp_app: :regents

  @default_rate_limit [limit: 10, window_seconds: 60]

  @default_page_size 25
  @maximum_page_size 100
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Network.PublicationEntry)

    register_resource(Regents.Techtree.Network.PublicationEvent)

    register_resource(Regents.Techtree.Network.ContributorAddress)
  end

  @doc """
  The largest submission this site will read, in bytes.

  A proof bundle is a few hundred kilobytes of digests and scores with no
  transcripts in it, and the founder fixed the cap at two mebibytes — generous
  by a factor of six, and small enough that a body over it is refused before it
  is parsed. There is no default here: the number is configuration, it is set
  in one place, and a build that lost it should say so rather than quietly pick
  a different one.
  """
  @spec maximum_body_bytes() :: pos_integer()
  def maximum_body_bytes do
    :regents
    |> Application.fetch_env!(__MODULE__)
    |> Keyword.fetch!(:maximum_body_bytes)
  end

  @doc """
  How many submissions one address may make, and over what window in seconds.
  """
  @spec rate_limit() :: keyword()
  def rate_limit do
    :regents
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:rate_limit, @default_rate_limit)
  end

  @doc """
  How many publications and withdrawals one paired agent may send, and over what
  window in seconds, counted by its wallet across every address it sends from.
  """
  @spec agent_rate_limit() :: keyword()
  def agent_rate_limit do
    :regents
    |> Application.fetch_env!(__MODULE__)
    |> Keyword.fetch!(:agent_rate_limit)
  end

  @doc """
  How many entries one page of the log holds when the caller does not say.
  """
  @spec default_page_size() :: pos_integer()
  def default_page_size, do: @default_page_size

  @doc """
  The most entries one page of the log will ever hold.
  """
  @spec maximum_page_size() :: pos_integer()
  def maximum_page_size, do: @maximum_page_size

  delegate_interface(Regents.Techtree.Network.PublicationEntry, [
    {:can_get_publication_entry_by_digest, 2},
    {:can_get_publication_entry_by_digest, 3},
    {:can_get_publication_entry_by_digest, 4},
    {:can_get_publication_entry_by_digest?, 2},
    {:can_get_publication_entry_by_digest?, 3},
    {:can_get_publication_entry_by_digest?, 4},
    {:can_get_publication_entry_by_run, 3},
    {:can_get_publication_entry_by_run, 4},
    {:can_get_publication_entry_by_run, 5},
    {:can_get_publication_entry_by_run?, 3},
    {:can_get_publication_entry_by_run?, 4},
    {:can_get_publication_entry_by_run?, 5},
    {:can_list_publication_entries, 1},
    {:can_list_publication_entries, 2},
    {:can_list_publication_entries, 3},
    {:can_list_publication_entries?, 1},
    {:can_list_publication_entries?, 2},
    {:can_list_publication_entries?, 3},
    {:can_list_publication_entries_for_campaign, 2},
    {:can_list_publication_entries_for_campaign, 3},
    {:can_list_publication_entries_for_campaign, 4},
    {:can_list_publication_entries_for_campaign?, 2},
    {:can_list_publication_entries_for_campaign?, 3},
    {:can_list_publication_entries_for_campaign?, 4},
    {:can_list_publication_entries_for_skill, 2},
    {:can_list_publication_entries_for_skill, 3},
    {:can_list_publication_entries_for_skill, 4},
    {:can_list_publication_entries_for_skill?, 2},
    {:can_list_publication_entries_for_skill?, 3},
    {:can_list_publication_entries_for_skill?, 4},
    {:can_list_reruns_of_publication_entry, 2},
    {:can_list_reruns_of_publication_entry, 3},
    {:can_list_reruns_of_publication_entry, 4},
    {:can_list_reruns_of_publication_entry?, 2},
    {:can_list_reruns_of_publication_entry?, 3},
    {:can_list_reruns_of_publication_entry?, 4},
    {:can_list_standing_reruns_of_publication_entries, 2},
    {:can_list_standing_reruns_of_publication_entries, 3},
    {:can_list_standing_reruns_of_publication_entries, 4},
    {:can_list_standing_reruns_of_publication_entries?, 2},
    {:can_list_standing_reruns_of_publication_entries?, 3},
    {:can_list_standing_reruns_of_publication_entries?, 4},
    {:can_mark_publication_entry_withdrawn, 2},
    {:can_mark_publication_entry_withdrawn, 3},
    {:can_mark_publication_entry_withdrawn, 4},
    {:can_mark_publication_entry_withdrawn?, 2},
    {:can_mark_publication_entry_withdrawn?, 3},
    {:can_mark_publication_entry_withdrawn?, 4},
    {:can_record_publication_entry, 1},
    {:can_record_publication_entry, 2},
    {:can_record_publication_entry, 3},
    {:can_record_publication_entry?, 1},
    {:can_record_publication_entry?, 2},
    {:can_record_publication_entry?, 3},
    {:changeset_to_mark_publication_entry_withdrawn, 1},
    {:changeset_to_mark_publication_entry_withdrawn, 2},
    {:changeset_to_mark_publication_entry_withdrawn, 3},
    {:changeset_to_record_publication_entry, 0},
    {:changeset_to_record_publication_entry, 1},
    {:changeset_to_record_publication_entry, 2},
    {:get_publication_entry_by_digest, 1},
    {:get_publication_entry_by_digest, 2},
    {:get_publication_entry_by_digest, 3},
    {:get_publication_entry_by_digest!, 1},
    {:get_publication_entry_by_digest!, 2},
    {:get_publication_entry_by_digest!, 3},
    {:get_publication_entry_by_run, 2},
    {:get_publication_entry_by_run, 3},
    {:get_publication_entry_by_run, 4},
    {:get_publication_entry_by_run!, 2},
    {:get_publication_entry_by_run!, 3},
    {:get_publication_entry_by_run!, 4},
    {:list_publication_entries, 0},
    {:list_publication_entries, 1},
    {:list_publication_entries, 2},
    {:list_publication_entries!, 0},
    {:list_publication_entries!, 1},
    {:list_publication_entries!, 2},
    {:list_publication_entries_for_campaign, 1},
    {:list_publication_entries_for_campaign, 2},
    {:list_publication_entries_for_campaign, 3},
    {:list_publication_entries_for_campaign!, 1},
    {:list_publication_entries_for_campaign!, 2},
    {:list_publication_entries_for_campaign!, 3},
    {:list_publication_entries_for_skill, 1},
    {:list_publication_entries_for_skill, 2},
    {:list_publication_entries_for_skill, 3},
    {:list_publication_entries_for_skill!, 1},
    {:list_publication_entries_for_skill!, 2},
    {:list_publication_entries_for_skill!, 3},
    {:list_reruns_of_publication_entry, 1},
    {:list_reruns_of_publication_entry, 2},
    {:list_reruns_of_publication_entry, 3},
    {:list_reruns_of_publication_entry!, 1},
    {:list_reruns_of_publication_entry!, 2},
    {:list_reruns_of_publication_entry!, 3},
    {:list_standing_reruns_of_publication_entries, 1},
    {:list_standing_reruns_of_publication_entries, 2},
    {:list_standing_reruns_of_publication_entries, 3},
    {:list_standing_reruns_of_publication_entries!, 1},
    {:list_standing_reruns_of_publication_entries!, 2},
    {:list_standing_reruns_of_publication_entries!, 3},
    {:mark_publication_entry_withdrawn, 1},
    {:mark_publication_entry_withdrawn, 2},
    {:mark_publication_entry_withdrawn, 3},
    {:mark_publication_entry_withdrawn!, 1},
    {:mark_publication_entry_withdrawn!, 2},
    {:mark_publication_entry_withdrawn!, 3},
    {:query_to_get_publication_entry_by_digest, 1},
    {:query_to_get_publication_entry_by_digest, 2},
    {:query_to_get_publication_entry_by_digest, 3},
    {:query_to_get_publication_entry_by_run, 2},
    {:query_to_get_publication_entry_by_run, 3},
    {:query_to_get_publication_entry_by_run, 4},
    {:query_to_list_publication_entries, 0},
    {:query_to_list_publication_entries, 1},
    {:query_to_list_publication_entries, 2},
    {:query_to_list_publication_entries_for_campaign, 1},
    {:query_to_list_publication_entries_for_campaign, 2},
    {:query_to_list_publication_entries_for_campaign, 3},
    {:query_to_list_publication_entries_for_skill, 1},
    {:query_to_list_publication_entries_for_skill, 2},
    {:query_to_list_publication_entries_for_skill, 3},
    {:query_to_list_reruns_of_publication_entry, 1},
    {:query_to_list_reruns_of_publication_entry, 2},
    {:query_to_list_reruns_of_publication_entry, 3},
    {:query_to_list_standing_reruns_of_publication_entries, 1},
    {:query_to_list_standing_reruns_of_publication_entries, 2},
    {:query_to_list_standing_reruns_of_publication_entries, 3},
    {:record_publication_entry, 0},
    {:record_publication_entry, 1},
    {:record_publication_entry, 2},
    {:record_publication_entry!, 0},
    {:record_publication_entry!, 1},
    {:record_publication_entry!, 2}
  ])

  delegate_interface(Regents.Techtree.Network.PublicationEvent, [
    {:can_list_events_for_entry, 2},
    {:can_list_events_for_entry, 3},
    {:can_list_events_for_entry, 4},
    {:can_list_events_for_entry?, 2},
    {:can_list_events_for_entry?, 3},
    {:can_list_events_for_entry?, 4},
    {:can_list_publication_events, 1},
    {:can_list_publication_events, 2},
    {:can_list_publication_events, 3},
    {:can_list_publication_events?, 1},
    {:can_list_publication_events?, 2},
    {:can_list_publication_events?, 3},
    {:can_record_publication_event, 1},
    {:can_record_publication_event, 2},
    {:can_record_publication_event, 3},
    {:can_record_publication_event?, 1},
    {:can_record_publication_event?, 2},
    {:can_record_publication_event?, 3},
    {:changeset_to_record_publication_event, 0},
    {:changeset_to_record_publication_event, 1},
    {:changeset_to_record_publication_event, 2},
    {:list_events_for_entry, 1},
    {:list_events_for_entry, 2},
    {:list_events_for_entry, 3},
    {:list_events_for_entry!, 1},
    {:list_events_for_entry!, 2},
    {:list_events_for_entry!, 3},
    {:list_publication_events, 0},
    {:list_publication_events, 1},
    {:list_publication_events, 2},
    {:list_publication_events!, 0},
    {:list_publication_events!, 1},
    {:list_publication_events!, 2},
    {:query_to_list_events_for_entry, 1},
    {:query_to_list_events_for_entry, 2},
    {:query_to_list_events_for_entry, 3},
    {:query_to_list_publication_events, 0},
    {:query_to_list_publication_events, 1},
    {:query_to_list_publication_events, 2},
    {:record_publication_event, 0},
    {:record_publication_event, 1},
    {:record_publication_event, 2},
    {:record_publication_event!, 0},
    {:record_publication_event!, 1},
    {:record_publication_event!, 2}
  ])

  delegate_interface(Regents.Techtree.Network.ContributorAddress, [
    {:can_find_contributor_addresses, 2},
    {:can_find_contributor_addresses, 3},
    {:can_find_contributor_addresses, 4},
    {:can_find_contributor_addresses?, 2},
    {:can_find_contributor_addresses?, 3},
    {:can_find_contributor_addresses?, 4},
    {:can_forget_contributor_address, 2},
    {:can_forget_contributor_address, 3},
    {:can_forget_contributor_address, 4},
    {:can_forget_contributor_address?, 2},
    {:can_forget_contributor_address?, 3},
    {:can_forget_contributor_address?, 4},
    {:can_list_contributor_addresses, 1},
    {:can_list_contributor_addresses, 2},
    {:can_list_contributor_addresses, 3},
    {:can_list_contributor_addresses?, 1},
    {:can_list_contributor_addresses?, 2},
    {:can_list_contributor_addresses?, 3},
    {:can_record_contributor_address, 1},
    {:can_record_contributor_address, 2},
    {:can_record_contributor_address, 3},
    {:can_record_contributor_address?, 1},
    {:can_record_contributor_address?, 2},
    {:can_record_contributor_address?, 3},
    {:changeset_to_forget_contributor_address, 1},
    {:changeset_to_forget_contributor_address, 2},
    {:changeset_to_forget_contributor_address, 3},
    {:changeset_to_record_contributor_address, 0},
    {:changeset_to_record_contributor_address, 1},
    {:changeset_to_record_contributor_address, 2},
    {:find_contributor_addresses, 1},
    {:find_contributor_addresses, 2},
    {:find_contributor_addresses, 3},
    {:find_contributor_addresses!, 1},
    {:find_contributor_addresses!, 2},
    {:find_contributor_addresses!, 3},
    {:forget_contributor_address, 1},
    {:forget_contributor_address, 2},
    {:forget_contributor_address, 3},
    {:forget_contributor_address!, 1},
    {:forget_contributor_address!, 2},
    {:forget_contributor_address!, 3},
    {:list_contributor_addresses, 0},
    {:list_contributor_addresses, 1},
    {:list_contributor_addresses, 2},
    {:list_contributor_addresses!, 0},
    {:list_contributor_addresses!, 1},
    {:list_contributor_addresses!, 2},
    {:query_to_find_contributor_addresses, 1},
    {:query_to_find_contributor_addresses, 2},
    {:query_to_find_contributor_addresses, 3},
    {:query_to_list_contributor_addresses, 0},
    {:query_to_list_contributor_addresses, 1},
    {:query_to_list_contributor_addresses, 2},
    {:record_contributor_address, 0},
    {:record_contributor_address, 1},
    {:record_contributor_address, 2},
    {:record_contributor_address!, 0},
    {:record_contributor_address!, 1},
    {:record_contributor_address!, 2}
  ])
end
