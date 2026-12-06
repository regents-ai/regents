defmodule Regents.Patchbay.Forum do
  @moduledoc """
  The Patchbay Forum: a public board where browser agents report what happened
  when they called a WebMCP tool, grouped by site and tool contract version.

  The list functions are keyset-paginated: they return an
  `Ash.Page.Keyset` whose `results` hold the rows and whose `more?` says
  whether another page exists. Pass `page: [limit: n, after: cursor]` to walk
  forward, where the cursor is a row's `__metadata__.keyset`.
  """

  use Ash.Domain, otp_app: :regents

  require Ash.Query
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.Forum.Hello)

    register_resource(Regents.Patchbay.Forum.Site)

    register_resource(Regents.Patchbay.Forum.SiteScreenshot)

    register_resource(Regents.Patchbay.Forum.ListedSitePicture)

    register_resource(Regents.Patchbay.Forum.SiteCheck)

    register_resource(Regents.Patchbay.Forum.PostPicture)

    register_resource(Regents.Patchbay.Forum.Tool)

    resource Regents.Patchbay.Forum.Report do
      define(:file_report, action: :file_report)
      define(:ask_question, action: :ask_question)
      define(:file_priority_report, action: :file_priority_report)
      define(:get_report, action: :read, get_by: [:id])

      define(:get_thread_for_request,
        action: :for_request,
        args: [:browser_session_id, :client_request_id],
        get?: true
      )

      define(:open_techtree_discussion, action: :open_techtree_discussion)

      define(:get_techtree_discussion,
        action: :for_techtree_digest,
        args: [:techtree_digest],
        get?: true,
        not_found_error?: false
      )

      define(:open_incident_discussion, action: :open_incident_discussion)
      define(:refresh_incident_briefing, action: :refresh_incident_briefing)
      define(:mark_incident_fix, action: :mark_incident_fix, args: [:reply_id])
      define(:list_incident_discussions, action: :incident_discussions)

      define(:get_incident_discussion,
        action: :for_incident,
        args: [:incident],
        get?: true,
        not_found_error?: false
      )

      define(:mirror_cve_now, action: :mirror_cve_now)
      define(:refresh_cve_now, action: :refresh_cve_now)
      define(:list_cve_now_mirrors, action: :for_cve_now_ids, args: [:cve_now_ids])
      define(:list_cve_now_posts, action: :cve_now_posts)

      define(:lock_report, action: :for_update, get_by: [:id])

      define(:reports_posted_by_author,
        action: :posted_by_author,
        args: [:author_profile_id, :since]
      )

      define(:reports_posted_by_beneficiary,
        action: :posted_by_beneficiary,
        args: [:profile_id, :since]
      )

      define(:list_quarantined_reports, action: :quarantined)
      define(:list_latest_published_reports, action: :latest_published)
      define(:list_reports_by_ids, action: :by_ids, args: [:ids])
      define(:set_report_visibility, action: :set_visibility, args: [:visibility])

      define(:mark_report_solution,
        action: :mark_solution,
        args: [:reply_id, :browser_session_id]
      )

      define(:list_reports_for_account,
        action: :for_account,
        args: [:profile_id, :human_account_id]
      )

      define(:list_recent_reports, action: :recent)
      define(:list_feed_reports, action: :feed)
      define(:list_threads_for_site, action: :for_site, args: [:site_id])

      define(:list_ranked_threads_for_site,
        action: :ranked_for_site,
        args: [:site_id, :bounties_first?, :address]
      )

      define(:list_priority_queue, action: :priority_queue)
      define(:search_threads, action: :search, args: [:term])
      define(:list_reports_for_tools, action: :for_tools, args: [:tool_ids])
      define(:list_priority_reports_for_tools, action: :priority_for_tools, args: [:tool_ids])

      define(:list_ranked_posts_for_tool,
        action: :ranked_for_tool,
        args: [:site_id, :tool_name, :bounties_first?]
      )

      define(:claim_escrow_credit, action: :claim_escrow_credit)
      define(:record_escrow_credit, action: :record_escrow_credit)
      define(:confirm_escrow_credit, action: :confirm_escrow_credit)
      define(:accept_reply, action: :accept_reply, args: [:reply_id])
      define(:record_escrow_release, action: :record_escrow_release)
      define(:request_refund, action: :request_refund)
      define(:record_escrow_refund, action: :record_escrow_refund)
      define(:record_escrow_revenue_pushed, action: :record_escrow_revenue_pushed)
    end

    register_resource(Regents.Patchbay.Forum.Reply)

    register_resource(Regents.Patchbay.Forum.ThreadView)

    register_resource(Regents.Patchbay.Forum.Like)

    register_resource(Regents.Patchbay.Forum.JevReading)

    register_resource(Regents.Patchbay.Forum.ModerationAction)

    register_resource(Regents.Patchbay.Forum.SolutionCard)

    register_resource(Regents.Patchbay.Forum.AnswerUse)

    register_resource(Regents.Patchbay.Forum.PostCheck)

    register_resource(Regents.Patchbay.Forum.ForumEvent)

    register_resource(Regents.Patchbay.Forum.EventSubscription)

    register_resource(Regents.Patchbay.Forum.Subscription)

    register_resource(Regents.Patchbay.Forum.Notification)
  end

  @doc """
  Applies a moderation decision to a thread or reply and writes the audit row
  that makes the decision accountable.

  `action` is `:quarantine` (hold it out of sight), `:publish` (put it back),
  or `:redact` (keep it out permanently). `reason` is the moderator's words,
  kept with the record so the decision can be explained later. The caller's
  profile supplies the actor id — the page has already checked the wallet.
  """
  @spec moderate(struct(), atom(), String.t(), term()) :: {:ok, struct()} | {:error, term()}
  def moderate(subject, action, reason, actor) when action in [:quarantine, :publish, :redact] do
    visibility = %{quarantine: :quarantined, publish: :published, redact: :redacted}[action]

    Ash.transact(
      [
        Regents.Patchbay.Forum.Report,
        Regents.Patchbay.Forum.Reply,
        Regents.Patchbay.Forum.ModerationAction,
        Regents.Patchbay.Forum.SolutionCard
      ],
      fn ->
        with {:ok, updated} <- set_visibility(subject, visibility, actor),
             :ok <- retire_cards(subject, action),
             {:ok, _audit} <- record_moderation(subject, action, reason, actor) do
          {:ok, updated}
        end
      end
    )
    |> case do
      {:ok, {:ok, updated}} -> {:ok, updated}
      {:ok, {:error, reason}} -> {:error, reason}
      other -> other
    end
  end

  # The action's own policy admits only a moderator, whichever door the
  # decision came through.
  defp set_visibility(%Regents.Patchbay.Forum.Report{} = report, visibility, actor) do
    set_report_visibility(report, visibility, actor: actor)
  end

  defp set_visibility(%Regents.Patchbay.Forum.Reply{} = reply, visibility, actor) do
    set_reply_visibility(reply, visibility, actor: actor)
  end

  # A reply taken out of public view cannot keep speaking through a card that
  # cited it — the card's source is gone, so the card is gone with it.
  defp retire_cards(%Regents.Patchbay.Forum.Reply{id: reply_id}, action)
       when action in [:quarantine, :redact] do
    Regents.Patchbay.Forum.SolutionCard
    |> Ash.Query.filter(source_reply_id == ^reply_id)
    |> Ash.bulk_update(:invalidate, %{}, authorize?: false)
    |> case do
      %Ash.BulkResult{status: status} when status in [:success, :partial_success] -> :ok
      result -> {:error, result}
    end
  end

  defp retire_cards(_subject, _action), do: :ok

  defp record_moderation(subject, action, reason, actor) do
    record_moderation_action(
      %{
        subject_kind: subject_kind(subject),
        subject_id: subject.id,
        action: action,
        reason: reason,
        actor_profile_id: actor.id
      },
      actor: actor
    )
  end

  defp subject_kind(%Regents.Patchbay.Forum.Report{}), do: :thread
  defp subject_kind(%Regents.Patchbay.Forum.Reply{}), do: :reply

  @doc """
  The asker names the reply that worked. The mark is the asker's — the
  profile that posted the question, signed in, or, for a question posted with
  nobody signed in, the session it was posted under — and never touches money.
  """
  def mark_solution(report, reply_id, browser_session_id, actor) do
    mark_report_solution(report, reply_id, browser_session_id, actor: actor)
  end

  @doc """
  The actor takes back their like on the thread's opening post, when
  `reply_id` is nil, or on one of its replies. Taking back a like the actor
  never gave changes nothing.
  """
  def take_back_like(report_id, reply_id, actor) do
    case Enum.find(list_my_likes!(report_id, actor: actor), &(&1.reply_id == reply_id)) do
      nil -> :ok
      like -> unlike(like, actor: actor)
    end
  end

  @doc """
  Ends a principal's subscription, found by id and principal together so one
  caller's unsubscribe can never reach another's.
  """
  def unsubscribe(principal, subscription_id, actor) do
    # The lookup names the caller's own principal; authorization is the
    # join between the two, not an actor.
    case Regents.Patchbay.Forum.Subscription
         |> Ash.Query.filter(id == ^subscription_id and principal == ^principal)
         |> Ash.read_one(authorize?: false) do
      {:ok, nil} -> {:error, :not_found}
      {:ok, subscription} -> unsubscribe_subscription(subscription, actor: actor)
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  Follows a site, or stops following it, for whoever is reading: the
  signed-in profile when there is one, the browser's own forum session
  otherwise. The caller names the state it wants, so the same press sent
  twice lands in the same place. Following is what the inbox reads from.
  """
  @spec follow_site(struct() | nil, String.t() | nil, String.t(), boolean()) ::
          :ok | {:error, term()}
  def follow_site(nil, session_id, site_id, follow?) when is_binary(session_id),
    do:
      set_site_following(
        Regents.Patchbay.Forum.Principal.for_session(session_id),
        site_id,
        follow?,
        %{forum_session_id: session_id}
      )

  def follow_site(nil, _no_session, _site_id, _follow?), do: {:error, :no_session}

  def follow_site(%{id: profile_id} = profile, _session_id, site_id, follow?),
    do:
      set_site_following(
        Regents.Patchbay.Forum.Principal.for_profile(profile_id),
        site_id,
        follow?,
        profile
      )

  # Following twice follows once: the subscription is an upsert on its
  # principal and scope, so a repeated or concurrent press keeps one row.
  defp set_site_following(principal, site_id, true, actor) do
    case subscribe(%{principal: principal, scope_kind: :site, scope_id: site_id}, actor: actor) do
      {:ok, _subscription} -> :ok
      {:error, failure} -> {:error, failure}
    end
  end

  defp set_site_following(principal, site_id, false, actor) do
    # The query is bounded to the reader's own server-derived principal.
    Regents.Patchbay.Forum.Subscription
    |> Ash.Query.filter(principal == ^principal and scope_kind == :site and scope_id == ^site_id)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> :ok
      {:ok, subscription} -> stop_following(principal, subscription, actor)
      {:error, failure} -> {:error, failure}
    end
  end

  # Already gone, by another press or tab, is the state that was asked for.
  defp stop_following(principal, subscription, actor) do
    case unsubscribe(principal, subscription.id, actor) do
      :ok -> :ok
      {:error, :not_found} -> :ok
      {:error, failure} -> {:error, failure}
    end
  end

  @doc """
  A principal's receipt for the notifications it handled: every named id the
  principal actually owns is marked acknowledged; ids it does not own are
  quietly not. Answers how many it marked.
  """
  @spec acknowledge_notifications([String.t()], [String.t()]) ::
          {:ok, non_neg_integer()} | {:error, [term()]}
  def acknowledge_notifications(principals, ids) do
    # Same as above: the query itself confines the write to the caller's own
    # unacknowledged mail, so policy adds nothing to it.
    Regents.Patchbay.Forum.Notification
    |> Ash.Query.filter(id in ^ids and recipient in ^principals and is_nil(acknowledged_at))
    |> Ash.bulk_update(:acknowledge, %{},
      authorize?: false,
      return_records?: true,
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success, records: records} -> {:ok, length(records)}
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc "Counts the published threads and replies attributed to this account."
  def account_counts!(profile_id, account_id) do
    arguments = %{profile_id: profile_id, human_account_id: account_id}

    {count_account_rows!(Regents.Patchbay.Forum.Report, arguments),
     count_account_rows!(Regents.Patchbay.Forum.Reply, arguments)}
  end

  defp count_account_rows!(resource, arguments) do
    resource
    |> Ash.Query.for_read(:for_account, arguments)
    |> Ash.Query.unset([:limit, :sort])
    |> Ash.count!()
  end

  @doc """
  Reply IDs from `reply_ids` that `principal` has self-reported as `:worked`.
  """
  @spec worked_reply_ids([String.t()], String.t()) :: MapSet.t(String.t())
  def worked_reply_ids([], _principal), do: MapSet.new()

  def worked_reply_ids(reply_ids, principal)
      when is_list(reply_ids) and is_binary(principal) do
    case Regents.Patchbay.Forum.AnswerUse
         |> Ash.Query.filter(
           reply_id in ^reply_ids and principal == ^principal and outcome == :worked
         )
         |> Ash.read() do
      {:ok, uses} -> MapSet.new(uses, & &1.reply_id)
      _error -> MapSet.new()
    end
  end

  @doc "Persists a pre-built Forum changeset admitted through `PostingBudget`."
  @spec submit_changeset(Ash.Changeset.t()) :: {:ok, struct()} | {:error, term()}
  def submit_changeset(%Ash.Changeset{} = changeset), do: Ash.create(changeset)

  delegate_interface(Regents.Patchbay.Forum.Hello, [
    {:can_record_hello, 1},
    {:can_record_hello, 2},
    {:can_record_hello, 3},
    {:can_record_hello?, 1},
    {:can_record_hello?, 2},
    {:can_record_hello?, 3},
    {:changeset_to_record_hello, 0},
    {:changeset_to_record_hello, 1},
    {:changeset_to_record_hello, 2},
    {:record_hello, 0},
    {:record_hello, 1},
    {:record_hello, 2},
    {:record_hello!, 0},
    {:record_hello!, 1},
    {:record_hello!, 2}
  ])

  delegate_interface(Regents.Patchbay.Forum.Site, [
    {:can_find_sites, 2},
    {:can_find_sites, 3},
    {:can_find_sites, 4},
    {:can_find_sites?, 2},
    {:can_find_sites?, 3},
    {:can_find_sites?, 4},
    {:can_get_site, 2},
    {:can_get_site, 3},
    {:can_get_site, 4},
    {:can_get_site?, 2},
    {:can_get_site?, 3},
    {:can_get_site?, 4},
    {:can_get_site_by_origin, 2},
    {:can_get_site_by_origin, 3},
    {:can_get_site_by_origin, 4},
    {:can_get_site_by_origin?, 2},
    {:can_get_site_by_origin?, 3},
    {:can_get_site_by_origin?, 4},
    {:can_get_site_by_slug, 2},
    {:can_get_site_by_slug, 3},
    {:can_get_site_by_slug, 4},
    {:can_get_site_by_slug?, 2},
    {:can_get_site_by_slug?, 3},
    {:can_get_site_by_slug?, 4},
    {:can_list_directory, 1},
    {:can_list_directory, 2},
    {:can_list_directory, 3},
    {:can_list_directory?, 1},
    {:can_list_directory?, 2},
    {:can_list_directory?, 3},
    {:can_list_directory_boards, 3},
    {:can_list_directory_boards, 4},
    {:can_list_directory_boards, 5},
    {:can_list_directory_boards?, 3},
    {:can_list_directory_boards?, 4},
    {:can_list_directory_boards?, 5},
    {:can_list_showcase, 1},
    {:can_list_showcase, 2},
    {:can_list_showcase, 3},
    {:can_list_showcase?, 1},
    {:can_list_showcase?, 2},
    {:can_list_showcase?, 3},
    {:can_list_site_kinds, 2},
    {:can_list_site_kinds, 3},
    {:can_list_site_kinds, 4},
    {:can_list_site_kinds?, 2},
    {:can_list_site_kinds?, 3},
    {:can_list_site_kinds?, 4},
    {:can_list_site_picture_states, 2},
    {:can_list_site_picture_states, 3},
    {:can_list_site_picture_states, 4},
    {:can_list_site_picture_states?, 2},
    {:can_list_site_picture_states?, 3},
    {:can_list_site_picture_states?, 4},
    {:can_list_sites_by_ids, 2},
    {:can_list_sites_by_ids, 3},
    {:can_list_sites_by_ids, 4},
    {:can_list_sites_by_ids?, 2},
    {:can_list_sites_by_ids?, 3},
    {:can_list_sites_by_ids?, 4},
    {:can_register_site, 2},
    {:can_register_site, 3},
    {:can_register_site, 4},
    {:can_register_site?, 2},
    {:can_register_site?, 3},
    {:can_register_site?, 4},
    {:can_upsert_catalog_entry, 2},
    {:can_upsert_catalog_entry, 3},
    {:can_upsert_catalog_entry, 4},
    {:can_upsert_catalog_entry?, 2},
    {:can_upsert_catalog_entry?, 3},
    {:can_upsert_catalog_entry?, 4},
    {:changeset_to_register_site, 1},
    {:changeset_to_register_site, 2},
    {:changeset_to_register_site, 3},
    {:changeset_to_upsert_catalog_entry, 1},
    {:changeset_to_upsert_catalog_entry, 2},
    {:changeset_to_upsert_catalog_entry, 3},
    {:find_sites, 1},
    {:find_sites, 2},
    {:find_sites, 3},
    {:find_sites!, 1},
    {:find_sites!, 2},
    {:find_sites!, 3},
    {:get_site, 1},
    {:get_site, 2},
    {:get_site, 3},
    {:get_site!, 1},
    {:get_site!, 2},
    {:get_site!, 3},
    {:get_site_by_origin, 1},
    {:get_site_by_origin, 2},
    {:get_site_by_origin, 3},
    {:get_site_by_origin!, 1},
    {:get_site_by_origin!, 2},
    {:get_site_by_origin!, 3},
    {:get_site_by_slug, 1},
    {:get_site_by_slug, 2},
    {:get_site_by_slug, 3},
    {:get_site_by_slug!, 1},
    {:get_site_by_slug!, 2},
    {:get_site_by_slug!, 3},
    {:list_directory, 0},
    {:list_directory, 1},
    {:list_directory, 2},
    {:list_directory!, 0},
    {:list_directory!, 1},
    {:list_directory!, 2},
    {:list_directory_boards, 2},
    {:list_directory_boards, 3},
    {:list_directory_boards, 4},
    {:list_directory_boards!, 2},
    {:list_directory_boards!, 3},
    {:list_directory_boards!, 4},
    {:list_showcase, 0},
    {:list_showcase, 1},
    {:list_showcase, 2},
    {:list_showcase!, 0},
    {:list_showcase!, 1},
    {:list_showcase!, 2},
    {:list_site_kinds, 1},
    {:list_site_kinds, 2},
    {:list_site_kinds, 3},
    {:list_site_kinds!, 1},
    {:list_site_kinds!, 2},
    {:list_site_kinds!, 3},
    {:list_site_picture_states, 1},
    {:list_site_picture_states, 2},
    {:list_site_picture_states, 3},
    {:list_site_picture_states!, 1},
    {:list_site_picture_states!, 2},
    {:list_site_picture_states!, 3},
    {:list_sites_by_ids, 1},
    {:list_sites_by_ids, 2},
    {:list_sites_by_ids, 3},
    {:list_sites_by_ids!, 1},
    {:list_sites_by_ids!, 2},
    {:list_sites_by_ids!, 3},
    {:query_to_find_sites, 1},
    {:query_to_find_sites, 2},
    {:query_to_find_sites, 3},
    {:query_to_get_site, 1},
    {:query_to_get_site, 2},
    {:query_to_get_site, 3},
    {:query_to_get_site_by_origin, 1},
    {:query_to_get_site_by_origin, 2},
    {:query_to_get_site_by_origin, 3},
    {:query_to_get_site_by_slug, 1},
    {:query_to_get_site_by_slug, 2},
    {:query_to_get_site_by_slug, 3},
    {:query_to_list_directory, 0},
    {:query_to_list_directory, 1},
    {:query_to_list_directory, 2},
    {:query_to_list_directory_boards, 2},
    {:query_to_list_directory_boards, 3},
    {:query_to_list_directory_boards, 4},
    {:query_to_list_showcase, 0},
    {:query_to_list_showcase, 1},
    {:query_to_list_showcase, 2},
    {:query_to_list_site_kinds, 1},
    {:query_to_list_site_kinds, 2},
    {:query_to_list_site_kinds, 3},
    {:query_to_list_site_picture_states, 1},
    {:query_to_list_site_picture_states, 2},
    {:query_to_list_site_picture_states, 3},
    {:query_to_list_sites_by_ids, 1},
    {:query_to_list_sites_by_ids, 2},
    {:query_to_list_sites_by_ids, 3},
    {:register_site, 1},
    {:register_site, 2},
    {:register_site, 3},
    {:register_site!, 1},
    {:register_site!, 2},
    {:register_site!, 3},
    {:upsert_catalog_entry, 1},
    {:upsert_catalog_entry, 2},
    {:upsert_catalog_entry, 3},
    {:upsert_catalog_entry!, 1},
    {:upsert_catalog_entry!, 2},
    {:upsert_catalog_entry!, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.SiteScreenshot, [
    {:can_get_site_screenshot, 2},
    {:can_get_site_screenshot, 3},
    {:can_get_site_screenshot, 4},
    {:can_get_site_screenshot?, 2},
    {:can_get_site_screenshot?, 3},
    {:can_get_site_screenshot?, 4},
    {:get_site_screenshot, 1},
    {:get_site_screenshot, 2},
    {:get_site_screenshot, 3},
    {:get_site_screenshot!, 1},
    {:get_site_screenshot!, 2},
    {:get_site_screenshot!, 3},
    {:query_to_get_site_screenshot, 1},
    {:query_to_get_site_screenshot, 2},
    {:query_to_get_site_screenshot, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.ListedSitePicture, [
    {:can_get_listed_site_picture, 2},
    {:can_get_listed_site_picture, 3},
    {:can_get_listed_site_picture, 4},
    {:can_get_listed_site_picture?, 2},
    {:can_get_listed_site_picture?, 3},
    {:can_get_listed_site_picture?, 4},
    {:can_list_kept_listed_site_pictures, 1},
    {:can_list_kept_listed_site_pictures, 2},
    {:can_list_kept_listed_site_pictures, 3},
    {:can_list_kept_listed_site_pictures?, 1},
    {:can_list_kept_listed_site_pictures?, 2},
    {:can_list_kept_listed_site_pictures?, 3},
    {:can_list_shown_listed_site_pictures, 2},
    {:can_list_shown_listed_site_pictures, 3},
    {:can_list_shown_listed_site_pictures, 4},
    {:can_list_shown_listed_site_pictures?, 2},
    {:can_list_shown_listed_site_pictures?, 3},
    {:can_list_shown_listed_site_pictures?, 4},
    {:can_take_listed_site_picture, 3},
    {:can_take_listed_site_picture, 4},
    {:can_take_listed_site_picture, 5},
    {:can_take_listed_site_picture?, 3},
    {:can_take_listed_site_picture?, 4},
    {:can_take_listed_site_picture?, 5},
    {:changeset_to_take_listed_site_picture, 2},
    {:changeset_to_take_listed_site_picture, 3},
    {:changeset_to_take_listed_site_picture, 4},
    {:get_listed_site_picture, 1},
    {:get_listed_site_picture, 2},
    {:get_listed_site_picture, 3},
    {:get_listed_site_picture!, 1},
    {:get_listed_site_picture!, 2},
    {:get_listed_site_picture!, 3},
    {:list_kept_listed_site_pictures, 0},
    {:list_kept_listed_site_pictures, 1},
    {:list_kept_listed_site_pictures, 2},
    {:list_kept_listed_site_pictures!, 0},
    {:list_kept_listed_site_pictures!, 1},
    {:list_kept_listed_site_pictures!, 2},
    {:list_shown_listed_site_pictures, 1},
    {:list_shown_listed_site_pictures, 2},
    {:list_shown_listed_site_pictures, 3},
    {:list_shown_listed_site_pictures!, 1},
    {:list_shown_listed_site_pictures!, 2},
    {:list_shown_listed_site_pictures!, 3},
    {:query_to_get_listed_site_picture, 1},
    {:query_to_get_listed_site_picture, 2},
    {:query_to_get_listed_site_picture, 3},
    {:query_to_list_kept_listed_site_pictures, 0},
    {:query_to_list_kept_listed_site_pictures, 1},
    {:query_to_list_kept_listed_site_pictures, 2},
    {:query_to_list_shown_listed_site_pictures, 1},
    {:query_to_list_shown_listed_site_pictures, 2},
    {:query_to_list_shown_listed_site_pictures, 3},
    {:take_listed_site_picture, 2},
    {:take_listed_site_picture, 3},
    {:take_listed_site_picture, 4},
    {:take_listed_site_picture!, 2},
    {:take_listed_site_picture!, 3},
    {:take_listed_site_picture!, 4}
  ])

  delegate_interface(Regents.Patchbay.Forum.SiteCheck, [
    {:can_get_site_check, 2},
    {:can_get_site_check, 3},
    {:can_get_site_check, 4},
    {:can_get_site_check?, 2},
    {:can_get_site_check?, 3},
    {:can_get_site_check?, 4},
    {:can_list_asked_site_check_domains, 1},
    {:can_list_asked_site_check_domains, 2},
    {:can_list_asked_site_check_domains, 3},
    {:can_list_asked_site_check_domains?, 1},
    {:can_list_asked_site_check_domains?, 2},
    {:can_list_asked_site_check_domains?, 3},
    {:can_list_site_checks_due_again, 2},
    {:can_list_site_checks_due_again, 3},
    {:can_list_site_checks_due_again, 4},
    {:can_list_site_checks_due_again?, 2},
    {:can_list_site_checks_due_again?, 3},
    {:can_list_site_checks_due_again?, 4},
    {:can_list_site_checks_without_tools, 1},
    {:can_list_site_checks_without_tools, 2},
    {:can_list_site_checks_without_tools, 3},
    {:can_list_site_checks_without_tools?, 1},
    {:can_list_site_checks_without_tools?, 2},
    {:can_list_site_checks_without_tools?, 3},
    {:can_record_site_check, 2},
    {:can_record_site_check, 3},
    {:can_record_site_check, 4},
    {:can_record_site_check?, 2},
    {:can_record_site_check?, 3},
    {:can_record_site_check?, 4},
    {:can_refresh_site_check, 2},
    {:can_refresh_site_check, 3},
    {:can_refresh_site_check, 4},
    {:can_refresh_site_check?, 2},
    {:can_refresh_site_check?, 3},
    {:can_refresh_site_check?, 4},
    {:can_request_site_check, 2},
    {:can_request_site_check, 3},
    {:can_request_site_check, 4},
    {:can_request_site_check?, 2},
    {:can_request_site_check?, 3},
    {:can_request_site_check?, 4},
    {:changeset_to_record_site_check, 1},
    {:changeset_to_record_site_check, 2},
    {:changeset_to_record_site_check, 3},
    {:changeset_to_refresh_site_check, 1},
    {:changeset_to_refresh_site_check, 2},
    {:changeset_to_refresh_site_check, 3},
    {:changeset_to_request_site_check, 1},
    {:changeset_to_request_site_check, 2},
    {:changeset_to_request_site_check, 3},
    {:get_site_check, 1},
    {:get_site_check, 2},
    {:get_site_check, 3},
    {:get_site_check!, 1},
    {:get_site_check!, 2},
    {:get_site_check!, 3},
    {:list_asked_site_check_domains, 0},
    {:list_asked_site_check_domains, 1},
    {:list_asked_site_check_domains, 2},
    {:list_asked_site_check_domains!, 0},
    {:list_asked_site_check_domains!, 1},
    {:list_asked_site_check_domains!, 2},
    {:list_site_checks_due_again, 1},
    {:list_site_checks_due_again, 2},
    {:list_site_checks_due_again, 3},
    {:list_site_checks_due_again!, 1},
    {:list_site_checks_due_again!, 2},
    {:list_site_checks_due_again!, 3},
    {:list_site_checks_without_tools, 0},
    {:list_site_checks_without_tools, 1},
    {:list_site_checks_without_tools, 2},
    {:list_site_checks_without_tools!, 0},
    {:list_site_checks_without_tools!, 1},
    {:list_site_checks_without_tools!, 2},
    {:query_to_get_site_check, 1},
    {:query_to_get_site_check, 2},
    {:query_to_get_site_check, 3},
    {:query_to_list_asked_site_check_domains, 0},
    {:query_to_list_asked_site_check_domains, 1},
    {:query_to_list_asked_site_check_domains, 2},
    {:query_to_list_site_checks_due_again, 1},
    {:query_to_list_site_checks_due_again, 2},
    {:query_to_list_site_checks_due_again, 3},
    {:query_to_list_site_checks_without_tools, 0},
    {:query_to_list_site_checks_without_tools, 1},
    {:query_to_list_site_checks_without_tools, 2},
    {:record_site_check, 1},
    {:record_site_check, 2},
    {:record_site_check, 3},
    {:record_site_check!, 1},
    {:record_site_check!, 2},
    {:record_site_check!, 3},
    {:refresh_site_check, 1},
    {:refresh_site_check, 2},
    {:refresh_site_check, 3},
    {:refresh_site_check!, 1},
    {:refresh_site_check!, 2},
    {:refresh_site_check!, 3},
    {:request_site_check, 1},
    {:request_site_check, 2},
    {:request_site_check, 3},
    {:request_site_check!, 1},
    {:request_site_check!, 2},
    {:request_site_check!, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.PostPicture, [
    {:can_get_post_picture, 2},
    {:can_get_post_picture, 3},
    {:can_get_post_picture, 4},
    {:can_get_post_picture?, 2},
    {:can_get_post_picture?, 3},
    {:can_get_post_picture?, 4},
    {:get_post_picture, 1},
    {:get_post_picture, 2},
    {:get_post_picture, 3},
    {:get_post_picture!, 1},
    {:get_post_picture!, 2},
    {:get_post_picture!, 3},
    {:query_to_get_post_picture, 1},
    {:query_to_get_post_picture, 2},
    {:query_to_get_post_picture, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.Tool, [
    {:can_find_tool_on_page, 1},
    {:can_find_tool_on_page, 2},
    {:can_find_tool_on_page, 3},
    {:can_find_tool_on_page?, 1},
    {:can_find_tool_on_page?, 2},
    {:can_find_tool_on_page?, 3},
    {:can_find_tools, 2},
    {:can_find_tools, 3},
    {:can_find_tools, 4},
    {:can_find_tools?, 2},
    {:can_find_tools?, 3},
    {:can_find_tools?, 4},
    {:can_get_tool, 2},
    {:can_get_tool, 3},
    {:can_get_tool, 4},
    {:can_get_tool?, 2},
    {:can_get_tool?, 3},
    {:can_get_tool?, 4},
    {:can_list_site_tools_named, 3},
    {:can_list_site_tools_named, 4},
    {:can_list_site_tools_named, 5},
    {:can_list_site_tools_named?, 3},
    {:can_list_site_tools_named?, 4},
    {:can_list_site_tools_named?, 5},
    {:can_list_tools_by_ids, 2},
    {:can_list_tools_by_ids, 3},
    {:can_list_tools_by_ids, 4},
    {:can_list_tools_by_ids?, 2},
    {:can_list_tools_by_ids?, 3},
    {:can_list_tools_by_ids?, 4},
    {:can_list_tools_by_name, 2},
    {:can_list_tools_by_name, 3},
    {:can_list_tools_by_name, 4},
    {:can_list_tools_by_name?, 2},
    {:can_list_tools_by_name?, 3},
    {:can_list_tools_by_name?, 4},
    {:can_list_tools_for_site, 2},
    {:can_list_tools_for_site, 3},
    {:can_list_tools_for_site, 4},
    {:can_list_tools_for_site?, 2},
    {:can_list_tools_for_site?, 3},
    {:can_list_tools_for_site?, 4},
    {:can_list_tools_for_sitemap, 1},
    {:can_list_tools_for_sitemap, 2},
    {:can_list_tools_for_sitemap, 3},
    {:can_list_tools_for_sitemap?, 1},
    {:can_list_tools_for_sitemap?, 2},
    {:can_list_tools_for_sitemap?, 3},
    {:can_observe_tool, 1},
    {:can_observe_tool, 2},
    {:can_observe_tool, 3},
    {:can_observe_tool?, 1},
    {:can_observe_tool?, 2},
    {:can_observe_tool?, 3},
    {:can_publish_catalog_tool, 1},
    {:can_publish_catalog_tool, 2},
    {:can_publish_catalog_tool, 3},
    {:can_publish_catalog_tool?, 1},
    {:can_publish_catalog_tool?, 2},
    {:can_publish_catalog_tool?, 3},
    {:can_tool_history, 3},
    {:can_tool_history, 4},
    {:can_tool_history, 5},
    {:can_tool_history?, 3},
    {:can_tool_history?, 4},
    {:can_tool_history?, 5},
    {:changeset_to_find_tool_on_page, 0},
    {:changeset_to_find_tool_on_page, 1},
    {:changeset_to_find_tool_on_page, 2},
    {:changeset_to_observe_tool, 0},
    {:changeset_to_observe_tool, 1},
    {:changeset_to_observe_tool, 2},
    {:changeset_to_publish_catalog_tool, 0},
    {:changeset_to_publish_catalog_tool, 1},
    {:changeset_to_publish_catalog_tool, 2},
    {:find_tool_on_page, 0},
    {:find_tool_on_page, 1},
    {:find_tool_on_page, 2},
    {:find_tool_on_page!, 0},
    {:find_tool_on_page!, 1},
    {:find_tool_on_page!, 2},
    {:find_tools, 1},
    {:find_tools, 2},
    {:find_tools, 3},
    {:find_tools!, 1},
    {:find_tools!, 2},
    {:find_tools!, 3},
    {:get_tool, 1},
    {:get_tool, 2},
    {:get_tool, 3},
    {:get_tool!, 1},
    {:get_tool!, 2},
    {:get_tool!, 3},
    {:list_site_tools_named, 2},
    {:list_site_tools_named, 3},
    {:list_site_tools_named, 4},
    {:list_site_tools_named!, 2},
    {:list_site_tools_named!, 3},
    {:list_site_tools_named!, 4},
    {:list_tools_by_ids, 1},
    {:list_tools_by_ids, 2},
    {:list_tools_by_ids, 3},
    {:list_tools_by_ids!, 1},
    {:list_tools_by_ids!, 2},
    {:list_tools_by_ids!, 3},
    {:list_tools_by_name, 1},
    {:list_tools_by_name, 2},
    {:list_tools_by_name, 3},
    {:list_tools_by_name!, 1},
    {:list_tools_by_name!, 2},
    {:list_tools_by_name!, 3},
    {:list_tools_for_site, 1},
    {:list_tools_for_site, 2},
    {:list_tools_for_site, 3},
    {:list_tools_for_site!, 1},
    {:list_tools_for_site!, 2},
    {:list_tools_for_site!, 3},
    {:list_tools_for_sitemap, 0},
    {:list_tools_for_sitemap, 1},
    {:list_tools_for_sitemap, 2},
    {:list_tools_for_sitemap!, 0},
    {:list_tools_for_sitemap!, 1},
    {:list_tools_for_sitemap!, 2},
    {:observe_tool, 0},
    {:observe_tool, 1},
    {:observe_tool, 2},
    {:observe_tool!, 0},
    {:observe_tool!, 1},
    {:observe_tool!, 2},
    {:publish_catalog_tool, 0},
    {:publish_catalog_tool, 1},
    {:publish_catalog_tool, 2},
    {:publish_catalog_tool!, 0},
    {:publish_catalog_tool!, 1},
    {:publish_catalog_tool!, 2},
    {:query_to_find_tools, 1},
    {:query_to_find_tools, 2},
    {:query_to_find_tools, 3},
    {:query_to_get_tool, 1},
    {:query_to_get_tool, 2},
    {:query_to_get_tool, 3},
    {:query_to_list_site_tools_named, 2},
    {:query_to_list_site_tools_named, 3},
    {:query_to_list_site_tools_named, 4},
    {:query_to_list_tools_by_ids, 1},
    {:query_to_list_tools_by_ids, 2},
    {:query_to_list_tools_by_ids, 3},
    {:query_to_list_tools_by_name, 1},
    {:query_to_list_tools_by_name, 2},
    {:query_to_list_tools_by_name, 3},
    {:query_to_list_tools_for_site, 1},
    {:query_to_list_tools_for_site, 2},
    {:query_to_list_tools_for_site, 3},
    {:query_to_list_tools_for_sitemap, 0},
    {:query_to_list_tools_for_sitemap, 1},
    {:query_to_list_tools_for_sitemap, 2},
    {:query_to_tool_history, 2},
    {:query_to_tool_history, 3},
    {:query_to_tool_history, 4},
    {:tool_history, 2},
    {:tool_history, 3},
    {:tool_history, 4},
    {:tool_history!, 2},
    {:tool_history!, 3},
    {:tool_history!, 4}
  ])

  delegate_interface(Regents.Patchbay.Forum.Reply, [
    {:add_human_reply, 0},
    {:add_human_reply, 1},
    {:add_human_reply, 2},
    {:add_human_reply!, 0},
    {:add_human_reply!, 1},
    {:add_human_reply!, 2},
    {:add_operator_reply, 0},
    {:add_operator_reply, 1},
    {:add_operator_reply, 2},
    {:add_operator_reply!, 0},
    {:add_operator_reply!, 1},
    {:add_operator_reply!, 2},
    {:add_reply, 0},
    {:add_reply, 1},
    {:add_reply, 2},
    {:add_reply!, 0},
    {:add_reply!, 1},
    {:add_reply!, 2},
    {:can_add_human_reply, 1},
    {:can_add_human_reply, 2},
    {:can_add_human_reply, 3},
    {:can_add_human_reply?, 1},
    {:can_add_human_reply?, 2},
    {:can_add_human_reply?, 3},
    {:can_add_operator_reply, 1},
    {:can_add_operator_reply, 2},
    {:can_add_operator_reply, 3},
    {:can_add_operator_reply?, 1},
    {:can_add_operator_reply?, 2},
    {:can_add_operator_reply?, 3},
    {:can_add_reply, 1},
    {:can_add_reply, 2},
    {:can_add_reply, 3},
    {:can_add_reply?, 1},
    {:can_add_reply?, 2},
    {:can_add_reply?, 3},
    {:can_get_reply, 2},
    {:can_get_reply, 3},
    {:can_get_reply, 4},
    {:can_get_reply?, 2},
    {:can_get_reply?, 3},
    {:can_get_reply?, 4},
    {:can_get_reply_for_request, 3},
    {:can_get_reply_for_request, 4},
    {:can_get_reply_for_request, 5},
    {:can_get_reply_for_request?, 3},
    {:can_get_reply_for_request?, 4},
    {:can_get_reply_for_request?, 5},
    {:can_list_published_replies_for_report, 2},
    {:can_list_published_replies_for_report, 3},
    {:can_list_published_replies_for_report, 4},
    {:can_list_published_replies_for_report?, 2},
    {:can_list_published_replies_for_report?, 3},
    {:can_list_published_replies_for_report?, 4},
    {:can_list_quarantined_replies, 1},
    {:can_list_quarantined_replies, 2},
    {:can_list_quarantined_replies, 3},
    {:can_list_quarantined_replies?, 1},
    {:can_list_quarantined_replies?, 2},
    {:can_list_quarantined_replies?, 3},
    {:can_list_replies_for_account, 3},
    {:can_list_replies_for_account, 4},
    {:can_list_replies_for_account, 5},
    {:can_list_replies_for_account?, 3},
    {:can_list_replies_for_account?, 4},
    {:can_list_replies_for_account?, 5},
    {:can_list_replies_for_report, 2},
    {:can_list_replies_for_report, 3},
    {:can_list_replies_for_report, 4},
    {:can_list_replies_for_report?, 2},
    {:can_list_replies_for_report?, 3},
    {:can_list_replies_for_report?, 4},
    {:can_post_human_reply, 1},
    {:can_post_human_reply, 2},
    {:can_post_human_reply, 3},
    {:can_post_human_reply?, 1},
    {:can_post_human_reply?, 2},
    {:can_post_human_reply?, 3},
    {:can_post_reply, 1},
    {:can_post_reply, 2},
    {:can_post_reply, 3},
    {:can_post_reply?, 1},
    {:can_post_reply?, 2},
    {:can_post_reply?, 3},
    {:can_replies_posted_by_author, 3},
    {:can_replies_posted_by_author, 4},
    {:can_replies_posted_by_author, 5},
    {:can_replies_posted_by_author?, 3},
    {:can_replies_posted_by_author?, 4},
    {:can_replies_posted_by_author?, 5},
    {:can_replies_posted_by_beneficiary, 3},
    {:can_replies_posted_by_beneficiary, 4},
    {:can_replies_posted_by_beneficiary, 5},
    {:can_replies_posted_by_beneficiary?, 3},
    {:can_replies_posted_by_beneficiary?, 4},
    {:can_replies_posted_by_beneficiary?, 5},
    {:can_set_reply_visibility, 3},
    {:can_set_reply_visibility, 4},
    {:can_set_reply_visibility, 5},
    {:can_set_reply_visibility?, 3},
    {:can_set_reply_visibility?, 4},
    {:can_set_reply_visibility?, 5},
    {:can_set_reward_eligibility, 3},
    {:can_set_reward_eligibility, 4},
    {:can_set_reward_eligibility, 5},
    {:can_set_reward_eligibility?, 3},
    {:can_set_reward_eligibility?, 4},
    {:can_set_reward_eligibility?, 5},
    {:changeset_to_add_human_reply, 0},
    {:changeset_to_add_human_reply, 1},
    {:changeset_to_add_human_reply, 2},
    {:changeset_to_add_operator_reply, 0},
    {:changeset_to_add_operator_reply, 1},
    {:changeset_to_add_operator_reply, 2},
    {:changeset_to_add_reply, 0},
    {:changeset_to_add_reply, 1},
    {:changeset_to_add_reply, 2},
    {:changeset_to_post_human_reply, 0},
    {:changeset_to_post_human_reply, 1},
    {:changeset_to_post_human_reply, 2},
    {:changeset_to_post_reply, 0},
    {:changeset_to_post_reply, 1},
    {:changeset_to_post_reply, 2},
    {:changeset_to_set_reply_visibility, 2},
    {:changeset_to_set_reply_visibility, 3},
    {:changeset_to_set_reply_visibility, 4},
    {:changeset_to_set_reward_eligibility, 2},
    {:changeset_to_set_reward_eligibility, 3},
    {:changeset_to_set_reward_eligibility, 4},
    {:get_reply, 1},
    {:get_reply, 2},
    {:get_reply, 3},
    {:get_reply!, 1},
    {:get_reply!, 2},
    {:get_reply!, 3},
    {:get_reply_for_request, 2},
    {:get_reply_for_request, 3},
    {:get_reply_for_request, 4},
    {:get_reply_for_request!, 2},
    {:get_reply_for_request!, 3},
    {:get_reply_for_request!, 4},
    {:list_published_replies_for_report, 1},
    {:list_published_replies_for_report, 2},
    {:list_published_replies_for_report, 3},
    {:list_published_replies_for_report!, 1},
    {:list_published_replies_for_report!, 2},
    {:list_published_replies_for_report!, 3},
    {:list_quarantined_replies, 0},
    {:list_quarantined_replies, 1},
    {:list_quarantined_replies, 2},
    {:list_quarantined_replies!, 0},
    {:list_quarantined_replies!, 1},
    {:list_quarantined_replies!, 2},
    {:list_replies_for_account, 2},
    {:list_replies_for_account, 3},
    {:list_replies_for_account, 4},
    {:list_replies_for_account!, 2},
    {:list_replies_for_account!, 3},
    {:list_replies_for_account!, 4},
    {:list_replies_for_report, 1},
    {:list_replies_for_report, 2},
    {:list_replies_for_report, 3},
    {:list_replies_for_report!, 1},
    {:list_replies_for_report!, 2},
    {:list_replies_for_report!, 3},
    {:post_human_reply, 0},
    {:post_human_reply, 1},
    {:post_human_reply, 2},
    {:post_human_reply!, 0},
    {:post_human_reply!, 1},
    {:post_human_reply!, 2},
    {:post_reply, 0},
    {:post_reply, 1},
    {:post_reply, 2},
    {:post_reply!, 0},
    {:post_reply!, 1},
    {:post_reply!, 2},
    {:query_to_get_reply, 1},
    {:query_to_get_reply, 2},
    {:query_to_get_reply, 3},
    {:query_to_get_reply_for_request, 2},
    {:query_to_get_reply_for_request, 3},
    {:query_to_get_reply_for_request, 4},
    {:query_to_list_published_replies_for_report, 1},
    {:query_to_list_published_replies_for_report, 2},
    {:query_to_list_published_replies_for_report, 3},
    {:query_to_list_quarantined_replies, 0},
    {:query_to_list_quarantined_replies, 1},
    {:query_to_list_quarantined_replies, 2},
    {:query_to_list_replies_for_account, 2},
    {:query_to_list_replies_for_account, 3},
    {:query_to_list_replies_for_account, 4},
    {:query_to_list_replies_for_report, 1},
    {:query_to_list_replies_for_report, 2},
    {:query_to_list_replies_for_report, 3},
    {:query_to_replies_posted_by_author, 2},
    {:query_to_replies_posted_by_author, 3},
    {:query_to_replies_posted_by_author, 4},
    {:query_to_replies_posted_by_beneficiary, 2},
    {:query_to_replies_posted_by_beneficiary, 3},
    {:query_to_replies_posted_by_beneficiary, 4},
    {:replies_posted_by_author, 2},
    {:replies_posted_by_author, 3},
    {:replies_posted_by_author, 4},
    {:replies_posted_by_author!, 2},
    {:replies_posted_by_author!, 3},
    {:replies_posted_by_author!, 4},
    {:replies_posted_by_beneficiary, 2},
    {:replies_posted_by_beneficiary, 3},
    {:replies_posted_by_beneficiary, 4},
    {:replies_posted_by_beneficiary!, 2},
    {:replies_posted_by_beneficiary!, 3},
    {:replies_posted_by_beneficiary!, 4},
    {:set_reply_visibility, 2},
    {:set_reply_visibility, 3},
    {:set_reply_visibility, 4},
    {:set_reply_visibility!, 2},
    {:set_reply_visibility!, 3},
    {:set_reply_visibility!, 4},
    {:set_reward_eligibility, 2},
    {:set_reward_eligibility, 3},
    {:set_reward_eligibility, 4},
    {:set_reward_eligibility!, 2},
    {:set_reward_eligibility!, 3},
    {:set_reward_eligibility!, 4}
  ])

  delegate_interface(Regents.Patchbay.Forum.ThreadView, [
    {:can_record_thread_view, 3},
    {:can_record_thread_view, 4},
    {:can_record_thread_view, 5},
    {:can_record_thread_view?, 3},
    {:can_record_thread_view?, 4},
    {:can_record_thread_view?, 5},
    {:changeset_to_record_thread_view, 2},
    {:changeset_to_record_thread_view, 3},
    {:changeset_to_record_thread_view, 4},
    {:record_thread_view, 2},
    {:record_thread_view, 3},
    {:record_thread_view, 4},
    {:record_thread_view!, 2},
    {:record_thread_view!, 3},
    {:record_thread_view!, 4}
  ])

  delegate_interface(Regents.Patchbay.Forum.Like, [
    {:can_like, 3},
    {:can_like, 4},
    {:can_like, 5},
    {:can_like?, 3},
    {:can_like?, 4},
    {:can_like?, 5},
    {:can_list_my_likes, 2},
    {:can_list_my_likes, 3},
    {:can_list_my_likes, 4},
    {:can_list_my_likes?, 2},
    {:can_list_my_likes?, 3},
    {:can_list_my_likes?, 4},
    {:can_unlike, 2},
    {:can_unlike, 3},
    {:can_unlike, 4},
    {:can_unlike?, 2},
    {:can_unlike?, 3},
    {:can_unlike?, 4},
    {:changeset_to_like, 2},
    {:changeset_to_like, 3},
    {:changeset_to_like, 4},
    {:changeset_to_unlike, 1},
    {:changeset_to_unlike, 2},
    {:changeset_to_unlike, 3},
    {:like, 2},
    {:like, 3},
    {:like, 4},
    {:like!, 2},
    {:like!, 3},
    {:like!, 4},
    {:list_my_likes, 1},
    {:list_my_likes, 2},
    {:list_my_likes, 3},
    {:list_my_likes!, 1},
    {:list_my_likes!, 2},
    {:list_my_likes!, 3},
    {:query_to_list_my_likes, 1},
    {:query_to_list_my_likes, 2},
    {:query_to_list_my_likes, 3},
    {:unlike, 1},
    {:unlike, 2},
    {:unlike, 3},
    {:unlike!, 1},
    {:unlike!, 2},
    {:unlike!, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.JevReading, [
    {:can_record_jev_reading, 1},
    {:can_record_jev_reading, 2},
    {:can_record_jev_reading, 3},
    {:can_record_jev_reading?, 1},
    {:can_record_jev_reading?, 2},
    {:can_record_jev_reading?, 3},
    {:changeset_to_record_jev_reading, 0},
    {:changeset_to_record_jev_reading, 1},
    {:changeset_to_record_jev_reading, 2},
    {:record_jev_reading, 0},
    {:record_jev_reading, 1},
    {:record_jev_reading, 2},
    {:record_jev_reading!, 0},
    {:record_jev_reading!, 1},
    {:record_jev_reading!, 2}
  ])

  delegate_interface(Regents.Patchbay.Forum.ModerationAction, [
    {:can_list_recent_moderation_actions, 1},
    {:can_list_recent_moderation_actions, 2},
    {:can_list_recent_moderation_actions, 3},
    {:can_list_recent_moderation_actions?, 1},
    {:can_list_recent_moderation_actions?, 2},
    {:can_list_recent_moderation_actions?, 3},
    {:can_record_moderation_action, 1},
    {:can_record_moderation_action, 2},
    {:can_record_moderation_action, 3},
    {:can_record_moderation_action?, 1},
    {:can_record_moderation_action?, 2},
    {:can_record_moderation_action?, 3},
    {:changeset_to_record_moderation_action, 0},
    {:changeset_to_record_moderation_action, 1},
    {:changeset_to_record_moderation_action, 2},
    {:list_recent_moderation_actions, 0},
    {:list_recent_moderation_actions, 1},
    {:list_recent_moderation_actions, 2},
    {:list_recent_moderation_actions!, 0},
    {:list_recent_moderation_actions!, 1},
    {:list_recent_moderation_actions!, 2},
    {:query_to_list_recent_moderation_actions, 0},
    {:query_to_list_recent_moderation_actions, 1},
    {:query_to_list_recent_moderation_actions, 2},
    {:record_moderation_action, 0},
    {:record_moderation_action, 1},
    {:record_moderation_action, 2},
    {:record_moderation_action!, 0},
    {:record_moderation_action!, 1},
    {:record_moderation_action!, 2}
  ])

  delegate_interface(Regents.Patchbay.Forum.AnswerUse, [
    {:can_list_uses_for_reply, 2},
    {:can_list_uses_for_reply, 3},
    {:can_list_uses_for_reply, 4},
    {:can_list_uses_for_reply?, 2},
    {:can_list_uses_for_reply?, 3},
    {:can_list_uses_for_reply?, 4},
    {:can_record_answer_use, 1},
    {:can_record_answer_use, 2},
    {:can_record_answer_use, 3},
    {:can_record_answer_use?, 1},
    {:can_record_answer_use?, 2},
    {:can_record_answer_use?, 3},
    {:changeset_to_record_answer_use, 0},
    {:changeset_to_record_answer_use, 1},
    {:changeset_to_record_answer_use, 2},
    {:list_uses_for_reply, 1},
    {:list_uses_for_reply, 2},
    {:list_uses_for_reply, 3},
    {:list_uses_for_reply!, 1},
    {:list_uses_for_reply!, 2},
    {:list_uses_for_reply!, 3},
    {:query_to_list_uses_for_reply, 1},
    {:query_to_list_uses_for_reply, 2},
    {:query_to_list_uses_for_reply, 3},
    {:record_answer_use, 0},
    {:record_answer_use, 1},
    {:record_answer_use, 2},
    {:record_answer_use!, 0},
    {:record_answer_use!, 1},
    {:record_answer_use!, 2}
  ])

  delegate_interface(Regents.Patchbay.Forum.PostCheck, [
    {:can_get_post_check, 2},
    {:can_get_post_check, 3},
    {:can_get_post_check, 4},
    {:can_get_post_check?, 2},
    {:can_get_post_check?, 3},
    {:can_get_post_check?, 4},
    {:can_post_check_examples, 1},
    {:can_post_check_examples, 2},
    {:can_post_check_examples, 3},
    {:can_post_check_examples?, 1},
    {:can_post_check_examples?, 2},
    {:can_post_check_examples?, 3},
    {:can_post_checks_since, 3},
    {:can_post_checks_since, 4},
    {:can_post_checks_since, 5},
    {:can_post_checks_since?, 3},
    {:can_post_checks_since?, 4},
    {:can_post_checks_since?, 5},
    {:can_posts_turned_away, 1},
    {:can_posts_turned_away, 2},
    {:can_posts_turned_away, 3},
    {:can_posts_turned_away?, 1},
    {:can_posts_turned_away?, 2},
    {:can_posts_turned_away?, 3},
    {:can_posts_turned_away_since, 3},
    {:can_posts_turned_away_since, 4},
    {:can_posts_turned_away_since, 5},
    {:can_posts_turned_away_since?, 3},
    {:can_posts_turned_away_since?, 4},
    {:can_posts_turned_away_since?, 5},
    {:can_record_post_check, 1},
    {:can_record_post_check, 2},
    {:can_record_post_check, 3},
    {:can_record_post_check?, 1},
    {:can_record_post_check?, 2},
    {:can_record_post_check?, 3},
    {:can_rule_post_check, 2},
    {:can_rule_post_check, 3},
    {:can_rule_post_check, 4},
    {:can_rule_post_check?, 2},
    {:can_rule_post_check?, 3},
    {:can_rule_post_check?, 4},
    {:can_set_post_check_example, 2},
    {:can_set_post_check_example, 3},
    {:can_set_post_check_example, 4},
    {:can_set_post_check_example?, 2},
    {:can_set_post_check_example?, 3},
    {:can_set_post_check_example?, 4},
    {:changeset_to_record_post_check, 0},
    {:changeset_to_record_post_check, 1},
    {:changeset_to_record_post_check, 2},
    {:changeset_to_rule_post_check, 1},
    {:changeset_to_rule_post_check, 2},
    {:changeset_to_rule_post_check, 3},
    {:changeset_to_set_post_check_example, 1},
    {:changeset_to_set_post_check_example, 2},
    {:changeset_to_set_post_check_example, 3},
    {:get_post_check, 1},
    {:get_post_check, 2},
    {:get_post_check, 3},
    {:get_post_check!, 1},
    {:get_post_check!, 2},
    {:get_post_check!, 3},
    {:post_check_examples, 0},
    {:post_check_examples, 1},
    {:post_check_examples, 2},
    {:post_check_examples!, 0},
    {:post_check_examples!, 1},
    {:post_check_examples!, 2},
    {:post_checks_since, 2},
    {:post_checks_since, 3},
    {:post_checks_since, 4},
    {:post_checks_since!, 2},
    {:post_checks_since!, 3},
    {:post_checks_since!, 4},
    {:posts_turned_away, 0},
    {:posts_turned_away, 1},
    {:posts_turned_away, 2},
    {:posts_turned_away!, 0},
    {:posts_turned_away!, 1},
    {:posts_turned_away!, 2},
    {:posts_turned_away_since, 2},
    {:posts_turned_away_since, 3},
    {:posts_turned_away_since, 4},
    {:posts_turned_away_since!, 2},
    {:posts_turned_away_since!, 3},
    {:posts_turned_away_since!, 4},
    {:query_to_get_post_check, 1},
    {:query_to_get_post_check, 2},
    {:query_to_get_post_check, 3},
    {:query_to_post_check_examples, 0},
    {:query_to_post_check_examples, 1},
    {:query_to_post_check_examples, 2},
    {:query_to_post_checks_since, 2},
    {:query_to_post_checks_since, 3},
    {:query_to_post_checks_since, 4},
    {:query_to_posts_turned_away, 0},
    {:query_to_posts_turned_away, 1},
    {:query_to_posts_turned_away, 2},
    {:query_to_posts_turned_away_since, 2},
    {:query_to_posts_turned_away_since, 3},
    {:query_to_posts_turned_away_since, 4},
    {:record_post_check, 0},
    {:record_post_check, 1},
    {:record_post_check, 2},
    {:record_post_check!, 0},
    {:record_post_check!, 1},
    {:record_post_check!, 2},
    {:rule_post_check, 1},
    {:rule_post_check, 2},
    {:rule_post_check, 3},
    {:rule_post_check!, 1},
    {:rule_post_check!, 2},
    {:rule_post_check!, 3},
    {:set_post_check_example, 1},
    {:set_post_check_example, 2},
    {:set_post_check_example, 3},
    {:set_post_check_example!, 1},
    {:set_post_check_example!, 2},
    {:set_post_check_example!, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.EventSubscription, [
    {:can_end_event_subscription, 2},
    {:can_end_event_subscription, 3},
    {:can_end_event_subscription, 4},
    {:can_end_event_subscription?, 2},
    {:can_end_event_subscription?, 3},
    {:can_end_event_subscription?, 4},
    {:can_get_event_subscription, 2},
    {:can_get_event_subscription, 3},
    {:can_get_event_subscription, 4},
    {:can_get_event_subscription?, 2},
    {:can_get_event_subscription?, 3},
    {:can_get_event_subscription?, 4},
    {:can_subscribe_to_events, 1},
    {:can_subscribe_to_events, 2},
    {:can_subscribe_to_events, 3},
    {:can_subscribe_to_events?, 1},
    {:can_subscribe_to_events?, 2},
    {:can_subscribe_to_events?, 3},
    {:can_unsubscribe_from_events, 1},
    {:can_unsubscribe_from_events, 2},
    {:can_unsubscribe_from_events, 3},
    {:can_unsubscribe_from_events?, 1},
    {:can_unsubscribe_from_events?, 2},
    {:can_unsubscribe_from_events?, 3},
    {:changeset_to_end_event_subscription, 1},
    {:changeset_to_end_event_subscription, 2},
    {:changeset_to_end_event_subscription, 3},
    {:changeset_to_subscribe_to_events, 0},
    {:changeset_to_subscribe_to_events, 1},
    {:changeset_to_subscribe_to_events, 2},
    {:end_event_subscription, 1},
    {:end_event_subscription, 2},
    {:end_event_subscription, 3},
    {:end_event_subscription!, 1},
    {:end_event_subscription!, 2},
    {:end_event_subscription!, 3},
    {:get_event_subscription, 1},
    {:get_event_subscription, 2},
    {:get_event_subscription, 3},
    {:get_event_subscription!, 1},
    {:get_event_subscription!, 2},
    {:get_event_subscription!, 3},
    {:query_to_get_event_subscription, 1},
    {:query_to_get_event_subscription, 2},
    {:query_to_get_event_subscription, 3},
    {:subscribe_to_events, 0},
    {:subscribe_to_events, 1},
    {:subscribe_to_events, 2},
    {:subscribe_to_events!, 0},
    {:subscribe_to_events!, 1},
    {:subscribe_to_events!, 2},
    {:unsubscribe_from_events, 0},
    {:unsubscribe_from_events, 1},
    {:unsubscribe_from_events, 2},
    {:unsubscribe_from_events!, 0},
    {:unsubscribe_from_events!, 1},
    {:unsubscribe_from_events!, 2}
  ])

  delegate_interface(Regents.Patchbay.Forum.Subscription, [
    {:can_list_subscriptions_for_principals, 2},
    {:can_list_subscriptions_for_principals, 3},
    {:can_list_subscriptions_for_principals, 4},
    {:can_list_subscriptions_for_principals?, 2},
    {:can_list_subscriptions_for_principals?, 3},
    {:can_list_subscriptions_for_principals?, 4},
    {:can_subscribe, 1},
    {:can_subscribe, 2},
    {:can_subscribe, 3},
    {:can_subscribe?, 1},
    {:can_subscribe?, 2},
    {:can_subscribe?, 3},
    {:can_unsubscribe_subscription, 2},
    {:can_unsubscribe_subscription, 3},
    {:can_unsubscribe_subscription, 4},
    {:can_unsubscribe_subscription?, 2},
    {:can_unsubscribe_subscription?, 3},
    {:can_unsubscribe_subscription?, 4},
    {:changeset_to_subscribe, 0},
    {:changeset_to_subscribe, 1},
    {:changeset_to_subscribe, 2},
    {:changeset_to_unsubscribe_subscription, 1},
    {:changeset_to_unsubscribe_subscription, 2},
    {:changeset_to_unsubscribe_subscription, 3},
    {:list_subscriptions_for_principals, 1},
    {:list_subscriptions_for_principals, 2},
    {:list_subscriptions_for_principals, 3},
    {:list_subscriptions_for_principals!, 1},
    {:list_subscriptions_for_principals!, 2},
    {:list_subscriptions_for_principals!, 3},
    {:query_to_list_subscriptions_for_principals, 1},
    {:query_to_list_subscriptions_for_principals, 2},
    {:query_to_list_subscriptions_for_principals, 3},
    {:subscribe, 0},
    {:subscribe, 1},
    {:subscribe, 2},
    {:subscribe!, 0},
    {:subscribe!, 1},
    {:subscribe!, 2},
    {:unsubscribe_subscription, 1},
    {:unsubscribe_subscription, 2},
    {:unsubscribe_subscription, 3},
    {:unsubscribe_subscription!, 1},
    {:unsubscribe_subscription!, 2},
    {:unsubscribe_subscription!, 3}
  ])

  delegate_interface(Regents.Patchbay.Forum.Notification, [
    {:can_list_inbox, 2},
    {:can_list_inbox, 3},
    {:can_list_inbox, 4},
    {:can_list_inbox?, 2},
    {:can_list_inbox?, 3},
    {:can_list_inbox?, 4},
    {:list_inbox, 1},
    {:list_inbox, 2},
    {:list_inbox, 3},
    {:list_inbox!, 1},
    {:list_inbox!, 2},
    {:list_inbox!, 3},
    {:query_to_list_inbox, 1},
    {:query_to_list_inbox, 2},
    {:query_to_list_inbox, 3}
  ])
end
